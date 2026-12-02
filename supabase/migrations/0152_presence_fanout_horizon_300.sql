-- 0152_presence_fanout_horizon_300.sql
-- WP-962: presence fan-out ufku 200/100 sn -> 300/150 sn.
--
-- 0150 (WP-953) heartbeat'i realtime'dan büyük ölçüde çekti: fan-out satırı
-- (`group_live_presence`, yayınlanır) yalnız lease'ine 100 sn'den az kalınca
-- `now + 200 sn` ile yazılıyordu. Okul senaryosu tahmini (150 öğrenci, 30'luk
-- gruplar) bununla ~33-41 mesaj/sn; aylık 2M kota ~13-15 saatlik toplu
-- çalışmaya yetiyordu.
--
-- Değişiklik YALNIZ fan-out ufkudur: eşik 150 sn, yeni lease `now + 300 sn`.
-- 45 sn'lik istemcide fan-out ~4 atışta bir (~180 sn), v88'in 20 sn'lik
-- atışında ~8 atışta bir (~160 sn) yazılır; kalıcı yük ~20-25 mesaj/sn'ye iner.
--
-- Kanonik lease (`user_live_presence_state`, yayınlanmaz) 100 sn KALIR. Lease
-- süpürücüsü (`expire_multi_group_presence_leases`) kanonik lease'e bakar ve
-- süresi dolunca fan-out satırlarını siler; yani çöken uygulamanın
-- "çevrimdışı"ya düşmesi 0150'deki gibi en geç ~160 sn sürer. Uzun fan-out
-- ufku tek başına bu gecikmeyi büyütmez.
--
-- Geri alma (Rollback): 0150'deki `heartbeat_multi_group_presence()` gövdesini
-- (200/100) `create or replace` ile geri koyan ileri migration. Veri etkisi yok.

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

  -- WP-962: fan-out yalnız ufku 150 sn altına inince, 300 sn ile yazılır.
  -- Her yazım grubun her izleyicisine bir realtime mesajıdır.
  update public.group_live_presence
  set lease_expires_at = v_now + interval '300 seconds',
      state_version = v_state.state_version,
      projected_at = v_now
  where user_id = v_uid
    and (lease_expires_at is null
         or lease_expires_at < v_now + interval '150 seconds');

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
