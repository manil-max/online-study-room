-- 0153_admin_insight_last_seen_canonical.sql
-- WP-963: yonetim "son gorulme" kanonik presence durumunu da okur.
--
-- `admin_user_insight` (0137) son gorulmeyi `greatest(auth.users.last_sign_in_at,
-- presence.updated_at)` ile hesapliyordu. 0150'den beri aktif kanonik durumu
-- olan kullanicinin yalniz-heartbeat legacy guncellemesi atlanir; projection
-- modundaki istemci legacy `presence` satirini hic yazmaz. Iki durumda da
-- calisan kullanicinin son gorulmesi bayatlar.
--
-- Duzeltme yalniz o ifadedir: `user_live_presence_state.updated_at` (her
-- heartbeat ve durum degisiminde yazilir, yayinlanmaz) greatest'e eklendi.
-- Govdenin geri kalani 0137 ile birebir aynidir; imza, grant ve yorum ayni.
--
-- Geri alma (Rollback): 0137'deki govdeyi `create or replace` ile geri koyan
-- ileri migration. Veri etkisi yoktur.

create or replace function public.admin_user_insight(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = public
stable
as $wp777$
declare
  v_against        bigint  := 0;
  v_against_upheld bigint  := 0;
  v_filed          bigint  := 0;
  v_filed_upheld   bigint  := 0;
  v_display_name   text;
  v_email          text;
  v_created_at     timestamptz;
  v_last_seen_at   timestamptz;
  v_study_seconds  bigint  := 0;
  v_streak_days    integer := 0;
  v_group_names    text[]  := '{}'::text[];
  v_is_deleted     boolean := false;
begin
  -- Tek yetkilendirme katmani sunucudur; istemci kontrolu kozmetiktir. Bu
  -- fonksiyon bir kullanicinin e-postasini ve tum sikayet gecmisini acar.
  if not public.is_super_admin() then
    raise exception 'not_super_admin' using errcode = '42501';
  end if;

  -- -------------------------------------------------------------------------
  -- 1) Iki yonun sayimi tek taramada
  -- -------------------------------------------------------------------------
  with resolved as (
    select
      r.reporter_id,
      r.target_type,
      -- Guvenli cevrim (yukaridaki nota bakiniz).
      case
        when r.target_id ~*
          '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then r.target_id::uuid
      end as target_uuid,
      -- Vaka varsa gercek odur; `case_id` tasimayan tarihsel satirlarda raporun
      -- kendi durumu kullanilir. Ikisi zaten senkron tutuluyor: vaka kapaninca
      -- 0104:259 ve 0105:524 raporun `status` kolonunu da yazar.
      coalesce(c.status, r.status) as effective_status
    from public.ugc_reports r
    left join public.moderation_cases c on c.id = r.case_id
  ), flagged as (
    select
      x.effective_status,
      (x.reporter_id = p_user_id) as is_filed,
      (
        (x.target_type in ('user', 'profile') and x.target_uuid = p_user_id)
        or (
          x.target_type = 'message'
          and exists (
            select 1
              from public.class_messages m
             where m.id = x.target_uuid
               and m.user_id = p_user_id
          )
        )
      ) as is_against
    from resolved x
  )
  select
    count(*) filter (where f.is_against),
    count(*) filter (where f.is_against and f.effective_status = 'resolved'),
    count(*) filter (where f.is_filed),
    count(*) filter (where f.is_filed and f.effective_status = 'resolved')
    into v_against, v_against_upheld, v_filed, v_filed_upheld
    from flagged f;

  -- -------------------------------------------------------------------------
  -- 2) Hesap bilgisi
  -- -------------------------------------------------------------------------
  -- 🔴 Her `select ... into` AYRI tutuldu: plpgsql'de satir bulamayan bir
  -- `into` hedeflerin HEPSINI NULL'a ceker. Tek sorguda birlestirmek, profili
  -- silinmis bir kullanicida hesap tarihini de silerdi.
  select u.email, u.created_at, u.last_sign_in_at
    into v_email, v_created_at, v_last_seen_at
    from auth.users u
   where u.id = p_user_id;

  select p.display_name
    into v_display_name
    from public.profiles p
   where p.id = p_user_id;

  -- `auth.users` satiri gitmisse profil tarihine dus. Bu dal yalnizca deger
  -- zaten bosken calistigi icin dolu bir tarihi ezmez.
  if v_created_at is null then
    select p.created_at
      into v_created_at
      from public.profiles p
     where p.id = p_user_id;
  end if;

  -- Skaler alt sorgu satir yoksa NULL doner; `greatest` NULL'lari yok sayar.
  -- WP-963: 0150'den beri legacy `presence` heartbeat'i aktif kanonik
  -- durumda yazilmaz ve projection modu legacy satiri hic yazmaz; canli
  -- olmanin kaniti kanonik `user_live_presence_state.updated_at`'tir.
  v_last_seen_at := greatest(
    v_last_seen_at,
    (select pr.updated_at from public.presence pr where pr.user_id = p_user_id),
    (select ls.updated_at from public.user_live_presence_state ls
      where ls.user_id = p_user_id)
  );

  v_is_deleted :=
    not exists (select 1 from auth.users u where u.id = p_user_id)
    or exists (
      select 1
        from public.account_deletion_requests d
       where d.user_id = p_user_id
         and d.status in ('requested', 'scheduled', 'processing', 'failed')
    );

  -- -------------------------------------------------------------------------
  -- 3) Kullanim baglami: gercekten calisan biri mi?
  -- -------------------------------------------------------------------------
  -- Kumeleme fonksiyonlari hic satir olmasa da tek satir dondurdugu icin
  -- asagidaki iki `into` bos kullanicida da guvenlidir.
  select coalesce(sum(s.duration_seconds), 0)
    into v_study_seconds
    from public.study_sessions s
   where s.user_id = p_user_id;

  v_streak_days := coalesce(public._current_fire_streak_days(p_user_id), 0);

  select coalesce(array_agg(g.name order by g.name), '{}'::text[])
    into v_group_names
    from public.group_members gm
    join public.groups g on g.id = gm.group_id
   where gm.user_id = p_user_id
     and gm.left_at is null;

  -- 🔴 Anahtarlar `AdminUserInsight.fromWire` ile BIREBIR ayni olmak
  -- zorundadir; eslesmeyen bir anahtar ekranda sessizce sifir gosterir.
  return jsonb_build_object(
    'user_id',                p_user_id,
    'reports_against',        v_against,
    'reports_against_upheld', v_against_upheld,
    'reports_filed',          v_filed,
    'reports_filed_upheld',   v_filed_upheld,
    'display_name',           v_display_name,
    'email',                  v_email,
    'account_created_at',     v_created_at,
    'last_seen_at',           v_last_seen_at,
    'total_study_seconds',    v_study_seconds,
    'current_streak_days',    v_streak_days,
    'group_names',            to_jsonb(v_group_names),
    'is_deleted',             v_is_deleted
  );
end;
$wp777$;

revoke all on function public.admin_user_insight(uuid) from public, anon;
grant execute on function public.admin_user_insight(uuid) to authenticated;

comment on function public.admin_user_insight(uuid) is
  'WP-777: super-admin moderation dossier; resolves ugc_reports in both '
  'directions (reported/reporting), upheld = case status resolved. '
  'WP-963: last_seen_at also reads canonical live presence state.';
