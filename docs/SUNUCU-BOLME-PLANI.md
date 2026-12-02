# Sunucu Bölme Planı (yedek sunucu B)

> WP-948 · 2026-12-02 · Sahip kararı: şimdilik tek veritabanı (production). Ücretsiz
> planın sınırı dolarsa kullanıcılar **dönemlere göre** ikinci Supabase projesine
> bölünür, Pro plana geçilmez. Bu belge o günün reçetesidir.

## 1. Neden ve ne zaman

| Sınır (ücretsiz plan) | Değer | Ne olur |
|---|---|---|
| Aynı anda canlı bağlantı | 200 / proje | Fazlası canlı durumu göremez; uygulama açılır, süre kaydedilir |
| Veritabanı | 500 MB / proje | Dolarsa yazma durur |
| Aylık aktif kullanıcı | 50.000 / proje | Uzak |

**Tetik:** Supabase panelinde *Reports → Realtime* tepe eşzamanlı bağlantı
**120**'yi geçerse ya da veritabanı **350 MB**'ı geçerse bölme başlar (aşağıdaki
iş ~1–2 hafta, 120'den 200'e çıkmadan yetişir).

2026-12-02 ölçümü: 14 kullanıcı, 144 MB (Postgres taban yükü ~105 MB dahil).
`global_timer_commands` 30 günde bir temizleniyor (WP-944, `0148`).

## 2. Bölme modeli

- **A = mevcut production** (`online-study-room`), **B = eski staging**
  (`online-study-room-staging`). İkisi de `ap-northeast-1`.
- Her kullanıcı ve her kamp **yalnız bir** sunucuda yaşar. Sunucular arası köprü
  **yok** (köprü kişi başı iki bağlantı harcar, kazancı siler).
- Gruplama ölçütü: okul dönemi (ör. 9. sınıflar A, 10. sınıflar B). Aynı dönem
  aynı sunucuda olduğu için birbirini görür.
- Kayıp: farklı sunucudaki iki kişi aynı kampa giremez; genel sıralama sunucu
  başınadır. Taşıma tek seferlik betikle yapılır (bkz. §5).

## 3. Bugün hazır olanlar (WP-948 ile doğrulandı)

- [x] B silinmedi; beta kanalı kapatıldı, B'ye artık beta derlemesi bağlanmıyor
      (`release.yml` `beta-v*` reddeder).
- [x] B, A ile aynı migration zincirinde: ikisi de `0145`'te; `0148` ikisine de
      uygulandı. `database-gates.yml` B'ye (staging hedefi) uygulamaya devam eder —
      **bu akış kapatılmamalı**, yedeğin güncel kalmasının tek yolu bu.
- [x] B'de A'daki bütün gece işleri (cron) kurulu.
- [x] B'de A'daki 4 Edge Function'ın aynısı var (`dispatch-push`, `purge-accounts`,
      `admin-user-actions`, `admin-operations`; kod özetleri eşit). Tek fark:
      `admin-user-actions` A'da `verify_jwt=false`, B'de `true` — bölme günü A'ya eşitlenir.
- [x] B için push etkinleştirme akışları var
      (`staging-push-activation.yml`, `staging-purge-activation.yml`,
      `admin-functions-deploy.yml` hedef `staging`).

## 4. Bölme günü yapılacaklar (sırayla)

1. **B'yi temizle:** test kullanıcılarını ve test verisini sil (2026-12-02: 1 kullanıcı).
2. **B'de Google girişini aç** (WP-844'te beta için kapalıydı):
   `supabase-auth-config.yml` ile B'ye Google sağlayıcı + yönlendirme adresleri.
3. **Push:** B'nin `send-push` sırlarını production Firebase projesine çevir
   (şu an staging Firebase'e bakıyor olabilir; `staging-push-activation.yml`).
4. **Uygulama — sunucu seçimi** (asıl kod işi):
   - `AppBuildManifest` stable derlemede iki hosted ref kabul edecek:
     `PRODUCTION_SUPABASE_*` (A) ve `PRODUCTION_B_SUPABASE_*` (B). Bugünkü
     "stable yalnız production'a" fail-closed kuralı "stable yalnız A veya B'ye"
     olur; staging adı B'nin eski adıdır.
   - Seçilen sunucu cihazda saklanır (`shared_preferences`), Supabase istemcisi
     açılışta ona göre başlatılır. Değişince uygulama yeniden başlar (istemci tekil).
   - **Kayıt:** kayıt ekranında okul/dönem kodu → sunucu. Kod yoksa A.
   - **Giriş:** e-posta önce A'da, bulunamazsa B'de denenir. Bunun için iki
     sunucuda da `auth_server_lookup(email_hash)` benzeri, yalnız var/yok dönen,
     hız sınırlı bir Edge Function (e-posta düz metin taşınmaz).
   - **Davet kodu:** kod tek harf sunucu öneki taşır (`A-…`, `B-…`); yanlış
     sunucudaki kod "bu kamp başka dönemde" hatası verir.
5. **Yönetim paneli** iki sunucuyu da listeler (sunucu seçici).
6. **CI:** `database-gates`, Edge deploy ve push etkinleştirme her yayında A ve B'ye
   aynı sırayla uygulanır; biri düşerse yayın durur (iki sunucu asla farklı
   şemada kalmaz).
7. Yeni dönem kodlarını B'ye yönlendir; mevcut kullanıcılar A'da kalır.

## 5. Kullanıcı taşıma (gerekirse)

Tek kullanıcı/kamp A→B: `auth.users` + profil + üyelik + oturumlar + XP satırları
aynı UUID'lerle kopyalanır, A'daki kayıt silinir, cihaz bir sonraki açılışta
sunucu arama ile B'yi bulur. Betik bölme günü yazılır ve önce yerel iki
Supabase arasında denenir.

## 6. Geri dönüş

B'ye yönlendirme kapatılır (yeni kayıtlar A'ya), B'deki kullanıcılar §5 ile A'ya
taşınır. Ya da Pro plana geçilip (ayda 25 $, 500 bağlantı, 8 GB) tek sunucuya
dönülür.
