-- 079_admin_panel_gaps_wp974.test.sql
-- WP-974 (migration `0157`): yonetim paneli grup mesajlari (denetim kayitli),
-- canli sayilar, uye rolu degistirme ve dort fonksiyonun anon kapanisi.
-- Izolasyon 077 ile ayni: uretilmis kimlikler, base_seed okunmaz.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select
  gen_random_uuid() as u_admin,
  gen_random_uuid() as u_owner,
  gen_random_uuid() as u_member,
  gen_random_uuid() as u_other,
  gen_random_uuid() as g_main,
  gen_random_uuid() as g_orphan
\gset

insert into auth.users (id, email, raw_user_meta_data, created_at, updated_at)
values
  (:'u_admin',  'wp974-admin-'  || :'u_admin'::text  || '@example.invalid',
   '{"display_name":"WP974 Admin"}'::jsonb,  now(), now()),
  (:'u_owner',  'wp974-owner-'  || :'u_owner'::text  || '@example.invalid',
   '{"display_name":"WP974 Owner"}'::jsonb,  now(), now()),
  (:'u_member', 'wp974-member-' || :'u_member'::text || '@example.invalid',
   '{"display_name":"WP974 Member"}'::jsonb, now(), now()),
  (:'u_other',  'wp974-other-'  || :'u_other'::text  || '@example.invalid',
   '{"display_name":"WP974 Other"}'::jsonb,  now(), now());
insert into public.app_admins (user_id) values (:'u_admin'::uuid);

insert into public.groups (id, name, invite_code, created_by, created_at)
values
  (:'g_main',   'WP974 Main',   'W974' || left(:'g_main'::text, 6),   :'u_owner', now()),
  (:'g_orphan', 'WP974 Orphan', 'W974' || left(:'g_orphan'::text, 6), :'u_owner', now());
insert into public.group_members (group_id, user_id, role, joined_at)
values
  (:'g_main', :'u_owner',  'admin',  now()),
  (:'g_main', :'u_member', 'member', now()),
  -- Sahibi admin olmayan eski grup: tek admin u_other.
  (:'g_orphan', :'u_owner', 'member', now()),
  (:'g_orphan', :'u_other', 'admin',  now());

insert into public.class_messages (group_id, user_id, body, created_at)
values
  (:'g_main', :'u_owner',  'merhaba sinif',      now() - interval '3 minutes'),
  (:'g_main', :'u_member', 'yuzde 100%_ hazir',  now() - interval '2 minutes'),
  (:'g_main', :'u_member', 'son mesaj',          now() - interval '1 minute');

select plan(29);

-- 1) Anon yuzeyi kapali.
select ok(not has_function_privilege('anon', 'public.admin_dashboard_summary()', 'execute'),
  '01 anon cannot execute admin_dashboard_summary');
select ok(not has_function_privilege('anon', 'public.admin_update_feedback_status(uuid,text)', 'execute'),
  '02 anon cannot execute admin_update_feedback_status');
select ok(not has_function_privilege('anon', 'public.admin_set_feedback_archived(uuid,boolean)', 'execute'),
  '03 anon cannot execute admin_set_feedback_archived');
select ok(not has_function_privilege('anon', 'public.admin_feedback_tickets(text)', 'execute'),
  '04 anon cannot execute legacy admin_feedback_tickets(text)');
select ok(has_function_privilege('authenticated', 'public.admin_dashboard_summary()', 'execute'),
  '05 authenticated keeps admin_dashboard_summary');
select ok(
  not has_function_privilege('anon', 'public.admin_group_messages(uuid,text,timestamptz,integer)', 'execute')
  and not has_function_privilege('anon', 'public.admin_live_counts()', 'execute')
  and not has_function_privilege('anon', 'public.admin_set_member_role(uuid,uuid,text,text)', 'execute'),
  '06 anon cannot execute the new admin RPCs');
select ok(
  has_function_privilege('authenticated', 'public.admin_group_messages(uuid,text,timestamptz,integer)', 'execute')
  and has_function_privilege('authenticated', 'public.admin_live_counts()', 'execute')
  and has_function_privilege('authenticated', 'public.admin_set_member_role(uuid,uuid,text,text)', 'execute'),
  '07 authenticated can execute the new admin RPCs (body gates them)');

-- 2) Admin olmayan reddedilir.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'u_member', true);
select throws_ok(
  format('select * from public.admin_group_messages(%L)', :'g_main'),
  '42501', null, '08 non-admin cannot read group messages');
select throws_ok('select public.admin_live_counts()',
  '42501', null, '09 non-admin cannot read live counts');
select throws_ok(
  format('select public.admin_set_member_role(%L, %L, %L)', :'g_main', :'u_member', 'admin'),
  '42501', null, '10 non-admin cannot change roles');
select throws_ok(
  format('select public.admin_user_detail(%L)', :'u_owner'),
  '42501', null, '10b non-admin cannot open a member dossier');
reset role;

-- 3) Admin mesajlari okur; arama, sayfalama, yazar adi.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'u_admin', true);

select is(
  (select count(*)::integer from public.admin_group_messages(:'g_main'::uuid)),
  3, '11 admin sees all messages of a group they are not a member of');
select is(
  (select body from public.admin_group_messages(:'g_main'::uuid) limit 1),
  'son mesaj', '12 newest message first');
select is(
  (select display_name from public.admin_group_messages(:'g_main'::uuid) limit 1),
  'WP974 Member', '13 author display name is returned');
select is(
  (select count(*)::integer from public.admin_group_messages(:'g_main'::uuid, 'MERHABA')),
  1, '14 query is case-insensitive');
select is(
  (select count(*)::integer from public.admin_group_messages(:'g_main'::uuid, '%_')),
  1, '15 LIKE wildcards in the query are matched literally');
select is(
  (select count(*)::integer from public.admin_group_messages(
     :'g_main'::uuid, null, now() - interval '90 seconds', 1)),
  1, '16 p_before + p_limit page older messages');
select is(
  (select bool_or(is_quarantined) from public.admin_group_messages(:'g_main'::uuid)),
  false, '17 quarantine flag is returned');
reset role;

select is(
  (select count(*)::integer from public.admin_audit_logs
   where admin_id = :'u_admin'::uuid and action = 'group_messages:view'
     and reason like 'group=' || :'g_main' || '%'),
  7, '18 every admin_group_messages call writes an audit row');

-- 4) Canli sayilar.
insert into public.user_live_presence_state
  (user_id, status, started_at, today_seconds, lease_expires_at, state_version, updated_at)
values
  (:'u_owner',  'studying', now() - interval '1 hour', 0, now() + interval '90 seconds', 1, now()),
  (:'u_member', 'onBreak',  now() - interval '1 hour', 0, now() - interval '5 minutes', 1, now() - interval '3 days');

-- Beklenen sayi RLS disinda (sahip rolu) hesaplanir.
select count(*)::integer as live_expected
from public.user_live_presence_state
where status <> 'offline' and lease_expires_at > now() \gset

set local role authenticated;
select set_config('request.jwt.claim.sub', :'u_admin', true);
select is(
  (public.admin_live_counts()->>'live_now')::integer,
  :live_expected,
  '19 live_now counts only non-offline rows with a valid lease');
select ok(
  (public.admin_live_counts()->>'active_7d')::integer
    >= (public.admin_live_counts()->>'active_24h')::integer + 1,
  '20 a 3-day-old presence counts for 7d but not 24h');

-- 5) Rol degistirme.
select is(
  public.admin_set_member_role(:'g_main'::uuid, :'u_member'::uuid, 'admin', 'test')->>'role',
  'admin', '21 admin promotes a member');
select throws_ok(
  format('select public.admin_set_member_role(%L, %L, %L)', :'g_main', :'u_owner', 'member'),
  'P0001', 'cannot_demote_group_owner', '22 group owner cannot be demoted');
select throws_ok(
  format('select public.admin_set_member_role(%L, %L, %L)', :'g_orphan', :'u_other', 'member'),
  'P0001', 'last_group_admin', '23 last active admin cannot be demoted');
reset role;

select is(
  (select count(*)::integer from public.admin_audit_logs
   where admin_id = :'u_admin'::uuid and action = 'group_member_role:admin'
     and target_user_id = :'u_member'::uuid),
  1, '24 role change writes an audit row');

-- 6) Uye detay dosyasi.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'u_admin', true);
select is(
  jsonb_array_length(public.admin_user_detail(:'u_owner'::uuid)->'groups'),
  2, '25 dossier lists every group membership');
select is(
  (select g->>'role' from jsonb_array_elements(
     public.admin_user_detail(:'u_owner'::uuid)->'groups') g
   where g->>'group_id' = :'g_orphan'),
  'member', '26 dossier carries the role per group');
select is(
  (public.admin_user_detail(:'u_owner'::uuid)->'live'->>'status'),
  'studying', '27 dossier carries the live status');
reset role;

select is(
  (select count(*)::integer from public.admin_audit_logs
   where admin_id = :'u_admin'::uuid and action = 'user_detail:view'
     and target_user_id = :'u_owner'::uuid),
  3, '28 every dossier view writes an audit row');

select * from finish();
rollback;
