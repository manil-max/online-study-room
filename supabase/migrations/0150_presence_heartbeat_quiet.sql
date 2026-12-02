-- 0150_presence_heartbeat_quiet.sql
-- WP-953: presence heartbeat'i realtime'a yayınlanmaz; yalnız durum değişimi yayınlanır.
--
-- Sorun (ölçüm 2026-12-02): varsayılan `shadow` modunda istemci her 20 sn'de
--   (1) `presence` satırını upsert ediyor ve
--   (2) `heartbeat_multi_group_presence()` ile kullanıcının BÜTÜN
--       `group_live_presence` fan-out satırlarının lease'ini yeniliyordu.
-- İki tablo da `supabase_realtime` yayınında ve okuyucu ikisini birden
-- dinliyor (`_watchDualGroupPresence`). Yani çalışan her kişi, grubundaki
-- her izleyiciye dakikada ~6 mesaj gönderiyordu; 150 öğrencide ~225 mesaj/sn
-- (ücretsiz plan sınırı 100/sn, aylık 2M kota ~2,5 saatte biter).
--
-- Düzeltme (yalnız sunucu; eski v88 istemcileri de değişmeden kazanır):
--   A) Kanonik lease (`user_live_presence_state`, yayınlanmaz) her heartbeat'te
--      `now + 100 sn` olur (yeni istemci 45 sn'de bir atar: 2 kaçırma + pay).
--   B) Fan-out satırları (yayınlanır) yalnız lease'lerine 100 sn'den az
--      kaldığında, `now + 200 sn` ile yenilenir. 45 sn'lik heartbeat'te ~3
--      atışta bir, v88'in 20 sn'lik heartbeat'inde ~5 atışta bir yazım olur.
--      Okuyucu (eski ve yeni) canlılığı fan-out `lease_expires_at`'inden
--      okur; ufuk hep gelecekte kaldığı için çalışan kişi "çevrimdışı"ya düşmez.
--   C) `presence` (legacy) satırında yalnız heartbeat olan güncelleme
--      (durum/başlangıç/konu/grup/bugün-süresi aynı) kullanıcının aktif
--      kanonik durumu varken BEFORE trigger ile atlanır: satır yazılmaz, WAL
--      ve realtime mesajı oluşmaz. Shadow okuyucuda projeksiyon satırı legacy
--      satırı ezdiği için canlılık projeksiyondan gelir. Kanonik durum yoksa
--      (projeksiyonsuz eski akış) güncelleme eskisi gibi yazılır.
--
-- Bedel: çöken/öldürülen uygulamanın "çevrimdışı"ya düşmesi ~70-90 sn yerine
-- en geç ~160 sn sürer (kanonik lease 100 sn + lease süpürücü cron'u 1 dk;
-- süpürücü fan-out satırlarını siler ve bu silme anında yayınlanır).
-- Normal "durdur" anında yayınlanır, gecikme yoktur.
--
-- Beklenen etki: çalışan kişi başına presence mesajı dakikada ~6'dan
-- ~0,45'e (yeni istemci) / ~0,6'ya (v88) iner — yaklaşık 10-13 kat azalma.
--
-- Geri alma (Rollback):
--   drop trigger if exists presence_skip_heartbeat_only_update on public.presence;
--   drop function if exists public.presence_skip_heartbeat_only_update();
--   ve heartbeat_multi_group_presence() gövdesini 0086'daki hâline döndüren
--   ileri migration. Veri etkisi yoktur; lease'ler kendiliğinden bayatlar.

create or replace function public.heartbeat_multi_group_presence()
returns jsonb
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
declare
  v_uid uuid := auth.uid();
  v_state public.user_live_presence_state%rowtype;
  -- Tek damga: `clock_timestamp()` satır başına yeniden hesaplanır; fan-out
  -- satırları aynı lease'i taşımalı (015/5).
  v_now timestamptz := clock_timestamp();
begin
  if v_uid is null then
    raise exception 'authentication_required';
  end if;

  perform pg_advisory_xact_lock(hashtextextended(v_uid::text, 338));
  v_now := clock_timestamp();
  update public.user_live_presence_state
  set lease_expires_at = v_now + interval '100 seconds',
      updated_at = v_now
  where user_id = v_uid and status <> 'offline'
  returning * into v_state;

  if not found then
    raise exception 'presence_state_not_active';
  end if;

  -- WP-953: fan-out yalnız ufku daralınca yazılır. Her yazım bir realtime
  -- mesajıdır; burada atlanan her heartbeat, grubun her izleyicisi için bir
  -- mesaj eksik demektir. Üyelik semantiği değişmez (yalnız UPDATE).
  update public.group_live_presence
  set lease_expires_at = v_now + interval '200 seconds',
      state_version = v_state.state_version,
      projected_at = v_now
  where user_id = v_uid
    and (lease_expires_at is null
         or lease_expires_at < v_now + interval '100 seconds');

  return jsonb_build_object(
    'user_id', v_state.user_id,
    'status', v_state.status,
    'state_version', v_state.state_version,
    'lease_expires_at', v_state.lease_expires_at
  );
end;
$$;

revoke all on function public.heartbeat_multi_group_presence()
  from public, anon, authenticated;
grant execute on function public.heartbeat_multi_group_presence()
  to authenticated;

create or replace function public.presence_skip_heartbeat_only_update()
returns trigger
language plpgsql
security definer
set search_path = public, pg_catalog
as $$
begin
  if new.status is not distinct from old.status
     and new.started_at is not distinct from old.started_at
     and new.subject_id is not distinct from old.subject_id
     and new.group_id is not distinct from old.group_id
     and new.today_seconds is not distinct from old.today_seconds
     and exists (
       select 1 from public.user_live_presence_state s
       where s.user_id = old.user_id
         and s.status <> 'offline'
         and s.lease_expires_at > clock_timestamp()
     ) then
    return null;
  end if;
  return new;
end;
$$;

revoke all on function public.presence_skip_heartbeat_only_update()
  from public, anon, authenticated;

drop trigger if exists presence_skip_heartbeat_only_update on public.presence;
create trigger presence_skip_heartbeat_only_update
  before update on public.presence
  for each row
  execute function public.presence_skip_heartbeat_only_update();

comment on function public.presence_skip_heartbeat_only_update() is
  'WP-953: aktif kanonik durum varken yalnız-heartbeat legacy presence güncellemesini atlar (realtime mesajı oluşmaz).';
