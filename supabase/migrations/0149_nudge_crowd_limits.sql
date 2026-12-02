-- 0149_nudge_crowd_limits.sql
--
-- WP-947 — Grup 30 kişiye çıktı (WP-946, `0147`). 8 kişide dayanılır olan
-- dürtme trafiği 30 kişide bildirim yağmuruna döner: 29 kişi seni 20 dakikada
-- bir dürtebilirdi. Sahip kararı (2026-12-02): bekleme uzasın ve toplu
-- bildirimler kısıtlansın.
--
--   1. Aynı kişiye bekleme 20 → 60 dakika.
--   2. Gönderen saatte en fazla 5 dürtme (`nudge_sender_limit`).
--   3. Alıcı saatte en fazla 3 dürtme alır; fazlası sessizce düşer (susturma
--      yolu, `nudge_suppressed_attempts`).
--
-- "İlham Kaynağı" dönüşüm penceresi (`_count_converted_nudges`, 20 dk) bilerek
-- değişmedi: başarım metni "20 dakika içinde" diyor.
--
-- Geri alma: `send_nudge`'ı `0116`daki hâline döndür.

create or replace function public.send_nudge(
  p_group_id uuid,
  p_recipient_id uuid,
  p_message text default null
)
returns public.nudges
language plpgsql
security definer
set search_path = public
as $$
declare
  v_sender uuid := auth.uid();
  v_message text := nullif(trim(coalesce(p_message, '')), '');
  v_row public.nudges;
  v_block_exempt boolean;
  v_muted boolean;
begin
  if v_sender is null then
    raise exception 'not_authenticated';
  end if;
  if v_sender = p_recipient_id then
    raise exception 'cannot_nudge_self';
  end if;
  if char_length(coalesce(v_message, '')) > 120 then
    raise exception 'message_too_long';
  end if;
  if not exists (
    select 1 from public.group_members
    where group_id = p_group_id and user_id = v_sender and left_at is null
  ) or not exists (
    select 1 from public.group_members
    where group_id = p_group_id and user_id = p_recipient_id and left_at is null
  ) then
    raise exception 'not_group_member';
  end if;

  -- F2: grup sahibi veya platform yöneticisi, yönetim yükümlülükleri için muaf.
  select public.is_group_admin(p_group_id)
    or public.is_super_admin()
    or exists (select 1 from public.groups where id = p_group_id and created_by = p_recipient_id)
    or exists (select 1 from public.app_admins where user_id = p_recipient_id)
  into v_block_exempt;

  if not v_block_exempt and exists (
    select 1 from public.user_blocks
    where (blocker_id = v_sender and blocked_id = p_recipient_id)
       or (blocker_id = p_recipient_id and blocked_id = v_sender)
  ) then
    raise exception 'nudge_blocked';
  end if;

  -- WP-476: çalışan kişi dürtülmez.
  --
  -- 🔴 Sıra bilinçli: engel kontrolünden SONRA. Aksi hâlde engellenmiş bir
  -- kullanıcı, dönen hatanın `nudge_blocked` mi `recipient_is_studying` mi
  -- olduğuna bakarak karşı tarafın o an çalışıp çalışmadığını okurdu.
  -- Bu noktadan sonra gönderen zaten aktif grup üyesidir ve alıcının
  -- durumunu `group_live_presence` üzerinden görebilir; yeni bilgi sızmaz.
  --
  -- Kaynak kanonik state'tir, projeksiyon değil: lease süresi dolmuş bir
  -- satır "çalışıyor" sayılmaz, yoksa uygulamayı çökerten kullanıcı
  -- süresiz dürtülemez olurdu.
  if exists (
    select 1 from public.user_live_presence_state
    where user_id = p_recipient_id
      and status = 'studying'
      and lease_expires_at > now()
  ) then
    raise exception 'recipient_is_studying';
  end if;

  -- WP-444: cooldown penceresi gerçek ve bastırılmış denemeleri birlikte sayar.
  -- Yalnız `nudges` sayılsaydı susturulmuş alıcıya art arda dürtme kabul edilir,
  -- gönderen tercihi bu farktan okurdu.
  -- WP-476: pencere 10 → 20 dakika (iki dal birlikte, parite şart).
  -- WP-947: 20 → 60 dakika (30 kişilik grup).
  if exists (
    select 1 from public.nudges
    where group_id = p_group_id and sender_id = v_sender and recipient_id = p_recipient_id
      and created_at > now() - interval '60 minutes'
  ) or exists (
    select 1 from public.nudge_suppressed_attempts
    where group_id = p_group_id and sender_id = v_sender and recipient_id = p_recipient_id
      and created_at > now() - interval '60 minutes'
  ) then
    raise exception 'nudge_cooldown';
  end if;

  -- WP-947: gönderen saatte en fazla 5 dürtme. 30 kişilik grupta tek kişi
  -- herkesi art arda dürtüp grubu bildirime boğamasın. Gönderen kendi
  -- sınırını öğrenir; alıcı hakkında bilgi sızmaz.
  if (
    select count(*) from public.nudges
    where sender_id = v_sender and created_at > now() - interval '60 minutes'
  ) + (
    select count(*) from public.nudge_suppressed_attempts
    where sender_id = v_sender and created_at > now() - interval '60 minutes'
  ) >= 5 then
    raise exception 'nudge_sender_limit';
  end if;

  select exists (
    select 1 from public.nudge_mutes
    where user_id = p_recipient_id and muted_sender_id = v_sender
  ) into v_muted;

  -- WP-947: alıcı saatte en fazla 3 dürtme ALIR (kim gönderirse göndersin).
  -- Fazlası susturulmuş gibi sessizce düşer: gönderen başarı görür, alıcıya
  -- bildirim gitmez. Hata döndürmek alıcının başkalarınca dürtüldüğünü
  -- gönderene sızdırırdı.
  if not v_muted and (
    select count(*) from public.nudges
    where recipient_id = p_recipient_id
      and created_at > now() - interval '60 minutes'
  ) >= 3 then
    v_muted := true;
  end if;

  if v_muted then
    -- Satır yok → realtime yok → `nudges_enqueue_push` tetiklenmez → outbox yok.
    insert into public.nudge_suppressed_attempts (group_id, sender_id, recipient_id)
    values (p_group_id, v_sender, p_recipient_id);

    v_row.id := gen_random_uuid();
    v_row.group_id := p_group_id;
    v_row.sender_id := v_sender;
    v_row.recipient_id := p_recipient_id;
    v_row.message := v_message;
    v_row.created_at := now();
    v_row.read_at := null;
    return v_row;
  end if;

  insert into public.nudges (group_id, sender_id, recipient_id, message)
  values (p_group_id, v_sender, p_recipient_id, v_message)
  returning * into v_row;
  return v_row;
end;
$$;

grant execute on function public.send_nudge(uuid, uuid, text) to authenticated;

notify pgrst, 'reload schema';
