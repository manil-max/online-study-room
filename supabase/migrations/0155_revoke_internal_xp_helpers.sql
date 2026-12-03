-- 0155_revoke_internal_xp_helpers.sql
-- İç XP/başarım yardımcıları istemciden çağrılamasın.
--
-- Sorun: Bu SECURITY DEFINER fonksiyonlar kimlik kontrolü yapmıyor ve
-- varsayılan PUBLIC yetkisiyle anon/authenticated tarafından
-- /rest/v1/rpc/... üzerinden çağrılabiliyordu. Örneğin
-- _award_achievement_tier ile herkes, anon anahtarıyla, herhangi bir
-- kullanıcıya istediği kadar XP yazabiliyordu.
--
-- Çağıranların hepsi SECURITY DEFINER (claim_achievement_reward,
-- claim_all_achievement_rewards, process_achievement_event, ...) ve sahip
-- yetkisiyle çalışır; hiçbir RLS politikası ve istemci kodu bunları
-- doğrudan çağırmaz (03.12.2026 kontrol). Bu yüzden yetkiyi kaldırmak
-- davranışı bozmaz.

revoke execute on function public._award_achievement_tier(uuid, text, integer, integer, text)
  from public, anon, authenticated;
revoke execute on function public._claim_achievement_reward(uuid, uuid)
  from public, anon, authenticated;
revoke execute on function public._create_pending_achievement_reward(uuid, text, integer, integer, text)
  from public, anon, authenticated;
revoke execute on function public.break_enemy_verified_metric(uuid)
  from public, anon, authenticated;

grant execute on function public._award_achievement_tier(uuid, text, integer, integer, text) to service_role;
grant execute on function public._claim_achievement_reward(uuid, uuid) to service_role;
grant execute on function public._create_pending_achievement_reward(uuid, text, integer, integer, text) to service_role;
grant execute on function public.break_enemy_verified_metric(uuid) to service_role;

notify pgrst, 'reload schema';
