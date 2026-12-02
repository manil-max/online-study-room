-- 073_timer_command_retention_wp944.test.sql
-- WP-944 (migration `0148`): 30 gunden eski sayac komutlari silinir,
-- yenilerine dokunulmaz.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
\ir _fixtures/base_seed.psql

\set owner '10000000-0000-0000-0000-000000000944'
\set device '30000000-0000-0000-0000-000000000944'

select plan(5);

insert into auth.users (id, email, raw_user_meta_data)
values (:'owner', 'fixture-timer-retention-wp944@example.invalid', '{"display_name":"Fixture"}'::jsonb);

insert into public.push_devices (
  id, user_id, installation_id, fcm_token, app_channel, app_version
) values (
  :'device', :'owner', 'wp944-installation-0001',
  'wp944-fcm-token-000000000000000000', 'local', '1.0.0'
);

select ok(
  exists (select 1 from cron.job where jobname = 'timer-command-retention'),
  '00 gunluk is zamanlanmis'
);

select ok(
  not has_function_privilege('authenticated', 'public.timer_command_retention_sweep()', 'execute'),
  '01 son kullanici temizligi tetikleyemez'
);

insert into public.global_timer_commands
  (user_id, command_id, device_id, action, request_fingerprint, result_code, result_snapshot, created_at)
values
  (:'owner', gen_random_uuid(), :'device', 'heartbeat', '{}'::jsonb, 'applied', '{}'::jsonb, now() - interval '40 days'),
  (:'owner', gen_random_uuid(), :'device', 'start', '{}'::jsonb, 'applied', '{}'::jsonb, now() - interval '31 days'),
  (:'owner', gen_random_uuid(), :'device', 'stop', '{}'::jsonb, 'applied', '{}'::jsonb, now() - interval '29 days'),
  (:'owner', gen_random_uuid(), :'device', 'start', '{}'::jsonb, 'applied', '{}'::jsonb, now());

select is(public.timer_command_retention_sweep(), 2, '02 iki eski komut silindi');

select is(
  (select count(*)::int from public.global_timer_commands where user_id = :'owner'),
  2,
  '03 30 gunden yeni komutlar kaldi'
);

select is(public.timer_command_retention_sweep(), 0, '04 ikinci kosum bir sey silmez');

select * from finish();
rollback;
