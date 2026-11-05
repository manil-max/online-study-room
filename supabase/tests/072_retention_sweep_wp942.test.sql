-- 072_retention_sweep_wp942.test.sql
-- WP-942 (migration `0146`): yazili saklama sureleri gercekten uygulanir,
-- suresi dolmayan kayitlara dokunulmaz.
begin;
create extension if not exists pgtap with schema extensions;
set local search_path = public, extensions;
\ir _fixtures/base_seed.psql

\set owner '10000000-0000-0000-0000-000000000942'
\set gone '10000000-0000-0000-0000-000000000943'
\set old_ticket '20000000-0000-0000-0000-000000000942'
\set new_ticket '20000000-0000-0000-0000-000000000943'

select plan(10);

insert into auth.users (id, email, raw_user_meta_data)
values (:'owner', 'fixture-retention-wp942@example.invalid', '{"display_name":"Fixture"}'::jsonb);

select ok(
  exists (select 1 from cron.job where jobname = 'retention-sweep'),
  '00 gunluk is zamanlanmis'
);

select ok(
  not has_function_privilege('authenticated', 'public.retention_sweep()', 'execute'),
  '01 son kullanici temizligi tetikleyemez'
);

alter table public.feedback_tickets disable trigger user;
insert into public.feedback_tickets
  (id, user_id, kind, subject, message, status, attachment_path, created_at, updated_at)
values
  (:'old_ticket', :'owner', 'bug', 'eski', 'eski mesaj', 'closed',
   '10000000-0000-0000-0000-000000000942/eski.png',
   now() - interval '200 days', now() - interval '100 days'),
  (:'new_ticket', :'owner', 'bug', 'yeni', 'yeni mesaj', 'closed',
   null, now() - interval '20 days', now() - interval '10 days');
alter table public.feedback_tickets enable trigger user;

insert into public.email_job_queue (user_id, report_month, status, created_at, processed_at)
values
  (:'owner', '2020-01', 'sent', now() - interval '200 days', now() - interval '200 days'),
  (:'owner', '2020-02', 'pending', now() - interval '200 days', null);

insert into public.admin_audit_logs (admin_id, target_user_id, target_user_email, action, reason)
values (:'owner', :'gone', 'silinmis@example.invalid', 'test', 'test');
insert into public.admin_audit_logs (admin_id, action, reason, created_at)
values (:'owner', 'eski', 'test', now() - interval '3 years');

select lives_ok('select public.retention_sweep()', '02 temizlik hatasiz calisir');

select ok(
  not exists (select 1 from public.feedback_tickets where id = :'old_ticket'),
  '03 kapanali 90 gun gecen destek kaydi silinir'
);
select ok(
  exists (select 1 from public.feedback_tickets where id = :'new_ticket'),
  '04 suresi dolmayan destek kaydi kalir'
);
select is(
  (select count(*)::int from public.storage_deletion_queue
    where bucket = 'feedback_attachments'
      and object_path = '10000000-0000-0000-0000-000000000942/eski.png'),
  1,
  '05 ek dosya silinmek uzere kuyruga yazilir'
);
select is(
  (select count(*)::int from public.email_job_queue
    where user_id = :'owner' and report_month = '2020-01'),
  0,
  '06 eski tamamlanmis e-posta isi silinir'
);
select is(
  (select count(*)::int from public.email_job_queue
    where user_id = :'owner' and report_month = '2020-02'),
  1,
  '07 bekleyen e-posta isine dokunulmaz'
);
select is(
  (select count(*)::int from public.admin_audit_logs
    where action = 'test' and target_user_email is not null),
  0,
  '08 silinmis hesabin e-postasi denetim kaydindan temizlenir'
);
select is(
  (select count(*)::int from public.admin_audit_logs where action = 'eski'),
  0,
  '09 iki yildan eski denetim kaydi silinir'
);

select * from finish();
rollback;
