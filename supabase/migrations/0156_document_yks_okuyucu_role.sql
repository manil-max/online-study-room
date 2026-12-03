-- 0156_document_yks_okuyucu_role.sql
-- Bir Kuşun Rotası odak_sync tarafından kullanılıyor, silme.
--
-- yks_okuyucu rolü production'da (jiphfrpzvkpzubbkhrwb) elle, SQL ile
-- oluşturuldu. Bir Kuşun Rotası projesinin Pi'deki odak_sync.py betiği her
-- saat bu rolle bağlanıp sahibin çalışma sürelerini (study_sessions) ve ders
-- adlarını (subjects) salt okur. Sahip rolün korunmasını onayladı.
--
-- Bu dosya BELGE amaçlıdır ve production'a uygulanmaz (orada zaten var).
-- Tanım 2026-12-03'te production'dan salt SELECT ile okundu ve birebir
-- yazıldı. Tamamen idempotent: rol/politika varsa atlanır, GRANT ve
-- ALTER ROLE ... SET tekrar çalıştırılabilir. DROP/REVOKE/veri değişikliği yok.
--
-- Rol LOGIN'dir; parola bu dosyada YOKTUR. Parola elle, Dashboard/SQL ile
-- verilir (alter role yks_okuyucu with password '...'), repoya yazılmaz.
--
-- Production'da okunan tanım:
--   NOSUPERUSER INHERIT NOCREATEROLE NOCREATEDB LOGIN NOREPLICATION
--   NOBYPASSRLS CONNECTION LIMIT -1, VALID UNTIL yok; hiçbir role üye değil
--   (postgres, oluşturan olarak bu rolün üyesi — CREATE ROLE ile kendiliğinden).
--   Rol ayarı (tüm veritabanları): default_transaction_read_only = on.
--   USAGE: schema public (açık grant). SELECT: public.study_sessions,
--   public.subjects (tablo düzeyi, grant option yok). Fonksiyon yetkisi yok.
--   RLS: iki PERMISSIVE SELECT politikası, yalnız sahibin user_id'si.
--
-- Geri alma (Rollback): Uygulanmaz/geri alınmaz — rol canlı bir entegrasyon
-- tarafından kullanılıyor. Sahip açıkça isterse: drop policy yks_okuyucu_odak
-- on public.study_sessions; drop policy yks_okuyucu_ders on public.subjects;
-- revoke all on public.study_sessions, public.subjects from yks_okuyucu;
-- revoke usage on schema public from yks_okuyucu; drop role yks_okuyucu;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'yks_okuyucu') then
    create role yks_okuyucu
      with nosuperuser inherit nocreaterole nocreatedb login
           noreplication nobypassrls connection limit -1;
  end if;
end
$$;

alter role yks_okuyucu set default_transaction_read_only = on;

grant usage on schema public to yks_okuyucu;
grant select on table public.study_sessions to yks_okuyucu;
grant select on table public.subjects to yks_okuyucu;

do $$
begin
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'study_sessions'
      and policyname = 'yks_okuyucu_odak'
  ) then
    create policy yks_okuyucu_odak
      on public.study_sessions
      as permissive
      for select
      to yks_okuyucu
      using (user_id = '4b1784c5-45ea-40be-b5dd-166b2bd6b2f5'::uuid);
  end if;

  if not exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename = 'subjects'
      and policyname = 'yks_okuyucu_ders'
  ) then
    create policy yks_okuyucu_ders
      on public.subjects
      as permissive
      for select
      to yks_okuyucu
      using (user_id = '4b1784c5-45ea-40be-b5dd-166b2bd6b2f5'::uuid);
  end if;
end
$$;
