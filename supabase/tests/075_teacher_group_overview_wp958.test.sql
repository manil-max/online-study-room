-- 075_teacher_group_overview_wp958.test.sql
-- WP-958 (migration `0151`): öğretmen izleme RPC'si yalnız çağıranın
-- kurucusu/admin'i olduğu grupları ve o grupların aktif üyelerini döndürür.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
\ir _fixtures/base_seed.psql
select plan(16);

\set alpha '10000000-0000-0000-0000-000000000001'
\set beta '10000000-0000-0000-0000-000000000002'
\set gamma '10000000-0000-0000-0000-000000000958'
\set delta '10000000-0000-0000-0000-000000000959'
\set grp '20000000-0000-0000-0000-000000000001'
\set other '20000000-0000-0000-0000-000000000958'

-- Fikstür: alpha kurucu, beta üye (bugün 1 saat). gamma sonra ayrılan,
-- delta başka bir grubun kurucusu.
insert into auth.users (id, email, raw_user_meta_data)
values
  (:'gamma', 'fixture-gamma@example.invalid', '{"display_name":"Fixture Gamma"}'::jsonb),
  (:'delta', 'fixture-delta@example.invalid', '{"display_name":"Fixture Delta"}'::jsonb)
on conflict (id) do nothing;

insert into public.group_members (group_id, user_id, role, joined_at)
values (:'grp', :'gamma', 'member', now() - interval '1 day');

insert into public.groups (id, name, invite_code, created_by, created_at)
values (:'other', 'Other Teacher', 'OTHER958', :'delta', now());
insert into public.group_members (group_id, user_id, role, joined_at)
values (:'other', :'delta', 'admin', now());

-- 1) Yüzey: anon çağıramaz, authenticated çağırır.
select ok(
  not has_function_privilege('anon', 'public.teacher_group_overview(integer)', 'execute'),
  '01 anon cannot execute teacher_group_overview'
);
select ok(
  has_function_privilege('authenticated', 'public.teacher_group_overview(integer)', 'execute'),
  '02 authenticated can execute teacher_group_overview'
);

-- 2) Kimliksiz çağrı reddedilir.
set local role authenticated;
select set_config('request.jwt.claim.sub', '', true);
select throws_ok(
  $$select public.teacher_group_overview(30)$$,
  '42501',
  'authentication_required',
  '03 call without a user is rejected'
);
reset role;

-- 3) Kurucu kendi grubunu görür; kendisi listede yok, üyeler var.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select set_config('wp958.overview', public.teacher_group_overview(30)::text, true);
reset role;

create temporary table _g on commit drop as
select g as v
from jsonb_array_elements(current_setting('wp958.overview')::jsonb->'groups') g;

select is(
  (select count(*)::int from _g),
  1,
  '04 founder sees exactly their own group (not the other teacher''s)'
);
select is(
  (select v->>'id' from _g),
  :'grp',
  '05 the visible group is the founder''s group'
);
select ok(
  not exists (
    select 1 from _g, jsonb_array_elements(v->'members') m where m->>'user_id' = :'alpha'
  ),
  '06 caller is not listed among the members'
);
select is(
  (select (m->>'today_seconds')::int from _g, jsonb_array_elements(v->'members') m
    where m->>'user_id' = :'beta'),
  3600,
  '07 member today_seconds comes from completed study_sessions'
);
select ok(
  (select (m->>'week_seconds')::int >= 3600 and (m->>'range_seconds')::int >= 3600
          and (m->>'active_days')::int = 1
     from _g, jsonb_array_elements(v->'members') m where m->>'user_id' = :'beta'),
  '08 week/range totals include today and active_days counts the day'
);
select is(
  (select jsonb_array_length(v->'daily') from _g),
  30,
  '09 daily series has one row per day of the range'
);

-- 4) Salt üye (admin değil) hiçbir grup görmez.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'beta', true);
select is(
  jsonb_array_length(public.teacher_group_overview(30)->'groups'),
  0,
  '10 a plain member sees no groups'
);
reset role;

-- 5) Ayrılan üye listeden düşer.
update public.group_members set left_at = now() where group_id = :'grp' and user_id = :'gamma';
set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select ok(
  not exists (
    select 1
    from jsonb_array_elements(public.teacher_group_overview(30)->'groups') g,
         jsonb_array_elements(g->'members') m
    where m->>'user_id' = :'gamma'
  ),
  '11 a member who left is not listed'
);
reset role;

-- 6) Aktif admin rollü üye (kurucu olmayan) grubu görür.
update public.group_members set left_at = null, role = 'admin'
where group_id = :'grp' and user_id = :'gamma';
set local role authenticated;
select set_config('request.jwt.claim.sub', :'gamma', true);
select ok(
  exists (
    select 1 from jsonb_array_elements(public.teacher_group_overview(30)->'groups') g
    where g->>'id' = :'grp' and (g->>'created_by_me')::boolean = false
  ),
  '12 an active admin-role member sees the group'
);
reset role;

-- 7) Canlı durum: çalışan üye "studying" görünür.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'beta', true);
select public.apply_multi_group_presence_state('studying', clock_timestamp(), 60, null);
select set_config('request.jwt.claim.sub', :'alpha', true);
select is(
  (select m->>'status'
     from jsonb_array_elements(public.teacher_group_overview(30)->'groups') g,
          jsonb_array_elements(g->'members') m
    where m->>'user_id' = :'beta'),
  'studying',
  '13 a member with a live lease shows as studying'
);
reset role;

-- 8) p_days 7..90'a sıkıştırılır.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select is(
  (public.teacher_group_overview(1)->>'days')::int,
  7,
  '14 p_days below 7 is clamped to 7'
);
select is(
  (public.teacher_group_overview(1000)->>'days')::int,
  90,
  '15 p_days above 90 is clamped to 90'
);
reset role;

-- 9) Engel iki yönlü süzülür.
insert into public.user_blocks (blocker_id, blocked_id) values (:'beta', :'alpha');
set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select ok(
  not exists (
    select 1
    from jsonb_array_elements(public.teacher_group_overview(30)->'groups') g,
         jsonb_array_elements(g->'members') m
    where m->>'user_id' = :'beta'
  ),
  '16 a blocked pair is filtered out'
);
reset role;

select * from finish();
rollback;
