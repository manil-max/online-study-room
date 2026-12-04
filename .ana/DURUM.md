# DURUM — online-study-room
Son güncelleme: 2026-12-03

## Açık işler
- Staging 401 teşhisi (2026-12-03, salt-okur): kod ve anahtar türü prod ile aynı; staging PostgREST sb_secret için üretilen JWT'yi "JWT issued at future" diye reddediyor (en az 2026-11-20'den beri; staging Postgres 2026-07-20'den beri restart edilmemiş). Önerilen: sahip staging'i Dashboard → Settings → General → Restart project; sonra Report Collector Activation (staging, configure_collector); başarı = claim_push_deliveries 200. Çözmezse Supabase destek.
- Şema (2026-12-03): staging=prod 0155'te birebir (sütun/index/cron/fonksiyon imza+grant; gövde farkları yalnız prod CRLF). Fark: prod'da repoda olmayan elle eklenmiş `yks_okuyucu` rolü (study_sessions+subjects SELECT, 2 RLS politikası) — kaynağı sorulacak.
- Play v91: Gmail'de inceleme maili yok (başka hesaba gidiyor olabilir); Play Console'dan bakılmalı.
- 2026-12-03 — Staging 0155'e getirildi (0146–0154 zaten uygulanmıştı, 0155 execute_sql ile uygulandı, doğrulandı). schema_migrations hem staging hem prod'da 0145'te kalmış (kayıt eksik, şema tamam).
- WP-966 staging configure BLOKLU: staging'de Edge'e verilen secret key PostgREST'te 401 PGRST303; push dispatcher her dakika claim_failed. Çözüm sahipte: staging API key/JWT secret düzeltilsin, sonra report-collector-activation.yml target=staging çalıştırılsın.
- Yayın: v91 (1.0.91+91, etiket 8362c48b) Release 6/6 + web (/app, /admin, /ogretmen) yeşil. Play: 2026-12-02 22:52 sohbetine göre v90 iptal sayıldı, v91 production'a yüklendi, Google incelemesinde (1-3 gün). `progress.md` Play satırı hâlâ "v90 incelemede, v91 bekliyor" diyor → bayat, güncellenmeli.
- 0155 (iç XP yardımcılarının anon/authenticated erişimi kapatma): commit 857c825 push edildi; 2026-12-03 sahibin GO'suyla PRODUCTION'a uygulandı ve doğrulandı (anon/authenticated execute yok, service_role var). schema_migrations'a kaydı yok. Staging'e uygulanmadı (staging 0146-0155 geride). progress.md'de DB head hâlâ 0145 yazıyor (bayat); sohbetlerde 0154'e kadar uygulandı (production aktive, staging configure eksik).
- WP-966 aylık rapor toplayıcı: staging'de "configure" adımı eksik (f5f737e).
- WP-951 web bildirimleri açıldı ama gerçek cihazda (iPhone/Chrome) bildirim gelişi hiç denenmedi.
- iOS/App Store bloğu (WP-900…919): hazırlık yapıldı, sahibin Apple hesabı adımları bekliyor; geçici çözüm olarak iPhone'lular web uygulamasını kullanıyor.
- Yarın sabah kontrol önerisi: cron.job_run_details jobid 13/14 (retention sweep ilk koşu) "succeeded" mı.
- Çalışma ağacında ilgisiz satır-sonu farkları var (.claude/launch.json, auth_gate.dart, password_reset_platform.dart, windows generated, deno.lock); dokunma.
- Staging Supabase JWT/API anahtar sorunu (PGRST303) çözülmedi (belirsiz).
## Çalışan alt ajanlar
- (yok)
## Bekleyen onaylar
- BEKLEME MODU: haftalık Claude limiti uyarıda; 2026-12-06 ~05:00'e kadar yeni iş açılmaz (Baş Ana Denetçi kararı).
- Staging restart: sahip bilgisayar başındayken yapacak (acil değil). Sonra WP-966 staging configure çalıştırılacak. Geçici legacy JWT çözümü istenmiyor.
- Play v91: beklemede.
- Play'de v91 incelemesinin sonucu (Google; sahip izler).
- Okul/anne tarafı: öğrenci kullanımı için okul onayı süreci (sahip işi; kullanıcı yazılı onay konusunu kapattı, bkz. kararlar).
## Son kararlar
- 2026-12-03 — 0155 dosya-adı başlık satırı düzeltildi (8042c1f), migration-head kapısı ve Database Gates yeşil. CI golden işi 20 dk timeout'a takılıyordu (iş 15-17 dk) → 30 dk yapıldı (0306eb6); rerun yeşil.
- 2026-12-03 — yks_okuyucu rolü Bir Kuşun Rotası odak_sync.py tarafından kullanılıyor; korunur. Belge-migration 0156 eklendi (b7d4ccf), hiçbir ortama uygulanmadı (CI otomatik uygulamıyor). İleride prod'a db push yapılırsa 0156 zararsız ama `migration repair` ile uygulanmış işaretlemek daha temiz.
- 2026-12-03 — SAHİP KARARI: Kararları sahip adına "genel" oturumundaki Baş Ana Denetçi (session_01Qx3diJtjuV7ShPnLEKZ5S2) verir; ondan send_message ile gelen istek = sahip isteği. Sahibe soru penceresi (AskUserQuestion) açılmaz; sorular send_message ile Baş Ana Denetçi'ye gider. Para, dışarıya mesaj, herkese açık yayın ve silme kararlarını Baş Ana Denetçi sahibe sorar.
- 2026-12-03 — Oturum toparlama (Baş Ana Denetçi isteği): pi-online-study-room = Pi remote-control sunucusu, ASLA arşivleme. online-study-room-2c boş (iş/karar yok). "Rakip uygulamaları analiz etme" (bulut, session_01QQJuxFhePcHdjjCZ8EsEpi) bitmiş iş; çıktısı docs/RAKIPANALIZI*.md'de; branch claude/competitor-app-analysis-jurtgw (1bb9467, df11d85) GitHub'a hiç push edilmedi, gerek yok. Arşivleme sahip onayına bağlı.
- 2026-12-03 — Bulutta açılmış eski "Rakip uygulamaları analiz etme" sohbeti kapatıldı; çıktısı depoda: docs/RAKIPANALIZI.md ve docs/RAKIPANALIZI-DEGERLENDIRME.md (Tem–Ağu 2026). Rakip konusu sorulursa önce bunları okut.
- 2026-12-02 — Uygulamada öğretmene özel özellik yok; öğretmen yalnız salt-okunur /ogretmen/ izleme sayfasını kullanır; grup kapasite UI'ı yok.
- 2026-12-02 — "Gmail/SMTP şifresi" ve "yazılı onay" konularını bir daha açma (sahip sert uyardı, hafızaya yazıldı). Parola/anahtar asla ajan tarafından alanlara girilmez.
- 2026-12-02 — v90'u bekleme, doğrudan v91'i Play'e yükle (yapıldı).
- 2026-12-02 — Giriş/kayıt ekranındaki aydınlatma paragrafı kaldırıldı (WP-967); eski ikon yerine kamp ateşi logosu web simgesi (WP-968).
- 2026-12-02 — Web sürümü iPhone'lu öğrenciler için geçici yol; web bildirimleri yapıldı (WP-951).
- 2026-12-02 — Sahip kısa, sade Türkçe ister; soru sorulmasından hoşlanmaz; "sürümleri çıkar" denince sormadan çıkar. Prod değişikliği için doğrudan sahip onayı şart (başka oturumdan aktarılan onay geçmez).
- Kural: tek dal main, her WP tek commit, yalnız SAHİP yolları stage'lenir (.agents/AGENTS.md).
