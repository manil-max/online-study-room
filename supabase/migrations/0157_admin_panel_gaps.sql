-- 0157_admin_panel_gaps.sql
-- WP-974: yonetim paneli eksikleri — grup mesajlari (denetim kayitli),
-- canli sayilar, uye rolu degistirme, dort fonksiyondan anon EXECUTE kapatma.
--
-- 1. `admin_group_messages(p_group_id, p_query, p_before, p_limit)`:
--    `class_messages_select` RLS'i `is_group_member` ister; super admin bir
--    grubun mesajlarini ancak uye ise gorebiliyordu. Bu fonksiyon yalniz
--    `is_super_admin()` arkasinda okur ve HER cagriyi `admin_audit_logs`'a
--    yazar (kim, hangi grup, hangi arama). Karantinadaki mesaj
--    (`is_message_quarantined`, 0105) gizlenmez, isaretlenir.
-- 2. `admin_live_counts()`: `user_live_presence_state` uzerinden su an
--    calisan/molada olan kullanici sayisi (lease suresi dolmamis) ve son
--    24 saat / 7 gunde kanonik canli durumu yazilmis kullanici sayisi.
-- 3. `admin_set_member_role(p_group_id, p_user_id, p_role, p_reason)`:
--    `group_members.role` yalniz 'admin' | 'member' (0001 check). Grup
--    sahibi (`groups.created_by`) dusurulemez; aktif admini kalmayacak
--    sekilde son admin dusurulemez. Her degisiklik denetim kaydi yazar.
-- 4. `admin_user_detail(p_user_id)` (sahip vekili ek kapsami): uye detay
--    sayfasi icin profil, gruplar+roller, canli durum, calisma sureleri
--    (Europe/Istanbul gunu: bugun / 7 / 30 gun) ve son 10 oturum, hakkindaki
--    sikayetler, yaptirimlar ve hakkindaki denetim kayitlari. Goruntuleme
--    denetim kaydi yazar. E-posta ve auth bilgisi Edge'den (`user_detail`).
-- 5. `admin_dashboard_summary()`, `admin_update_feedback_status(uuid,text)`,
--    `admin_set_feedback_archived(uuid,boolean)` ve `admin_feedback_tickets(text)`
--    varsayilan PUBLIC yetkisiyle anon'a aciktı (staging'de 06.12.2026
--    `has_function_privilege` ile dogrulandi). Govdeleri `is_super_admin()`
--    ile reddediyordu; yine de anon yuzeyi kapatilir.
--
-- Idempotent: `create or replace` + revoke/grant. Veri silmez/degistirmez.
--
-- Geri alma (Rollback):
--   drop function if exists public.admin_group_messages(uuid, text, timestamptz, integer);
--   drop function if exists public.admin_live_counts();
--   drop function if exists public.admin_set_member_role(uuid, uuid, text, text);
--   drop function if exists public.admin_user_detail(uuid);
--   grant execute on function public.admin_dashboard_summary() to anon;
--   grant execute on function public.admin_update_feedback_status(uuid, text) to anon;
--   grant execute on function public.admin_set_feedback_archived(uuid, boolean) to anon;
--   grant execute on function public.admin_feedback_tickets(text) to anon;
--   (Yazilmis denetim kayitlari kalir; geri almanin veri etkisi yoktur.)

create or replace function public.admin_group_messages(
  p_group_id uuid,
  p_query text default null,
  p_before timestamptz default null,
  p_limit integer default 50
)
returns table (
  id uuid,
  created_at timestamptz,
  user_id uuid,
  display_name text,
  body text,
  is_quarantined boolean
)
language plpgsql
security definer
set search_path = public
as $wp974$
declare
  v_query text := nullif(btrim(coalesce(p_query, '')), '');
  v_limit integer := least(greatest(coalesce(p_limit, 50), 1), 200);
  v_pattern text;
begin
  if not public.is_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;
  if p_group_id is null then
    raise exception 'group_id_required';
  end if;

  -- Mesaj okumak gizli icerige erisimdir: her cagri iz birakir.
  insert into public.admin_audit_logs (admin_id, target_user_id, action, reason)
  values (
    auth.uid(),
    null,
    'group_messages:view',
    format('group=%s query=%s before=%s',
      p_group_id, coalesce(v_query, '-'), coalesce(p_before::text, '-'))
  );

  if v_query is not null then
    v_pattern := '%' || replace(replace(replace(v_query, '\', '\\'), '%', '\%'), '_', '\_') || '%';
  end if;

  return query
  select m.id,
         m.created_at,
         m.user_id,
         coalesce(nullif(btrim(p.display_name), ''), 'İsimsiz')::text,
         m.body,
         public.is_message_quarantined(m.id)
  from public.class_messages m
  left join public.profiles p on p.id = m.user_id
  where m.group_id = p_group_id
    and (p_before is null or m.created_at < p_before)
    and (v_pattern is null or m.body ilike v_pattern escape '\')
  order by m.created_at desc, m.id desc
  limit v_limit;
end;
$wp974$;

create or replace function public.admin_live_counts()
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $wp974$
declare
  v_result jsonb;
begin
  if not public.is_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;

  select jsonb_build_object(
    'live_now', count(*) filter (
      where s.status <> 'offline' and s.lease_expires_at > now()),
    'studying_now', count(*) filter (
      where s.status = 'studying' and s.lease_expires_at > now()),
    'on_break_now', count(*) filter (
      where s.status = 'onBreak' and s.lease_expires_at > now()),
    'active_24h', count(*) filter (where s.updated_at > now() - interval '24 hours'),
    'active_7d', count(*) filter (where s.updated_at > now() - interval '7 days'),
    'generated_at', now()
  )
  into v_result
  from public.user_live_presence_state s;

  return v_result;
end;
$wp974$;

create or replace function public.admin_set_member_role(
  p_group_id uuid,
  p_user_id uuid,
  p_role text,
  p_reason text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $wp974$
declare
  v_owner uuid;
  v_old_role text;
  v_other_admins integer;
  v_email text;
begin
  if not public.is_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;
  if p_role is null or p_role not in ('admin', 'member') then
    raise exception 'invalid_role';
  end if;

  -- Grup satirini kilitle: ayni gruba es zamanli iki rol degisikligi
  -- "son admin" sayimini birlikte atlatamasin.
  select g.created_by into v_owner
  from public.groups g where g.id = p_group_id
  for update;
  if not found then
    raise exception 'group_not_found';
  end if;

  select gm.role into v_old_role
  from public.group_members gm
  where gm.group_id = p_group_id and gm.user_id = p_user_id and gm.left_at is null;
  if v_old_role is null then
    raise exception 'member_not_found';
  end if;

  if v_old_role = p_role then
    return jsonb_build_object('changed', false, 'role', p_role);
  end if;

  if p_role = 'member' then
    if v_owner is not null and p_user_id = v_owner then
      raise exception 'cannot_demote_group_owner';
    end if;
    select count(*) into v_other_admins
    from public.group_members gm
    where gm.group_id = p_group_id and gm.user_id <> p_user_id
      and gm.left_at is null and gm.role = 'admin';
    if v_other_admins = 0 then
      raise exception 'last_group_admin';
    end if;
  end if;

  update public.group_members
  set role = p_role
  where group_id = p_group_id and user_id = p_user_id and left_at is null;

  select u.email into v_email from auth.users u where u.id = p_user_id;
  insert into public.admin_audit_logs (
    admin_id, target_user_id, target_user_email, action, reason
  ) values (
    auth.uid(), p_user_id, v_email,
    'group_member_role:' || p_role,
    format('group=%s %s->%s %s',
      p_group_id, v_old_role, p_role,
      coalesce(nullif(btrim(coalesce(p_reason, '')), ''), 'Gerekçe belirtilmedi'))
  );

  return jsonb_build_object('changed', true, 'role', p_role, 'previous_role', v_old_role);
end;
$wp974$;

create or replace function public.admin_user_detail(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
as $wp974$
declare
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
  v_result jsonb;
begin
  if not public.is_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;
  if p_user_id is null then
    raise exception 'user_id_required';
  end if;

  -- Kisi dosyasini acmak iz birakir.
  insert into public.admin_audit_logs (admin_id, target_user_id, action, reason)
  values (auth.uid(), p_user_id, 'user_detail:view', 'Üye detayı görüntülendi');

  select jsonb_build_object(
    'user_id', p_user_id,
    -- Sikayet sayilari, son gorulme, toplam sure, seri (0153 ile tek kaynak).
    'insight', public.admin_user_insight(p_user_id),
    'profile', (
      select jsonb_build_object(
        'display_name', p.display_name,
        'avatar_url', p.avatar_url,
        'created_at', p.created_at)
      from public.profiles p where p.id = p_user_id),
    'live', (
      select jsonb_build_object(
        'status', case when s.status <> 'offline' and s.lease_expires_at > now()
                       then s.status else 'offline' end,
        'updated_at', s.updated_at)
      from public.user_live_presence_state s where s.user_id = p_user_id),
    'groups', coalesce((
      select jsonb_agg(jsonb_build_object(
          'group_id', g.id,
          'name', g.name,
          'role', gm.role,
          'is_owner', g.created_by = p_user_id,
          'joined_at', gm.joined_at,
          'left_at', gm.left_at)
        order by gm.left_at is not null, g.name)
      from public.group_members gm
      join public.groups g on g.id = gm.group_id
      where gm.user_id = p_user_id), '[]'::jsonb),
    'study', (
      select jsonb_build_object(
        'today_seconds', coalesce(sum(ss.duration_seconds) filter (where ss.day = v_today), 0),
        'week_seconds', coalesce(sum(ss.duration_seconds) filter (where ss.day > v_today - 7), 0),
        'month_seconds', coalesce(sum(ss.duration_seconds), 0))
      from public.study_sessions ss
      where ss.user_id = p_user_id and ss.day > v_today - 30),
    'recent_sessions', coalesce((
      select jsonb_agg(x order by x.start_time desc)
      from (
        select ss.start_time, ss.end_time, ss.duration_seconds, ss.source,
               g.name as group_name
        from public.study_sessions ss
        left join public.groups g on g.id = ss.group_id
        where ss.user_id = p_user_id
        order by ss.start_time desc
        limit 10
      ) x), '[]'::jsonb),
    'reports_against', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select r.id, r.target_type, r.reason, r.details, r.status, r.created_at
        from public.ugc_reports r
        where (r.target_type in ('user', 'profile') and r.target_id = p_user_id::text)
           or (r.target_type = 'message' and exists (
                select 1 from public.class_messages m
                where m.id::text = r.target_id and m.user_id = p_user_id))
        order by r.created_at desc
        limit 20
      ) x), '[]'::jsonb),
    'sanctions', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select ms.id, ms.action, ms.state, ms.reason, ms.created_at,
               ms.applied_at, ms.expires_at, ms.revoked_at
        from public.moderation_sanctions ms
        where ms.target_user_id = p_user_id
        order by ms.created_at desc
        limit 20
      ) x), '[]'::jsonb),
    'audit', coalesce((
      select jsonb_agg(x order by x.created_at desc)
      from (
        select a.action, a.reason, a.created_at
        from public.admin_audit_logs a
        where a.target_user_id = p_user_id
          and a.action <> 'user_detail:view'
        order by a.created_at desc
        limit 30
      ) x), '[]'::jsonb)
  ) into v_result;

  return v_result;
end;
$wp974$;

revoke execute on function public.admin_group_messages(uuid, text, timestamptz, integer)
  from public, anon;
revoke execute on function public.admin_live_counts() from public, anon;
revoke execute on function public.admin_set_member_role(uuid, uuid, text, text)
  from public, anon;
grant execute on function public.admin_group_messages(uuid, text, timestamptz, integer)
  to authenticated;
grant execute on function public.admin_live_counts() to authenticated;
grant execute on function public.admin_set_member_role(uuid, uuid, text, text)
  to authenticated;
revoke execute on function public.admin_user_detail(uuid) from public, anon;
grant execute on function public.admin_user_detail(uuid) to authenticated;

revoke execute on function public.admin_dashboard_summary() from public, anon;
revoke execute on function public.admin_update_feedback_status(uuid, text) from public, anon;
revoke execute on function public.admin_set_feedback_archived(uuid, boolean) from public, anon;
revoke execute on function public.admin_feedback_tickets(text) from public, anon;
grant execute on function public.admin_dashboard_summary() to authenticated;
grant execute on function public.admin_update_feedback_status(uuid, text) to authenticated;
grant execute on function public.admin_set_feedback_archived(uuid, boolean) to authenticated;
grant execute on function public.admin_feedback_tickets(text) to authenticated;

notify pgrst, 'reload schema';
