-- 077_admin_insight_last_seen_wp963.test.sql
-- WP-963 (migration `0153`): yonetim "son gorulme" kanonik canli durumu da okur.
-- Izolasyon 064 ile ayni: uretilmis kimlikler, base_seed okunmaz.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select
  gen_random_uuid() as u_admin,
  gen_random_uuid() as u_live,
  gen_random_uuid() as u_legacy
\gset

insert into auth.users (id, email, raw_user_meta_data, created_at, updated_at)
values
  (:'u_admin',  'wp963-admin-'  || :'u_admin'::text  || '@example.invalid',
   '{"display_name":"WP963 Admin"}'::jsonb,  now() - interval '30 days', now()),
  (:'u_live',   'wp963-live-'   || :'u_live'::text   || '@example.invalid',
   '{"display_name":"WP963 Live"}'::jsonb,   now() - interval '30 days', now()),
  (:'u_legacy', 'wp963-legacy-' || :'u_legacy'::text || '@example.invalid',
   '{"display_name":"WP963 Legacy"}'::jsonb, now() - interval '30 days', now());
insert into public.app_admins (user_id) values (:'u_admin'::uuid);

-- u_live: legacy satiri 3 saat once, kanonik durum 1 dakika once yazilmis
-- (0150 sonrasi calisan kullanicinin gercek hali).
insert into public.presence (user_id, group_id, status, started_at, today_seconds, updated_at)
values (:'u_live', null, 'studying', now() - interval '4 hours', 0, now() - interval '3 hours');
insert into public.user_live_presence_state
  (user_id, status, started_at, today_seconds, lease_expires_at, state_version, updated_at)
values (:'u_live', 'studying', now() - interval '4 hours', 0,
        now() + interval '99 seconds', 1, now() - interval '1 minute');

-- u_legacy: kanonik satiri yok, yalniz legacy (eski akis) — eski davranis korunur.
insert into public.presence (user_id, group_id, status, started_at, today_seconds, updated_at)
values (:'u_legacy', null, 'offline', null, 0, now() - interval '2 hours');

select plan(3);

set local role authenticated;
select set_config('request.jwt.claim.sub', :'u_admin', true);

select ok(
  (public.admin_user_insight(:'u_live'::uuid)->>'last_seen_at')::timestamptz
    > now() - interval '2 minutes',
  '01 last_seen_at follows the canonical live state, not the stale legacy row'
);

select ok(
  (public.admin_user_insight(:'u_legacy'::uuid)->>'last_seen_at')::timestamptz
    between now() - interval '2 hours 1 minute' and now() - interval '1 hour 59 minutes',
  '02 without a canonical row the legacy presence time is still used'
);

select ok(
  (public.admin_user_insight(:'u_admin'::uuid)->>'last_seen_at') is null,
  '03 user with no sign-in and no presence has no last_seen_at'
);

reset role;
select * from finish();
rollback;
