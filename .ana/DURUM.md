# DURUM — online-study-room
Son güncelleme: 2026-12-03

## Açık işler
- AÇILIŞ İÇİN KALAN TEK MADDE: gerçek cihazda bildirim testi (sahip yapacak).
- 2026-12-06 — Play v91 (1.0.91+91) YAYINDA: Üretim, tam kullanıma sunum, 178 ülke, son güncelleme 2026-12-03 02:25 (sahip Play Console ekranıyla doğruladı).
- Şema (2026-12-03): staging=prod 0155'te birebir (sütun/index/cron/fonksiyon imza+grant; gövde farkları yalnız prod CRLF). Fark: prod'da repoda olmayan elle eklenmiş `yks_okuyucu` rolü (study_sessions+subjects SELECT, 2 RLS politikası) — kaynağı sorulacak.
- 2026-12-03 — Staging 0155'e getirildi (0146–0154 zaten uygulanmıştı, 0155 execute_sql ile uygulandı, doğrulandı). schema_migrations hem staging hem prod'da 0145'te kalmış (kayıt eksik, şema tamam).
- 0155 (iç XP yardımcılarının anon/authenticated erişimi kapatma): commit 857c825 push edildi; 2026-12-03 sahibin GO'suyla PRODUCTION'a uygulandı ve doğrulandı (anon/authenticated execute yok, service_role var). schema_migrations'a kaydı yok. Staging'e uygulanmadı (staging 0146-0155 geride). progress.md'de DB head hâlâ 0145 yazıyor (bayat); sohbetlerde 0154'e kadar uygulandı (production aktive, staging configure eksik).
- WP-951 web bildirimleri açıldı ama gerçek cihazda (iPhone/Chrome) bildirim gelişi hiç denenmedi.
- iOS/App Store bloğu (WP-900…919): hazırlık yapıldı, sahibin Apple hesabı adımları bekliyor; geçici çözüm olarak iPhone'lular web uygulamasını kullanıyor.
- Yarın sabah kontrol önerisi: cron.job_run_details jobid 13/14 (retention sweep ilk koşu) "succeeded" mı.
- Çalışma ağacında ilgisiz satır-sonu farkları var (.claude/launch.json, auth_gate.dart, password_reset_platform.dart, windows generated, deno.lock); dokunma.
## Çalışan alt ajanlar
- 2026-12-06 — v92 yayını (PR #1 merge → 1.0.92+92 stable → Play + Windows Store), WP-974 hariç tutulacak (WP-974 82a405e main'de; sürüm 9b8dca1 ya da öncesinden)
- 2026-12-06 — WP-973 resume'da realtime tazeleme (resilient_stream.dart), CI + staging APK
- 2026-12-06 — WP-972 sohbet mesaj tarihi (bugün saat / Dün / 3 Ara), CI + staging APK
## Bekleyen onaylar
- Admin paneli prod: 0157 prod + admin-operations prod deploy + PR #2 merge — izin sistemi engeli; sahibin doğrudan mesajı ya da SQL Editor'den 0157 gerekli.
- Bir sonraki sürüme girecekler: WP-969, WP-970 (+PR #1), WP-972, WP-973. Sürüm zamanı Baş Ana Denetçi sahibe soracak.
- Pi göçü: alan adı + UPS para kararı sahipte (Baş Ana Denetçi soruyor). Aşama 0 ölçümü Pi Ethernet'e takılınca yapılacak; bellek temizliği asistan denetçisinde.
- WP-969/970 prod: PR #1'de bekler (merge yok); v92 bir sonraki planlı sürümle, Baş Ana Denetçi sahibe soracak.
- Sahip staging cihaz testi: sahip APK'yı kurup A ile girip "hazır" diyecek → ajan device2.py start/stop + watch-sync (≤30 sn) + nudge ile bildirim teslimini doğrular. Uçak modu/yeniden kurulum: PC emülatöründe ajan (adb).
- Play'de v91 incelemesinin sonucu (Google; sahip izler).
- Okul/anne tarafı: öğrenci kullanımı için okul onayı süreci (sahip işi; kullanıcı yazılı onay konusunu kapattı, bkz. kararlar).
## Kararlar
Ayrı günlükte: `.ana/KARARLAR.md` (tarih + gerekçe; değişen karar silinmez). Soru sormadan önce oraya, bu dosyaya ve kasaya bak.

## Günlük (tarihli adımlar)
- 2026-12-09 — Pi yeniden açıldı (sistem denetçisi "devam" dedi; kapanış temiz, yarım iş yoktu). v92 sonrası toparlama ajanı açıldı: pubspec 1.0.92 + notlar + progress satırı main'e, web /app/ v92 (legal-site web_tag=v92) ve canlı kanıt, Play durumu, kontrat raporu (değişiklik yok), eski worktree temizliği.
- 2026-12-06 — Kalıcı sahip emri işlendi: canlıda kanıtla doğrulanmadan "tamam" raporu yok (KARARLAR).
- 2026-12-06 — Staging geçici test admin kaydı silindi (workflow 0efc88f, run 47680594752, 1 satır; önce/sonra SELECT ile doğrulandı; staging'de artık admin yok, prod app_admins 1 satır dokunulmadı). Admin paneli canlıda: https://manil-max.github.io/online-study-room/admin/ — dosyalar main ile aynı, giriş ekranı hatasız, anon'a tüm admin RPC'leri ve admin-operations 401. Girişli akış (gruplar → üyeler → detay → mesajlar) doğrulanamadı: hazır prod admin girişi yok, sahibin kendi girişi gerekiyor. Açık: `admin_feedback_tickets` parametresiz çağrıda PGRST203 (panelin adlandırılmış parametreli yolu denenmedi); tek seferlik staging-remove-test-admin.yml main'de duruyor.
- 2026-12-06 — PR #2 merge edildi (2f8b54d, 17:27Z), Pages yayını 47679215020 yeşil; admin paneli dosyaları canlıda. Üçüncü ajan yine MCP onay penceresinde takıldı ve durduruldu. Yeni ajan: geçici staging admin kaydını GitHub workflow'u (Management API, sabit staging ref'i, test e-postası koruması) ile silecek; canlıda girişli akışı doğrulayacak (hazır prod admin girişi varsa).
- 2026-12-06 — Baş denetçi bildirdi: önceki ajan Supabase MCP'nin yıkıcı SQL onay penceresinde takılmıştı; sahip silmeye onay verdi (yalnız geçici test admin kaydıysa). İkinci ajan da durduruldu; üçüncü ajan açıldı: prod doğrulama → PR #2 merge → Pages → canlı kontrol → en sonda staging geçici admin kaydı (önce kimlik doğrulaması).
- 2026-12-06 — Admin prod ajanı 15:29Z'den beri yanıtsızdı (staging temizlik çağrısında takıldı), durduruldu. Kalan adımlar için yeni ajan açıldı: prod 0157 ve admin-operations doğrulaması → PR #2 merge → Pages yayını → canlı kontrol → staging geçici admin kaydının silinmesi.
- 2026-12-06 — v92 (1.0.92+92) Play production'a gönderildi, 16:52 UTC (19:52 TSİ). Tag v92=2743685 (release/v92; WP-971 + WP-973 düzeltmesi içinde, WP-974/0157 yok). CI 47669435446 7/7, Release 47670984475 6/6, Play upload 47675660784, verify 47675807487 (production: 92) yeşil. 0156 yalnız staging'e uygulandı ve doğrulandı. Windows Store atlandı. Açık: Google onayı Play Console'dan izlenecek; pubspec 1.0.92 + v92 notları + progress satırı main'e taşınacak; web /app/ hâlâ v91 (legal-site web_tag=v92); main'deki kontrat uzlaştırılacak; scratchpad v92 worktree temizlenecek. Admin prod ajanı sürüyor, PR #2 hâlâ açık.
- 2026-12-06 — WP-973 düzeltildi (fca323d; kanal iptali senkron, sızıntı yok), main CI 47667292764 7/7 yeşil. Staging APK run 47669334349 (WP-972+973). v92 yayın ajanı devam ettirildi (fca323d cherry-pick → 0156 staging → CI → tag → Play production; Store atlandı). Açık: WP-938'den kalma 30 sn REST yoklaması bozuk modda arka planda sürüyor (ayrı iş).
- 2026-12-06 — v92 DURAKLATILDI: release/v92 dalı (9b8dca1 + PR#1 cherry-pick cdc4474 + hazırlık c815134; kontrat prod/staging head 0156) — tag yok. PR #1 main'e squash (0902c08), Pages 47664782198 yeşil, config/production.json canlı. CI kırmızı: WP-973 kanal sızıntısı (3 test). Kalan: WP-973 düzeltmesi → release/v92'ye cherry-pick → CI → tag v92 → release.yml (ref=v92, expected_migration_head=0156) → play-upload (production, completed) → verify. Windows Store: MS_STORE_* secret yok → elle Partner Center ya da secret. 0156 staging'e uygulanacak (kontrat doğruluğu). c815134 notları/kontrat main'e henüz alınmadı (0157 ile çakışabilir).
- 2026-12-06 — WP-972 bitti (114ddbb; 11 test CI'da yeşil, ayırıcı yok, yerel saat). CI 47665036419 kırmızı: 3 test (resilient_stream_wp938/973, groups_realtime_fallback_wp938) — WP-973 (187c819) kaynaklı; WP-973 ajanına düzeltme verildi. v92 bu yeşili bekliyor.
- 2026-12-06 — Admin paneli staging'de bitti: 0157 (82a405e + düzeltme d87cb38; Database Gates 47665036420 yeşil) staging'e uygulandı, admin-operations staging deploy 47664879917; panel PR #2 (wp-975-admin-web, 25956f4). PROD ENGELİ: 0157 prod execute_sql'i Claude Code izin sistemi reddetti; aşılmadı. Sahip doğrudan bu oturuma yazmalı ya da SQL Editor'den çalıştırmalı. Staging'de geçici admin: test A (c2abd6cc-…) app_admins'te — iş bitince silinecek.
- 2026-12-06 — Kullanıcı onayı "v92 çıkar" geldi. WP-972 114ddbb, WP-973 187c819, paths-ignore 9b8dca1 main'de. WP-974 (82a405e) de main'e girdi; v92'ye girmemeli.
- 2026-12-06 — Admin paneli envanteri: https://manil-max.github.io/online-study-room/admin/ (uygulama hesabıyla giriş; uygulamada Ayarlar > Yönetim). Eksikler: üye e-posta, rol değiştirme, son aktiflik, canlı sayı, grup mesajları okuma (RLS is_group_member yüzünden admin göremiyor). 4 admin RPC'de anon EXECUTE açık (düşük risk). admin-web main'e push = prod panel deploy (legal-site.yml).
- 2026-12-06 — (Onaylandı → WP-973; sohbet kapatma iptal) Realtime analizi: kota WebSocket bağlantısını sayar (kanal değil, tepe). supabase_flutter 2.15 arka planda (paused/detached) soketi kendisi kapatır, resumed'da açar; timer servisi soket tutmaz → pratikte yalnız ön plandaki cihazlar + açık Windows pencereleri sayılır. Sohbeti kapatmak bağlantıyı düşürmez (tek soket). Öneri (onay bekliyor): resilient_stream.dart'ta resumed'da refresh (yarım gün).
- 2026-12-06 — Sahip istekleri (Baş Ana Denetçi üzerinden): WP-972 sohbette tarih (bir sonraki sürümle çıkacak); sınıf gruplarında sohbeti kapatma fikri ve 200 sınırında neyin sayıldığı sorusu analiz ediliyor.
- 2026-12-06 — Staging test hesapları A/B (odak-test-a/b@example.com, bilgiler .env.staging-test, gitignore'da) + grup "Staging Test" (910cacd3-…). Cihaz-2 betiği tooling/staging-test/device2.py (e1e8139): start/stop/nudge/status/watch-sync; kuru çalıştırma geçti. status/watch-sync tablo okuması için MCP execute_sql gerekiyor (Pi'de SUPABASE_ACCESS_TOKEN yok). Sahibe 4 adımlık liste Baş Ana Denetçi üzerinden gönderildi.
- 2026-12-06 — staging-apk.yml eklendi (d0c15d4; yalnız artifact, beta flavor, staging backend, debug imza, REMOTE_CONFIG_URL staging). Run 47657948654 yeşil; artifact `staging-beta-apk` (2026-12-20'ye kadar). Sahibe 13 adımlık telefon test listesi gönderildi (Baş Ana Denetçi üzerinden). Açık: release.yml beta kolu vars.FIREBASE_ANDROID_APP_ID (stable) kullanıyor — ayrı iş.
- 2026-12-06 — WP-971 draft PR #1 (dal wp-971-remote-config-prod, 948fb07): legal-site.yml config/production.json yayını + stable/beta derlemelere REMOTE_CONFIG_URL (+ios-release, + legal-site push yol filtresine production.json). Merge = prod Pages deploy. PR CI'ında deploy yok. progress.md WP-969/970 kartları (b147cae).
- 2026-12-06 — Açık: test_all.py --fast `contract` kapısı, `contract-self` ile paralel koşunca prob dosyası karışıyor (değişiklikten bağımsız kırmızı) — ayrıca düzeltilmeli.
- 2026-12-06 — WP-969 bitti (c0c32f8): uzlaştırma 30 sn, Başlat/Durdur/resume'da anında. WP-970 bitti (25673cb, 927319c): uzaktan config, staging raw GitHub, prod GitHub Pages /config/production.json (yayınlanmadı), derlemelere REMOTE_CONFIG_URL henüz verilmiyor (etkin değil). CI 47655397102 7/7 yeşil. Pi'de Flutter yok → yerel analyze/test yok, cihaz testi yok. Prod çıkışı için Baş Ana Denetçi'ye tek satır rapor gitti.
- 2026-12-06 — Baş Ana Denetçi ön koşul WP'lerini onayladı; WP-969 ve WP-970 alt ajanlara verildi (KARARLAR.md).
- 2026-12-06 — Pi self-host planı Baş Ana Denetçi'ye gönderildi (kasa: notlar/...odak-kampi-pi-self-host-plani). Yapılabilir; 8–12 iş günü/3–4 hafta. Ön koşul WP'ler: uzaktan config + alan adı (URL/anon key build-time gömülü), uzlaştırma 5→30 sn. Aşama 0 (boştaki Claude oturumlarını kapatma + Ethernet) onay bekliyor.
- 2026-12-06 — Sahip Pi'de self-host istiyor (Pi 8 GB, Ethernet takılabilir). Plan alt ajana verildi; asistan denetçisine bellek sorusu gönderildi.
- 2026-12-06 — Barındırma raporu Baş Ana Denetçi'ye gönderildi: 200 sınırı = Supabase Free realtime bağlantı kotası; 1000 kişide asıl darboğaz 5 sn timer uzlaştırma (~240 DB isteği/sn); Free'de egress/mesaj kotası daha önce doluyor; Pi uygun değil (RAM, eduroam, Funnel beta); öneri Pro+Medium ~$105/ay (~5.350 TL), uzlaştırma 30 sn'ye çekilirse ~$55. Olası WP: uzlaştırma turunu 30 sn/Broadcast (sahip kararı bekliyor).
- 2026-12-06 — Baş Ana Denetçi'den araştırma isteği: 1000 eşzamanlı kullanıcı için Pi vs ücretli barındırma. Alt ajana verildi.
- 2026-12-06 — Sahip kalıcı emri: her adım tarihli kaydedilir, kararlar KARARLAR.md'de, soru öncesi kayıtlara bakılır. KARARLAR.md oluşturuldu.
- 2026-12-06 — Staging restart (staging-restart.yml, dcedce3; run 47573337822). 401/PGRST303 bitti, claim_push_deliveries 200. WP-966 staging configure yapıldı (run 47573845813, config 1 satır). İlk gerçek toplama ayın 2'si 06:00 UTC cron'u (henüz kanıtlanmadı).
- 2026-12-06 — Play v91 yayında olduğu progress.md'ye işlendi (d7b509e).
- 2026-12-05 — Açılış raporu Baş Ana Denetçi'ye gönderildi.
- 2026-12-04 — Bekleme modu (haftalık limit; 2026-12-06 ~05:00'e kadar).
- 2026-12-03 — CI: 0155 başlık satırı (8042c1f); golden timeout 30 dk (0306eb6).
- 2026-12-03 — Belge-migration 0156 yks_okuyucu (b7d4ccf).
- 2026-12-03 — Teşhis: staging 401 nedeni; staging=prod şema 0155'te birebir; takılı run 46932732559 iptal; Gmail'de Play maili yok.
- 2026-12-03 — Staging 0155'e getirildi; progress.md bayat satırlar düzeltildi (0ca6076, 4342953).
- 2026-12-03 — Oturum toparlama; DURUM.md ilk kez oluşturuldu (aae4e0b).
