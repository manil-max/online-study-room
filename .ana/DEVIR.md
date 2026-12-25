# DEVİR: Odak Kampı / online-study-room (25.12.2026 13:15)

## Ne
Küçük grupların birlikte çalıştığı, süre ve istatistik tutan uygulama (Focus Camp). Flutter (Android, Windows, web) ve Supabase. **Proje ertelendi:** kullanıcı ya da Baş "devam" demeden hiçbir iş başlamaz (21.12). Geçişten sonra Baş-Claude'da.

## Nerede
- Pi `~/projeler/online-study-room`, depo `manil-max/online-study-room`, dal `main`.
- Öteki dallar: `release/v92`, `wp-971-remote-config-prod`, `wp-975-admin-web`.
- Uygulama `app/`, veritabanı `supabase/`, yönetim sayfası `admin-web/`, öğretmen sayfası `ogretmen-web/`.
- Pi'de Flutter yok; derleme ve testler GitHub Actions'ta ya da PC'de.

## Canlı parçalar
- Android: Google Play (v92, 1.0.92+92). Onay 20.12'de mağaza sayfasında görülmüş.
- Supabase canlı ve deneme ortamı (proje `jiphfrpzvkpzubbkhrwb`).
- Yönetim: https://manil-max.github.io/online-study-room/admin/
- Yasal sayfalar GitHub Pages'te (`legal-site.yml`); gizlilik metni 21.12.2026.
- Pi'de bu projenin servisi ya da zamanlayıcısı yok.

## Açık işler ve son saatleri
Son saat yok, hepsi beklemede (`.ana/DURUM.md`).
- Microsoft Store: ekran görüntüleri eksik; v92'yi kullanıcı Partner Center'dan gönderecek. Gönderilmedi.
- Kullanıcıda: yönetim panelini gezmek, deneme APK'sıyla telefon testi, Apple hesabı, okul onayı.
- Windows bildirimleri (WNS) sonraki sürüme.
- Yedek tablo `schema_migrations_backup_20261213`: silme kararı kullanıcıda.

## Kullanıcının kuralları (`.ana/KARARLAR.md`)
- İkon kalır, v93 yok; gizlilik metni kullanıcı tek tek seçmeden değişmez (21.12).
- Yasal risk belirsizse mağazaya gönderilmez, Baş'a yazılır; robot engeli dolanılmaz (21.12).
- Öğretmene özel özellik yok, yalnız salt okunur izleme sayfası (02.12).
- Parola ve anahtarı ajan hiçbir alana girmez; "Gmail/SMTP şifresi" ve "yazılı onay" konuları açılmaz (02.12).
- Sorular Baş'ta toplanır (20.12); sohbette soru cümlesi olmaz (21.12).
- Arayüzde tarih ay adıyla yazılır (KARARLAR).

## Nasıl denenir ve yayınlanır
- Önce `CLAUDE.md` → `.agents/AGENTS.md` okunur; iş, iş paketi (WP) kartıyla yürür. Güncel durum `progress.md`.
- Bütün kapılar: `python scripts/test_all.py` (Flutter ister). GitHub'da `ci.yml`.
- Yayın akışları `.github/workflows/`: `release.yml`, `play-upload.yml`, `windows-release.yml`, `msstore-upload.yml`. Ortam ve sürüm sözleşmesi: `tooling/release/deploy-contract.json`.
- Canlı veritabanı değişikliği Baş onayı ister (KARARLAR 03.12).

## Dokunulmayacaklar
- `yks_okuyucu` rolü ve iki okuma kuralı: Bir Kuşun Rotası her saat bununla okuyor. Belge olan 0156 hiçbir ortama uygulanmaz.
- Paylaşılan klasörde `git add -A` ve `git checkout --` yasak (`CLAUDE.md`).
- Canlı ortamda durdurma/geri yükleme gibi veri riski olan yollar.

## Emin olunmayan
- Play'deki sürüm ve yönetim sayfası bu not için açılmadı; kayıtlardan yazıldı.
- `README.md` Play'i "hazırlık" diye anlatıyor, kayıtlar yayında diyor: README eski.
- Yönetim panelinin girişli hâli ve web bildirimleri gerçek cihazda hiç denenmedi.
