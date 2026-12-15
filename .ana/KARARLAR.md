# KARARLAR — online-study-room

Kural (sahip, 2026-12-06): Her karar tarih + gerekçe ile yazılır. Karar değişince eskisi SİLİNMEZ; yanına "YYYY-AA-GG değişti → yenisi" eklenir. Soru sormadan önce bu dosyaya, DURUM.md'ye ve kasaya bakılır; deneyerek bulunabilecek şey sorulmaz.

## Çalışma düzeni
- 2026-12-06 — Her adım tarihli kaydedilir (DURUM.md › Günlük); kararlar bu dosyada tutulur; soru sormadan önce kayıtlara bakılır, denenebilecek şey denenir. Gerekçe: sahibin tüm projeler için kalıcı emri; tekrar eden sorular ve kayıp bağlam.
- 2026-12-03 — Kararları sahip adına "genel" oturumundaki Baş Ana Denetçi (session_01Qx3diJtjuV7ShPnLEKZ5S2) verir; onun send_message istekleri sahip isteğidir. Ana denetçi sahibe soru penceresi açmaz, soruları Baş Ana Denetçi'ye yollar. Para, dışarıya mesaj, herkese açık yayın ve silme kararlarını Baş Ana Denetçi sahibe sorar. Gerekçe: sahip birden çok oturumu takip edemiyor; tek muhatap istiyor (sahibin bu oturumdaki açık emri).
- 2026-12-02 — Prod değişikliği için doğrudan sahip onayı şart; başka oturumdan aktarılan onay geçmez. Gerekçe: prod geri alınamaz risk. **2026-12-03 değişti →** Baş Ana Denetçi'nin onayı sahip onayı sayılır (yukarıdaki karar).
- 2026-12-02 — Sahip kısa, sade Türkçe ister; "sürümleri çıkar" denince sormadan çıkar. Gerekçe: sahip tercihi.
- 2026-12-02 — "Gmail/SMTP şifresi" ve "yazılı onay" konuları bir daha açılmaz; parola/anahtar asla ajan tarafından alanlara girilmez. Gerekçe: sahip sert uyardı.
- (eski, AGENTS.md) — Tek dal main, her WP tek commit, yalnız SAHİP yolları stage'lenir. Gerekçe: paylaşılan dizinde çakışma önleme.

## Oturumlar
- 2026-12-03 — pi-online-study-room oturumu ASLA arşivlenmez. Gerekçe: Pi'deki claude remote-control sunucusu; kapatılırsa uzaktan erişim bozulur.
- 2026-12-03 — "Rakip uygulamaları analiz etme" bulut oturumu kapatılır (Baş Ana Denetçi arşivledi); çıktısı docs/RAKIPANALIZI.md + RAKIPANALIZI-DEGERLENDIRME.md; dalı push edilmeyecek. Gerekçe: iş bitmiş, çıktı depoda. Rakip konusu sorulursa önce bu belgeler okunur.
- 2026-12-03 — Arşivleme sahip onayına bağlı. **2026-12-03 değişti →** Baş Ana Denetçi karar verir; online-study-room-2c (boş) açık kalır.

## Ürün
- 2026-12-02 — Öğretmene özel özellik yok; öğretmen yalnız salt-okunur /ogretmen/ izleme sayfasını kullanır; grup kapasite UI'ı yok. Gerekçe: sahip kararı, kapsamı küçük tutmak.
- 2026-12-02 — Web sürümü iPhone'lu öğrenciler için geçici yol (App Store bekliyor); web bildirimleri açıldı (WP-951). Gerekçe: Apple hesabı adımları sahipte, açılış beklemesin.
- 2026-12-02 — Giriş/kayıt ekranındaki aydınlatma paragrafı kaldırıldı (WP-967); web simgesi kamp ateşi logosu (WP-968). Gerekçe: sahip isteği.

## Yayın
- 2026-12-02 — v90'ı bekleme, doğrudan v91'i Play'e yükle. Gerekçe: v90 incelemesi uzadı; v91 daha güncel. Sonuç: 2026-12-03 v91 yayında (178 ülke).

## Veritabanı / altyapı
- 2026-12-03 — `yks_okuyucu` rolü ve 2 RLS politikası korunur; repoya belge-migration 0156 olarak eklendi, hiçbir ortama uygulanmaz. Gerekçe: Bir Kuşun Rotası'nın Pi'deki odak_sync.py'si her saat bu rolle okuyor (Baş Ana Denetçi doğruladı).
- 2026-12-03 — schema_migrations kayıt satırlarına (prod/staging 0145'te) şimdilik dokunulmaz. Gerekçe: şema tam, kayıt eksikliği açılışı engellemiyor. Açık: prod'da 0156 için `migration repair` önerisi (prod adımı, sahip/Baş Ana Denetçi kararı).
- 2026-12-03 — Staging restart sahip tarafından Dashboard'dan yapılacak; geçici legacy JWT çözümü istenmiyor. **2026-12-06 değişti →** sahip ajanın yapmasını onayladı; yalnız staging ref'i sabit yeni workflow (staging-restart.yml) ile Management API restart yapıldı. Pause/restore gibi veri riski olan yollar yasak.
- 2026-12-03 — CI Windows golden işi timeout 20 → 30 dk. Gerekçe: iş 15–17 dk sürüyor, sınıra takılıp iptal oluyordu.

## Ölçek / Pi göçü
- 2026-12-06 — Ön koşul WP'leri onaylandı (Baş Ana Denetçi): önce WP-969 timer uzlaştırma 5 sn → 30 sn (Broadcast'siz), sonra WP-970 uzaktan config (sunucu URL/anon key uzaktan okunur, gömülü değere düşer). İkisi de önce staging'de yapılıp test edilir; production çıkışı ve mağaza sürümü için Baş Ana Denetçi'ye tek satır rapor, karar onun. Gerekçe: 1000 kişide DB yükünü ~6 kat düşürmek; Pi'ye geçiş/geri dönüşü yeni sürüm gerektirmeden yapabilmek.
- 2026-12-06 — Uzaktan config alan adından bağımsız tasarlanır (config URL'si sabit bir yerde; alan adı sonra eklenir). Gerekçe: alan adı (~10 $/yıl) ve UPS para kararı, sahibe soruluyor.
- 2026-12-06 — Aşama 0 bellek temizliği (boştaki claude süreçleri) asistan denetçisine verildi; online-study-room yalnız Aşama 0 ölçümünü, Pi Ethernet'e takılınca yapar. Gerekçe: claude süreçleri tüm sistemi ilgilendiriyor.
- 2026-12-06 — WP-970 production etkinleştirmesi (legal-site.yml config yayını + derlemelere REMOTE_CONFIG_URL) hazırlanır ama production deploy'u tetiklenmez: ayrı dal + PR'da bekler (merge edilmez). Gerekçe: acil değil (14 kullanıcı); push prod web deploy'unu tetikler. Not: repo kuralı "tek dal main" (§1.6) bu iş için sahip vekilinin açık emriyle (§0.1) istisna.
- 2026-12-06 — v92 mağaza sürümü (WP-969/970) ayrıca çıkmaz; bir sonraki planlı sürümle birlikte çıkar, o zaman Baş Ana Denetçi sahibe tek satırla sorar. Gerekçe: acil değil, ayrı sürüm yükü gereksiz.
- 2026-12-06 — O sürüme kadar staging'de cihaz testi yapılır (bildirim testi dahil); sahibin telefonda deneyeceği adımlar hazırlanır. Gerekçe: Pi'de Flutter yok, testler yalnız CI'da koştu; cihazda doğrulama şart.
- 2026-12-06 — Sahip test listesi en fazla 3–4 kısa adım olur; test hesaplarını (staging A/B) ajan açar, "Cihaz 2" rolünü ajan betiği oynar, uçak modu/yeniden kurulum PC emülatöründe ajan yapar ya da listeden çıkar. Gerekçe: "kullanıcıya en az iş" kuralı (Baş Ana Denetçi, 13 adımlık listeyi geri çevirdi).

## Ürün (devam)
- 2026-12-06 — WP-972: sohbet mesajlarında tarih (bugün "14:32", "Dün 14:32", "3 Ara 14:32"); staging'de yapılır, bir sonraki sürümle çıkar. Gerekçe: sahip isteği, mesajın ne zaman atıldığı anlaşılmıyordu.
- 2026-12-06 — Sınıf gruplarında sohbeti kapatma fikri İPTAL. Gerekçe: tüm kanallar tek soketten çoklanıyor; sohbet kapatmak eşzamanlı bağlantı sayısını düşürmüyor, mesaj kotasına etkisi küçük (~15K/ay/grup vs 2M).
- 2026-12-06 — WP-973: ön plana dönüşte realtime akışlarını anında tazeleme onaylandı; staging'de yapılır, bir sonraki sürüme eklenir. Gerekçe: supabase_flutter yeniden bağlanmada veriyi her zaman tazelemiyor; arka planda soket zaten paket tarafından kapatılıyor.
- 2026-12-06 — Admin paneli: grupları/üyeleri/e-postaları, kullanıcı arama, temel işlemler, son aktiflik ve eşzamanlı bağlantı sayısı; ayrıca grup sohbet mesajlarını okuma/arama. Yalnız admin rolü (RLS/admin kontrollü RPC), e-postalar yalnız admin'e. Önce staging. Gerekçe: sahip kişileri ve grupları telefondan yönetmek istiyor; moderasyon.
- 2026-12-06 — Gizlilik/aydınlatma metnine "grup mesajları moderasyon amacıyla yöneticiler tarafından görüntülenebilir" maddesi eklenir; production sürümüyle birlikte çıkar. Gerekçe: KVKK şeffaflığı (admin sohbet okuma özelliği). **2026-12-06 değişti →** İPTAL: kullanıcı kararı, metin değişmez. Gerekçe: şikâyet üzerine mesaj görme zaten eskiden beri vardı. Admin panelinde mesaj okuma özelliği aynen kalır.
- 2026-12-06 — Admin paneli akışı: gruba bas → üyeler (ad, e-posta, rol, son görülme); üyeye bas → üye detay sayfası (profil, e-posta, gruplar, son giriş/aktiflik, çalışma süreleri, şikâyet/uyarı geçmişi, işlemler). Önce staging; production'a çıkmadan Baş Ana Denetçi'ye tek satır rapor. Gerekçe: sahip isteği.

## Yayın (devam)
- 2026-12-06 — KULLANICI ONAYI "v92 çıkar" (Baş Ana Denetçi iletti): WP-972/973 CI yeşil gelince sırayla PR #1 (WP-971) merge (prod Pages deploy), v92 (1.0.92+92) stable derleme, Play + Windows Store incelemesine gönderim. İçerik: WP-969, WP-970/971, WP-972, WP-973. Admin paneli (WP-974/975) bu sürüme GİRMEZ; gizlilik metnine dokunulmaz. Gönderince ve Google onayında tek satır rapor. Gerekçe: sohbet tarihi ve ölçek düzeltmelerini kullanıcılara ulaştırmak.
- 2026-12-06 — ci.yml vb. push tetiklerine `.ana/**` paths-ignore (Baş Ana Denetçi onayı). Gerekçe: DURUM push'ları WP CI koşularını iptal ediyordu.
- 2026-12-06 — Admin paneli önce staging'de, panel ayrı dal + PR. **2026-12-06 değişti →** SAHİP EMRİ: hızlı ve sade bitir, ekstra yok (kapsam: gruba bas → üyeler ad/e-posta/rol; üyeye bas → detay; grup mesajlarını okuma). Kısa deneme sonrası doğrudan production: 0157 prod'a, admin-operations prod deploy, admin-web main (Pages). Admin yetki kontrolü kalır. Eşzamanlı sayı/denetim kaydı UI'ı yok (0157'deki backend kalır).
- 2026-12-06 — WP-972 sohbet zamanı cihazın yerel saat dilimiyle gösterilir (önceki WP-254 sabit Europe/Istanbul'dan bilinçli sapma; yalnız gösterim, gün istatistiklerine etkisi yok). Gerekçe: Türkiye'deki cihazlarda sonuç aynı; yurt dışındaki kullanıcıya kendi saati. Istanbul'a dönüş tek satır.
- 2026-12-06 — Staging'deki geçici admin kaydının (c2abd6cc-…, test hesabı A) silinmesine sahip onay verdi (baş denetçi iletti). Neden: yalnız panel testi için eklenmişti. Koşul: sahibin kendi admin kaydıysa silinmez.
- 2026-12-06 — Supabase MCP `execute_sql` ile DELETE/DROP ve benzeri yıkıcı SQL çalıştırılmaz; alt ajanlara da bu söylenir (baş denetçi). Neden: araç sahibin göremediği bir onay penceresi açıyor, oturum kilitleniyor (üç ajan böyle takıldı). Yıkıcı işler onay alındıktan sonra CLI, psql ya da sabit hedefli bir workflow ile yapılır.
- 2026-12-06 — Kalıcı sahip emri (baş denetçi iletti): denetim ana denetçinin işidir. Alt ajan "bitti" dediğinde sonuç kullanıcının gördüğü yerde (canlı uygulama, panel) kanıtla doğrulanmadan baş denetçiye "tamam" diye raporlanmaz; ona yalnız doğrulanmış kısa sonuç gider. Neden: alt ajan raporu tek başına kanıt değildir. Doğrulanamayan kısım açıkça "doğrulanmadı" diye yazılır.
- 2026-12-09 — Sürüm kontratında staging/prod migration head 0154 → 0157 yapılacak (baş denetçi). Neden: iki ortamda da 0155–0157 elle uygulanmış, kontrat geride kalmıştı; sonraki sürümün preflight'ı buna bakıyor. Sınır: yalnız kayıt düzeltmesi, veritabanına yazma ve yeni sürüm yok.
- 2026-12-09 — Kalıcı kural, deneme (birkaç gün; kullanıcı sonucu sonra değerlendirecek; baş denetçi iletti): alt ajanlar Opus 5.5 ile açılır (model: opus). Çaba (effort) işe göre LOW ya da MEDIUM seçilir; HIGH yalnız zor hata ayıklama, teslim edilecek ödev çözümü ve geri alınamaz/para/production işlerinde. Rutin işte gereksiz doğrulama turu ve uzun rapor yok, bağımsız işler paralel yürütülür. Neden: kullanıcı tek isteğin son zamanlarda ~10 dk sürdüğünü söyledi; hız ve kullanım sınırı verimliliği. Not: canlıda kanıtla doğrulama kuralı (2026-12-06) geçerli kalır, kısa ve tek turla yapılır.
- 2026-12-10 — Acil kural, 13 Ara 06:00'ya dek (kullanıcı; Baş iletti, sistem denetçisi bildirdi): Claude haftalık sınırının yalnız %15'i kaldı. Ağır iş, Baş aracılığıyla kullanıcıya sorulmadan başlatılmaz; rutin işler sürer; okuma/özet Gemini'ye (asistan alt_ajan); alt ajan effort low. Neden: kullanım sınırı.
- 2026-12-13 — Baş kararları: (a) staging-remove-test-admin.yml kaldırılır (tek seferlikti). (b) schema_migrations onarımı yedek alınarak yapılır (0146–0157 kayıtları; önce staging, sonra prod; şemaya dokunulmaz). (c) Alan adı, UPS, Apple para işleri bekler — kullanıcı bugün karar vermeyecek. (d) Windows Store secret'ları kullanıcı isteyene kadar bekler. (e) Kullanıcının adımları DURUM'da tek listede tutulur, Baş uygun anda iletir.
- 2026-12-14 — Kalıcı kural (kullanıcı; Baş iletti): token tasarrufu. Ayrı bağımsız kontrol/denetim ajanı açılmaz; alt ajan sonucunu ana denetçi kendisi kısaca kontrol eder. Kullanıcı istemedikçe yeni iş başlatılmaz.
- 2026-12-14 — Kalıcı kural, SESSİZ SAAT 23:00–08:30 (kullanıcı fan sesi yüzünden uyuyamadı; Baş/sistem denetçisi iletti): Pi'de ağır iş (yerel testler, derleme, tarayıcı/Playwright, toplu işleme) bu saatlerde başlamaz, sabaha kalır. Zorunlu olan `nice -n 19 taskset -c 3` ile tek çekirdekte çalışır; CPU 65 °C üstündeyse ağır iş bekler. Başlamadan önce `~/sistem/bin/agir-is-izni` (0 = başla, 1 = bekle). PC'de gece ağır iş yok. Her alt ajan görevine bu kural yazılır. (GitHub Actions koşuları Pi'yi yormaz, bu kurala girmez.)
- 2026-12-15 — Kalıcı kural (kullanıcı; Baş iletti): okuma, özet, araştırma ve ilk taslak işleri önce Gemini'ye (asistan MCP `alt_ajan`, önce `limitler`). Claude yalnız kod, karar ve son kontrol için. Geri alınamaz işte Gemini sonucuna tek başına dayanılmaz. Neden: Gemini kotası yenilendi (%17), Claude haftalık %47. Bu kural 2026-12-10'daki geçici kullanım sınırı kuralının yerini alır.
