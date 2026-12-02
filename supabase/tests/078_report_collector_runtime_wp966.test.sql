-- 078_report_collector_runtime_wp966.test.sql
-- WP-966 (migration `0154`): aylik rapor toplayicisi URL/secret'i GUC'tan
-- degil, calisan islerle ayni desende yapilandirma tablosundan okur.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;

select plan(8);

select ok(
  to_regprocedure('public._request_scheduled_collect_reports()') is not null,
  '01 scheduler function exists'
);

select ok(
  not exists (select 1 from pg_namespace where nspname = 'cron')
  or exists (
    select 1 from cron.job
     where jobname = 'monthly-report-collector'
       and schedule = '0 6 2 * *'
       and command = 'select public._request_scheduled_collect_reports()'
  ),
  '02 monthly-report-collector calls the scheduler function on the same schedule'
);

select ok(
  not exists (select 1 from pg_namespace where nspname = 'cron')
  or not exists (
    select 1 from cron.job
     where jobname = 'monthly-report-collector'
       and command like '%app.settings%'
  ),
  '03 cron body no longer reads the undefined app.settings GUCs'
);

select ok(
  not has_table_privilege('authenticated', 'public.report_collector_runtime_config', 'select')
    and not has_table_privilege('anon', 'public.report_collector_runtime_config', 'select'),
  '04 runtime config (carries the secret) is closed to clients'
);

select ok(
  not has_function_privilege('authenticated', 'public._request_scheduled_collect_reports()', 'execute')
    and not has_function_privilege('anon', 'public._request_scheduled_collect_reports()', 'execute'),
  '05 scheduler function is closed to clients'
);

-- Yapilandirma yoksa sessizce cikar: kuyruga istek girmez, hata yok.
delete from public.report_collector_runtime_config;
create temporary table _q0 on commit drop as
select count(*)::bigint n from net.http_request_queue;

select lives_ok(
  $$select public._request_scheduled_collect_reports()$$,
  '06 unconfigured call does not fail (cron run no longer marked failed)'
);
select is(
  (select count(*)::bigint from net.http_request_queue),
  (select n from _q0),
  '07 unconfigured call queues no request'
);

-- Yapilandirilinca dogru adrese tek istek gider.
insert into public.report_collector_runtime_config (singleton, functions_base_url, cron_secret)
values (true, 'https://wp966fixtureprojectx.supabase.co/', 'wp966-fixture-secret');
select public._request_scheduled_collect_reports();

select is(
  (select url from net.http_request_queue order by id desc limit 1),
  'https://wp966fixtureprojectx.supabase.co/functions/v1/collect-reports',
  '08 configured call posts to collect-reports'
);

select * from finish();
rollback;
