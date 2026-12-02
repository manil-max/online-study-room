-- 0154_report_collector_runtime_config.sql
-- WP-966: aylik rapor toplayicisi (`monthly-report-collector`) her ay patliyordu.
--
-- BULGU (production + staging, cron.job_run_details): 2026-10-02, 11-02 ve
-- 12-02 kosulari `failed`:
--   null value in column "url" of relation "http_request_queue"
-- `0035`/`0125` cron govdesi URL'yi ve anahtari `app.settings.*` GUC'larindan
-- okuyordu. Bu GUC'lar hicbir ortamda tanimli degil (barindirilan Supabase'de
-- `alter database ... set app.settings.*` yapilmadi), Vault da bos. Sonuc:
-- URL null, istek kuyruga hic girmedi, aylik rapor hic toplanmadi.
--
-- Calisan isler bu sorunu yasamiyor cunku GUC degil, edge function'in kendi
-- ortamindan YAZDIGI tek satirlik yapilandirma tablosunu okuyorlar:
--   * push-dispatch-retry-worker -> push_dispatch_runtime_config (0067)
--   * account-purge-worker       -> account_purge_runtime_config (0113)
-- Bu migration rapor toplayicisini ayni desene tasir:
--   * `report_collector_runtime_config` (singleton; base URL + cron secret),
--     yalniz service_role.
--   * `_request_scheduled_collect_reports()`: yapilandirma yoksa SESSIZCE
--     cikar (cron kosusu artik `failed` yazmaz). Base URL kendi satirinda
--     yoksa zaten yapilandirilmis `push_dispatch_runtime_config`
--     satirindan alinir (sir degil, proje URL'si).
--   * `monthly-report-collector` ayni aralikla (`0 6 2 * *`) bu fonksiyonu
--     cagirir.
-- Secret degeri SQL'de YOKTUR. Satiri `collect-reports` edge function'i
-- `{"action":"configure_collector"}` istegiyle kendi `CRON_SECRET`
-- ortam degiskeninden yazar (purge-accounts `configure_purge` ile ayni).
--
-- Geri alma (Rollback):
--   select cron.unschedule(jobid) from cron.job where jobname = 'monthly-report-collector';
--   drop function if exists public._request_scheduled_collect_reports();
--   drop table if exists public.report_collector_runtime_config;
--   (eski govde 0125'te; GUC'lar tanimli olmadigi icin geri almak isi
--   yeniden bozuk hale getirir.)

create table if not exists public.report_collector_runtime_config (
  singleton boolean primary key default true check (singleton),
  functions_base_url text,
  cron_secret text,
  updated_at timestamptz not null default now()
);

alter table public.report_collector_runtime_config enable row level security;
revoke all on table public.report_collector_runtime_config from public, anon, authenticated;
grant select, insert, update, delete
  on table public.report_collector_runtime_config to service_role;

comment on table public.report_collector_runtime_config is
  'WP-966: monthly-report-collector icin base URL + cron secret. '
  'collect-reports configure_collector yazar; secret burada SQL ile yazilmaz.';

create or replace function public._request_scheduled_collect_reports()
returns void
language plpgsql
security definer
set search_path = public, extensions
as $$
declare
  v_base_url text;
  v_secret text;
begin
  select nullif(c.functions_base_url, ''), nullif(c.cron_secret, '')
  into v_base_url, v_secret
  from public.report_collector_runtime_config c
  where c.singleton = true;

  if v_base_url is null and to_regclass('public.push_dispatch_runtime_config') is not null then
    select nullif(p.functions_base_url, '')
    into v_base_url
    from public.push_dispatch_runtime_config p
    where p.singleton = true;
  end if;

  -- Yapilandirma yoksa sessizce cik. Secret veya endpoint HICBIR hata
  -- mesajina yazilmaz.
  if v_base_url is null or v_secret is null then
    return;
  end if;

  perform net.http_post(
    url := rtrim(v_base_url, '/') || '/functions/v1/collect-reports',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'x-cron-secret', v_secret
    ),
    body := jsonb_build_object('source', 'scheduled_collect')
  );
end;
$$;

revoke all on function public._request_scheduled_collect_reports()
  from public, anon, authenticated;
grant execute on function public._request_scheduled_collect_reports()
  to service_role;

comment on function public._request_scheduled_collect_reports() is
  'WP-966: monthly-report-collector cagirir; yapilandirma yoksa sessizce cikar.';

do $wp966$
declare
  v_job record;
begin
  if not exists (select 1 from pg_namespace where nspname = 'cron') then
    raise notice 'pg_cron yok -- monthly-report-collector guncellenmedi.';
    return;
  end if;

  for v_job in
    select jobid from cron.job where jobname = 'monthly-report-collector'
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;

  perform cron.schedule(
    'monthly-report-collector',
    '0 6 2 * *',
    'select public._request_scheduled_collect_reports()'
  );
end
$wp966$;

notify pgrst, 'reload schema';
