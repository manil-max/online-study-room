-- 076_presence_fanout_horizon_wp962.test.sql
-- WP-962 (migration `0152`): fan-out ufku 300 sn, yenileme eşiği 150 sn;
-- kanonik lease 100 sn kalır ve süpürücü ona göre çalışır.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
\ir _fixtures/base_seed.psql
select plan(7);

\set alpha '10000000-0000-0000-0000-000000000001'
\set grp '20000000-0000-0000-0000-000000000962'

insert into public.groups (id, name, invite_code, created_by, created_at)
values (:'grp', 'Horizon 300', 'HORZ962', :'alpha', clock_timestamp());
insert into public.group_members (group_id, user_id, role, joined_at)
values (:'grp', :'alpha', 'admin', clock_timestamp());

set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select public.apply_multi_group_presence_state('studying', clock_timestamp(), 60, null);
select public.heartbeat_multi_group_presence();
reset role;

select ok(
  (select min(lease_expires_at) from public.group_live_presence where user_id = :'alpha')
    between clock_timestamp() + interval '290 seconds' and clock_timestamp() + interval '310 seconds',
  '01 fan-out lease is now + 300 seconds'
);
select ok(
  (select lease_expires_at from public.user_live_presence_state where user_id = :'alpha')
    between clock_timestamp() + interval '90 seconds' and clock_timestamp() + interval '110 seconds',
  '02 canonical lease stays now + 100 seconds'
);
select is(
  (select count(distinct lease_expires_at)::int from public.group_live_presence where user_id = :'alpha'),
  1,
  '03 every fan-out row carries one lease'
);

-- Eşiğin üstünde (160 sn kaldı): dokunulmaz.
update public.group_live_presence
set lease_expires_at = clock_timestamp() + interval '160 seconds'
where user_id = :'alpha';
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
  '04 horizon above 150 seconds is left untouched (no realtime message)'
);

-- Eşiğin altında (140 sn kaldı): 300 sn ile yenilenir.
update public.group_live_presence
set lease_expires_at = clock_timestamp() + interval '140 seconds'
where user_id = :'alpha';

set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select public.heartbeat_multi_group_presence();
reset role;

select ok(
  (select min(lease_expires_at) from public.group_live_presence where user_id = :'alpha')
    > clock_timestamp() + interval '290 seconds',
  '05 horizon below 150 seconds is renewed to 300 seconds'
);

-- Süpürücü kanonik lease'e bakar: kanonik dolunca uzun fan-out ufku
-- kullanıcıyı canlı tutmaz.
update public.user_live_presence_state
set lease_expires_at = clock_timestamp() - interval '1 second'
where user_id = :'alpha';
select public.expire_multi_group_presence_leases(100);

select is(
  (select count(*)::int from public.group_live_presence where user_id = :'alpha'),
  0,
  '06 sweeper removes fan-out rows once the canonical lease expires'
);

set local role authenticated;
select set_config('request.jwt.claim.sub', :'alpha', true);
select throws_ok(
  $$select public.heartbeat_multi_group_presence()$$,
  'presence_state_not_active',
  '07 heartbeat refuses the swept (offline) state'
);
reset role;

select * from finish();
rollback;
