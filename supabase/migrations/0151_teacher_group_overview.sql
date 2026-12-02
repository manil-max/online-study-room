-- 0151_teacher_group_overview.sql
-- WP-958: öğretmen izleme sayfası (`ogretmen-web/`, Pages /ogretmen/) için
-- SALT OKUNUR özet RPC'si.
--
-- Okul kararı (2026-12-02): uygulamaya öğretmene özel özellik eklenmez.
-- Öğretmen grubunu normal kullanıcı gibi açar, öğrenciler davet koduyla normal
-- katılır. Öğretmen yalnız ayrı bir web sayfasından kendi gruplarının
-- istatistiğini okur. Öğrenciler 18 yaş altı olduğundan veri linkle herkese
-- açılmaz: sayfa giriş ister, yetki BURADA, sunucuda denetlenir.
--
-- Yetki: çağıran, grubun KURUCUSU (`groups.created_by`, `is_group_admin`) ya
-- da aktif `admin` rollü üyesidir. Başka hiçbir grup dönmez; dönen satırlar
-- yalnız o grubun AKTİF üyeleridir (`left_at is null`), çağıranın kendisi
-- hariç. İki yönlü engel (`is_blocked_pair`) diğer grup RPC'lerindeki gibi
-- süzülür (0095): öğrenciyi engellemiş/engellenmiş hesap onu görmez.
--
-- Süre kaynağı `group_leaderboard_series` ile aynıdır: üyenin tamamlanmış
-- `study_sessions` satırları, gün sınırı Europe/Istanbul. Süren oturum
-- tamamlanınca sayılır; "şu an çalışıyor" ayrıca canlı durumdan okunur:
-- kanonik `user_live_presence_state` (lease geçerli), yoksa eski `presence`
-- satırı (son 3 dk içinde güncellenmiş).
--
-- Dönen değer (jsonb):
--   { generated_at, today, week_start, from, days,
--     groups: [ { id, name, created_by_me, member_count,
--                 members: [ { user_id, display_name, status, live_started_at,
--                              today_seconds, week_seconds, range_seconds,
--                              active_days, last_study_at } ],
--                 daily: [ { day, seconds, active_members } ] } ] }
-- Hafta Pazartesi başlar. `p_days` 7..90'a sıkıştırılır (varsayılan 30).
--
-- Yazma yok, tablo yok, RLS değişikliği yok.
--
-- Geri alma (Rollback):
--   drop function if exists public.teacher_group_overview(integer);
-- Veri etkisi yoktur.

create or replace function public.teacher_group_overview(p_days integer default 30)
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
stable
as $$
declare
  v_uid uuid := auth.uid();
  v_days integer := least(greatest(coalesce(p_days, 30), 7), 90);
  v_today date := (now() at time zone 'Europe/Istanbul')::date;
  v_week_start date;
  v_from date;
  v_result jsonb;
begin
  if v_uid is null then
    raise exception 'authentication_required' using errcode = '42501';
  end if;

  v_week_start := v_today - ((extract(isodow from v_today)::integer) - 1);
  v_from := v_today - (v_days - 1);

  with my_groups as (
    select g.id, g.name, (g.created_by = v_uid) as created_by_me, g.created_at
    from public.groups g
    where g.created_by = v_uid
       or exists (
         select 1 from public.group_members gm
         where gm.group_id = g.id and gm.user_id = v_uid
           and gm.role = 'admin' and gm.left_at is null
       )
  ),
  members as (
    select gm.group_id, gm.user_id, coalesce(nullif(btrim(p.display_name), ''), 'İsimsiz') as display_name
    from my_groups mg
    join public.group_members gm on gm.group_id = mg.id and gm.left_at is null
    left join public.profiles p on p.id = gm.user_id
    where gm.user_id <> v_uid
      and not public.is_blocked_pair(v_uid, gm.user_id)
  ),
  member_users as (
    select distinct user_id from members
  ),
  user_days as (
    select s.user_id,
           (s.start_time at time zone 'Europe/Istanbul')::date as day,
           sum(s.duration_seconds)::bigint as seconds,
           max(s.end_time) as last_end
    from public.study_sessions s
    join member_users mu on mu.user_id = s.user_id
    where s.start_time >= ((v_from::timestamp) at time zone 'Europe/Istanbul') - interval '1 day'
      and (s.start_time at time zone 'Europe/Istanbul')::date between v_from and v_today
    group by 1, 2
  ),
  user_stats as (
    select ud.user_id,
           coalesce(sum(ud.seconds) filter (where ud.day = v_today), 0)::bigint as today_seconds,
           coalesce(sum(ud.seconds) filter (where ud.day >= v_week_start), 0)::bigint as week_seconds,
           coalesce(sum(ud.seconds), 0)::bigint as range_seconds,
           count(*) filter (where ud.seconds > 0)::integer as active_days,
           max(ud.last_end) as last_study_at
    from user_days ud
    group by ud.user_id
  ),
  live as (
    select mu.user_id,
           case
             when ls.status is not null and ls.status <> 'offline'
                  and ls.lease_expires_at > now() then ls.status
             when ls.user_id is null and lp.status is not null and lp.status <> 'offline'
                  and lp.updated_at > now() - interval '3 minutes' then lp.status
             else 'offline'
           end as status,
           case
             when ls.status is not null and ls.status <> 'offline'
                  and ls.lease_expires_at > now() then ls.started_at
             when ls.user_id is null and lp.status is not null and lp.status <> 'offline'
                  and lp.updated_at > now() - interval '3 minutes' then lp.started_at
           end as started_at
    from member_users mu
    left join public.user_live_presence_state ls on ls.user_id = mu.user_id
    left join public.presence lp on lp.user_id = mu.user_id
  ),
  member_json as (
    select m.group_id,
           jsonb_agg(
             jsonb_build_object(
               'user_id', m.user_id,
               'display_name', m.display_name,
               'status', coalesce(l.status, 'offline'),
               'live_started_at', l.started_at,
               'today_seconds', coalesce(us.today_seconds, 0),
               'week_seconds', coalesce(us.week_seconds, 0),
               'range_seconds', coalesce(us.range_seconds, 0),
               'active_days', coalesce(us.active_days, 0),
               'last_study_at', us.last_study_at
             )
             order by coalesce(us.week_seconds, 0) desc, m.display_name
           ) as members,
           count(*)::integer as member_count
    from members m
    left join user_stats us on us.user_id = m.user_id
    left join live l on l.user_id = m.user_id
    group by m.group_id
  ),
  daily_json as (
    select mg.id as group_id,
           jsonb_agg(
             jsonb_build_object(
               'day', d.day,
               'seconds', coalesce(t.seconds, 0),
               'active_members', coalesce(t.active_members, 0)
             )
             order by d.day
           ) as daily
    from my_groups mg
    cross join lateral (
      select generate_series(v_from, v_today, interval '1 day')::date as day
    ) d
    left join lateral (
      select sum(ud.seconds)::bigint as seconds,
             count(distinct ud.user_id)::integer as active_members
      from members m
      join user_days ud on ud.user_id = m.user_id and ud.day = d.day
      where m.group_id = mg.id
    ) t on true
    group by mg.id
  )
  select jsonb_build_object(
           'generated_at', now(),
           'today', v_today,
           'week_start', v_week_start,
           'from', v_from,
           'days', v_days,
           'groups', coalesce(
             (select jsonb_agg(
                       jsonb_build_object(
                         'id', mg.id,
                         'name', mg.name,
                         'created_by_me', mg.created_by_me,
                         'member_count', coalesce(mj.member_count, 0),
                         'members', coalesce(mj.members, '[]'::jsonb),
                         'daily', coalesce(dj.daily, '[]'::jsonb)
                       )
                       order by mg.created_at, mg.name
                     )
              from my_groups mg
              left join member_json mj on mj.group_id = mg.id
              left join daily_json dj on dj.group_id = mg.id),
             '[]'::jsonb
           )
         )
  into v_result;

  return v_result;
end;
$$;

revoke all on function public.teacher_group_overview(integer) from public;
revoke all on function public.teacher_group_overview(integer) from anon;
grant execute on function public.teacher_group_overview(integer) to authenticated;

comment on function public.teacher_group_overview(integer) is
  'WP-958: salt okunur öğretmen özeti; yalnız çağıranın kurucusu/admin''i olduğu grupların aktif üyeleri.';
