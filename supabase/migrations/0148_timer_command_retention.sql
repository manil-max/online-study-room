-- 0148_timer_command_retention.sql
-- WP-944: `global_timer_commands` hic temizlenmiyordu.
--
-- Bu tablo sayac komutlarinin (start/stop/heartbeat) tekrar-gonderim kaydidir:
-- ag koptugunda istemci ayni `command_id` ile yeniden gonderirse sunucu ilk
-- sonucu dondurur, sayac iki kez baslamaz. Bu korumaya dakikalar/saatler
-- icinde gerek vardir. Calisma suresi, istatistik ve XP baska tablolardadir;
-- eski komut satiri hicbir ekranda okunmaz.
--
-- 14 kullanicida 4 ayda ~16.5k satir / 18 MB birikti (ucretsiz plan 500 MB).
-- 30 gunden eski satirlar her gece silinir. 30 gun, cevrimdisi kalmis bir
-- telefonun kuyruktaki komutu cok sonra gondermesine karsi genis paydir;
-- o durumda bile run revision kontrolu eski komutu `stale` olarak reddeder.
--
-- Geri alma (Rollback):
--   select cron.unschedule(jobid) from cron.job where jobname = 'timer-command-retention';
--   drop function if exists public.timer_command_retention_sweep();
-- Silinmis satirlar geri GELMEZ.

create or replace function public.timer_command_retention_sweep()
returns integer
language plpgsql
security definer
set search_path = public
as $$
declare
  v_deleted integer;
begin
  if auth.role() is distinct from 'service_role'
     and current_user not in ('postgres', 'service_role') then
    raise exception 'service_role_required' using errcode = '42501';
  end if;

  delete from public.global_timer_commands
  where created_at < now() - interval '30 days';
  get diagnostics v_deleted = row_count;

  return v_deleted;
end;
$$;

revoke all on function public.timer_command_retention_sweep() from public, anon, authenticated;
grant execute on function public.timer_command_retention_sweep() to service_role;

comment on function public.timer_command_retention_sweep() is
  'WP-944: 30 gunden eski sayac komut kayitlarini siler. Gunluk cron.';

do $migration$
declare
  v_job record;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron')
     or to_regclass('cron.job') is null then
    raise exception 'pg_cron_required_before_0148';
  end if;

  for v_job in
    select jobid from cron.job where jobname = 'timer-command-retention'
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;

  perform cron.schedule(
    'timer-command-retention',
    '30 3 * * *',
    'select public.timer_command_retention_sweep()'
  );
end
$migration$;
