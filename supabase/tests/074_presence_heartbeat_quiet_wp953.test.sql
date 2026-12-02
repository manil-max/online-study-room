-- 074_presence_heartbeat_quiet_wp953.test.sql
-- WP-953 (migration `0150`): heartbeat yalnız gerektiğinde yayınlanan
-- satırlara yazar; durum değişimi her zaman yazılır.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
\ir _fixtures/base_seed.psql
select plan(9);

\set alpha '10000000-0000-0000-0000-000000000001'
\set grp '20000000-0000-0000-0000-000000000953'

insert into public.groups (id, name, invite_code, created_by, created_at)
values (:'grp', 'Quiet Heartbeat', 'QUIET953', :'alpha', clock_timestamp());
insert into public.group_members (group_id, user_id, role, joined_at)
values (:'grp', :'alpha', 'admin', clock_timestamp());

set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select public.apply_multi_group_presence_state('studying', clock_timestamp(), 60, null);
select public.heartbeat_multi_group_presence();
reset role;

-- 1) İlk heartbeat kısa apply lease'ini uzun ufka taşır.
select ok(
  (select min(lease_expires_at) from public.group_live_presence where user_id = :'alpha')
    > clock_timestamp() + interval '150 seconds',
  '01 first heartbeat stretches fan-out lease to the long horizon'
);
select ok(
  (select lease_expires_at from public.user_live_presence_state where user_id = :'alpha')
    between clock_timestamp() + interval '90 seconds' and clock_timestamp() + interval '110 seconds',
  '02 canonical lease is now + 100 seconds'
);

-- 2) Ufuk genişken heartbeat fan-out satırına dokunmaz (realtime mesajı yok).
create temporary table _before on commit drop as
select group_id, projected_at, lease_expires_at
from public.group_live_presence where user_id = :'alpha';

set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select public.heartbeat_multi_group_presence();
reset role;

select is(
  (select count(*)::int from public.group_live_presence g
     join _before b using (group_id)
    where g.user_id = :'alpha'
      and g.projected_at = b.projected_at
      and g.lease_expires_at = b.lease_expires_at),
  (select count(*)::int from _before),
  '03 heartbeat with a wide horizon leaves every fan-out row untouched'
);

-- 3) Ufuk daralınca (100 sn altı) tek yazımla yenilenir.
update public.group_live_presence
set lease_expires_at = clock_timestamp() + interval '30 seconds'
where user_id = :'alpha';

set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select public.heartbeat_multi_group_presence();
reset role;

select ok(
  (select min(lease_expires_at) from public.group_live_presence where user_id = :'alpha')
    > clock_timestamp() + interval '150 seconds',
  '04 narrowed horizon is renewed'
);

-- 4) Legacy presence: yalnız-heartbeat güncellemesi aktif kanonik durumda atlanır.
insert into public.presence (user_id, group_id, status, started_at, today_seconds, updated_at)
values (:'alpha', :'grp', 'studying', clock_timestamp() - interval '10 minutes', 60,
        clock_timestamp() - interval '1 hour');

update public.presence
set updated_at = clock_timestamp()
where user_id = :'alpha';

select ok(
  (select updated_at from public.presence where user_id = :'alpha')
    < clock_timestamp() - interval '30 minutes',
  '05 heartbeat-only legacy update is skipped while canonical state is active'
);

-- 5) Durum değişimi her zaman yazılır.
update public.presence
set status = 'onBreak', updated_at = clock_timestamp()
where user_id = :'alpha';

select is(
  (select status from public.presence where user_id = :'alpha'),
  'onBreak',
  '06 status change is written'
);

update public.presence
set today_seconds = 120, updated_at = clock_timestamp()
where user_id = :'alpha';

select is(
  (select today_seconds from public.presence where user_id = :'alpha'),
  120,
  '07 today_seconds change is written'
);

-- 6) Kanonik durum yoksa (projeksiyonsuz eski akış) heartbeat eskisi gibi yazılır.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select public.apply_multi_group_presence_state('offline', null, 0, null);
reset role;

update public.presence
set updated_at = clock_timestamp() - interval '1 hour'
where user_id = :'alpha';
update public.presence
set updated_at = clock_timestamp()
where user_id = :'alpha';

select ok(
  (select updated_at from public.presence where user_id = :'alpha')
    > clock_timestamp() - interval '1 minute',
  '08 legacy heartbeat is written when no active canonical state exists'
);

-- 7) Çevrimdışı kullanıcının heartbeat'i hâlâ reddedilir.
set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select throws_ok(
  $$select public.heartbeat_multi_group_presence()$$,
  'presence_state_not_active',
  '09 heartbeat still refuses an offline state'
);
reset role;

select * from finish();
rollback;
