-- 0146_kvkk_retention_sweep.sql
-- WP-942: Yazili saklama surelerini gercekten uygulayan gunluk temizlik.
--
-- `docs/legal/DATA-RETENTION-SCHEDULE.md` sureleri yaziyordu ama kapanmis destek
-- kayitlari, e-posta kuyrugu ve bildirim kayitlari icin calisan bir is yoktu.
-- KVKK m.7 uyarinca isleme amaci bitince veri silinmeli, beyan edilen sure de
-- tutulmalidir.
--
-- Temizlenenler:
--   * kapanali 90 gun gecmis destek kayitlari (sikayete bagli olanlar haric)
--     ve ek dosyalari (dosyalar kuyruga yazilir, purge-accounts siler)
--   * 90 gunden eski, islemi bitmis e-posta isleri ve bildirim kayitlari
--   * 90 gundur devre disi cihaz jetonlari
--   * 2 yildan eski yonetim denetim kayitlari
--   * silinmis hesaba ait yonetim denetim kaydindaki e-posta ve ham kimlik
--
-- Geri alma (Rollback):
--   select cron.unschedule(jobid) from cron.job where jobname = 'retention-sweep';
--   drop function if exists public.retention_sweep();
--   drop table if exists public.storage_deletion_queue;
-- Silinmis satirlar geri GELMEZ; beyan edilen saklama davranisi budur.

create table if not exists public.storage_deletion_queue (
  id uuid primary key default gen_random_uuid(),
  bucket text not null,
  object_path text not null,
  queued_at timestamptz not null default now(),
  unique (bucket, object_path)
);

alter table public.storage_deletion_queue enable row level security;
revoke all on table public.storage_deletion_queue from public, anon, authenticated;
grant all on table public.storage_deletion_queue to service_role;

create or replace function public.retention_sweep()
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_tickets integer;
  v_email_jobs integer;
  v_notifications integer;
  v_devices integer;
  v_audit_deleted integer;
  v_audit_scrubbed integer;
begin
  if auth.role() is distinct from 'service_role'
     and current_user not in ('postgres', 'service_role') then
    raise exception 'service_role_required' using errcode = '42501';
  end if;

  create temporary table _expired_tickets on commit drop as
  select t.id, t.attachment_path
  from public.feedback_tickets t
  where t.status = 'closed'
    and t.ticket_type <> 'report'
    and t.ugc_report_id is null
    and t.updated_at < now() - interval '90 days'
    and not exists (
      select 1
      from public.feedback_ticket_messages m
      where m.ticket_id = t.id
        and m.created_at >= now() - interval '90 days'
    );

  insert into public.storage_deletion_queue (bucket, object_path)
  select 'feedback_attachments', e.attachment_path
  from _expired_tickets e
  where e.attachment_path is not null
  on conflict (bucket, object_path) do nothing;

  insert into public.storage_deletion_queue (bucket, object_path)
  select 'ticket_message_attachments', m.attachment_path
  from public.feedback_ticket_messages m
  join _expired_tickets e on e.id = m.ticket_id
  where m.attachment_path is not null
  on conflict (bucket, object_path) do nothing;

  delete from public.feedback_tickets t
  using _expired_tickets e
  where t.id = e.id;
  get diagnostics v_tickets = row_count;

  drop table _expired_tickets;

  delete from public.email_job_queue
  where status in ('sent', 'failed', 'abandoned')
    and coalesce(processed_at, created_at) < now() - interval '90 days';
  get diagnostics v_email_jobs = row_count;

  delete from public.notification_outbox
  where status in ('sent', 'failed', 'no_devices')
    and created_at < now() - interval '90 days';
  get diagnostics v_notifications = row_count;

  delete from public.push_devices
  where disabled_at is not null
    and disabled_at < now() - interval '90 days';
  get diagnostics v_devices = row_count;

  delete from public.admin_audit_logs
  where created_at < now() - interval '2 years';
  get diagnostics v_audit_deleted = row_count;

  update public.admin_audit_logs a
  set target_user_email = null,
      target_user_id = null
  where a.target_user_id is not null
    and not exists (select 1 from auth.users u where u.id = a.target_user_id);
  get diagnostics v_audit_scrubbed = row_count;

  return jsonb_build_object(
    'tickets', v_tickets,
    'email_jobs', v_email_jobs,
    'notifications', v_notifications,
    'devices', v_devices,
    'audit_deleted', v_audit_deleted,
    'audit_scrubbed', v_audit_scrubbed
  );
end;
$$;

revoke all on function public.retention_sweep() from public, anon, authenticated;
grant execute on function public.retention_sweep() to service_role;

comment on function public.retention_sweep() is
  'WP-942: docs/legal/DATA-RETENTION-SCHEDULE.md surelerini uygular. Gunluk cron.';

do $migration$
declare
  v_job record;
begin
  if not exists (select 1 from pg_extension where extname = 'pg_cron')
     or to_regclass('cron.job') is null then
    raise exception 'pg_cron_required_before_0146';
  end if;

  for v_job in
    select jobid from cron.job where jobname = 'retention-sweep'
  loop
    perform cron.unschedule(v_job.jobid);
  end loop;

  perform cron.schedule(
    'retention-sweep',
    '50 3 * * *',
    'select public.retention_sweep()'
  );
end
$migration$;

notify pgrst, 'reload schema';
