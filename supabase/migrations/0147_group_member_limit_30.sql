-- 0147_group_member_limit_30.sql
--
-- WP-946 — Sahip kararı (2026-12-02): okul sınıfları ~28 kişi; davetle girilen
-- (private) gruplar **30** kişiye kadar büyüyebilir. Açık (public) gruplar
-- yabancılara açık olduğu için **8**'de kalır (moderasyon riski).
--
-- 8'den kalabalık grupta kamp ateşi sahnesi birden fazla ateşe bölünür
-- (istemci, `campfire_split.dart`); sunucuda yapılacak tek iş sınırın kendisi.
--
-- Geri alma (yalnız tüm gruplar ≤ 8 aktif üyeliyse):
--   alter table public.groups drop constraint groups_public_member_limit_check;
--   update public.groups set member_limit = 8 where member_limit > 8;
--   ve 0071'deki `between 2 and 8` kısıtı ile RPC gövdeleri yeniden uygulanır.

begin;

-- 1) Tablo kısıtı: genel aralık 2–30.
alter table public.groups drop constraint if exists groups_member_limit_check;
alter table public.groups
  add constraint groups_member_limit_check
  check (member_limit between 2 and 30);

-- 2) Açık grup en fazla 8. Kısıt, RPC dışı her yolu da (eski `create_group`,
--    ileride yazılacak bir RPC) aynı kurala bağlar.
alter table public.groups drop constraint if exists groups_public_member_limit_check;
alter table public.groups
  add constraint groups_public_member_limit_check
  check (visibility = 'private' or member_limit <= 8);

-- 3) Mevcut özel gruplar 30'a açılır. Sınırı yükseltmek guard trigger'ına
--    takılmaz (yalnız aktif üye sayısının ALTINA inmek reddedilir).
update public.groups
set member_limit = 30
where visibility = 'private' and member_limit < 30;

-- Sütun varsayılanı 8 kalır: varsayılanı kullanan eski yol açık grup da
-- kurabilir; 30 orada kısıtı patlatırdı. Yeni RPC sınırı açıkça verir.

-- 4) Grup oluşturma. Gövde `0122_name_length_limits.sql` sürümüdür; TEK fark
--    üye sınırı doğrulamasıdır.
create or replace function public.create_group_with_access(
  p_name text,
  p_visibility text,
  p_member_limit integer,
  p_time_zone text
)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  g public.groups;
  uid uuid := auth.uid();
  normalized_name text := btrim(coalesce(p_name, ''));
  normalized_visibility text := lower(btrim(coalesce(p_visibility, 'private')));
  normalized_time_zone text := trim(coalesce(p_time_zone, ''));
  attempt integer;
begin
  if uid is null then
    raise exception 'Oturum bulunamadı';
  end if;
  if normalized_name = '' or char_length(normalized_name) > 30 then
    raise exception 'Grup adı 1 ile 30 karakter arasında olmalı.';
  end if;
  if normalized_visibility not in ('private', 'public') then
    raise exception 'Geçersiz grup görünürlüğü.';
  end if;
  -- WP-946: 2–30; açık grup en fazla 8.
  if p_member_limit not between 2 and 30 then
    raise exception 'Üye sınırı 2 ile 30 arasında olmalı.';
  end if;
  if normalized_visibility = 'public' and p_member_limit > 8 then
    raise exception 'public_group_member_limit';
  end if;
  if not public.is_valid_group_time_zone(normalized_time_zone) then
    raise exception 'invalid_group_time_zone';
  end if;

  for attempt in 1..8 loop
    begin
      insert into public.groups (
        name, invite_code, created_by, visibility, member_limit, time_zone
      ) values (
        normalized_name,
        public.gen_invite_code(),
        uid,
        normalized_visibility,
        p_member_limit,
        normalized_time_zone
      ) returning * into g;

      insert into public.group_members (group_id, user_id, role)
        values (g.id, uid, 'admin');
      return g;
    exception when unique_violation then
      continue;
    end;
  end loop;

  raise exception 'Grup oluşturulamadı, tekrar deneyin.';
end;
$$;

grant execute on function public.create_group_with_access(text, text, integer, text)
  to authenticated;

-- 5) Erişim değişikliği. Gövde `0032_public_group_discovery.sql` sürümüdür;
--    aralık 2–30 olur ve açık gruba geçiş 8 kişiyle sınırlanır. 8'den fazla
--    aktif üyesi olan özel grup açığa geçemez (sınır üye sayısının altına
--    inemeyeceği için) — hata adıyla döner.
create or replace function public.update_group_access(
  p_group_id uuid,
  p_visibility text,
  p_member_limit integer
)
returns public.groups
language plpgsql
security definer
set search_path = public
as $$
declare
  g public.groups;
  normalized_visibility text := lower(btrim(coalesce(p_visibility, '')));
  active_count integer;
begin
  if auth.uid() is null or not public.is_group_admin(p_group_id) then
    raise exception 'Bu işlem için grup yöneticisi olmalısınız.';
  end if;
  if normalized_visibility not in ('private', 'public') then
    raise exception 'Geçersiz grup görünürlüğü.';
  end if;
  if p_member_limit not between 2 and 30 then
    raise exception 'Üye sınırı 2 ile 30 arasında olmalı.';
  end if;

  select * into g from public.groups where id = p_group_id for update;
  if g.id is null then
    raise exception 'Grup bulunamadı.';
  end if;

  select count(*)::integer into active_count
  from public.group_members
  where group_id = g.id and left_at is null;

  if normalized_visibility = 'public' and (p_member_limit > 8 or active_count > 8) then
    raise exception 'public_group_member_limit';
  end if;
  if p_member_limit < active_count then
    raise exception 'Üye sınırı mevcut aktif üye sayısından düşük olamaz.';
  end if;

  update public.groups
  set visibility = normalized_visibility,
      member_limit = p_member_limit
  where id = g.id
  returning * into g;
  return g;
end;
$$;

grant execute on function public.update_group_access(uuid, text, integer)
  to authenticated;

comment on constraint groups_member_limit_check on public.groups is
  'WP-946 (2026-12-02): özel grup 2–30. Açık grup ayrıca ≤ 8 (groups_public_member_limit_check).';

commit;
