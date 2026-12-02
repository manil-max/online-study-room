# Odak Kampı — Kalite Programı ve Ürün Yol Haritası (Master Plan)

> **Başlangıç:** 2026-07-12 · **Bu dosya tek kanonik yönetişim kaynağıdır.**
> **Sadeleştirme (2026-07-19):** Tamamlanmış programların tarihsel kapsam ve tanı ayrıntısı Git geçmişindedir. Burada **canlı yönetişim** kaldı: çalışma sistemi, kalite kapıları, eşzamanlılık kuralı, platform/güvenlik ilkeleri, açık Play programı, cihaz QA, açık kararlar.

## Kanıt etiketleri (her iddiada kullanılır)

| Etiket | Anlamı |
|---|---|
| `Kodda doğrulandı` | İlgili dosya/satır okunarak teyit edildi. |
| `Cihazda doğrulanmalı` | Gerçek Android cihazda kanıt gerektirir. |
| `Ürün kararı gerekiyor` | Ürün sahibinin kararı olmadan ilerlenmez. |

---

## 2. Temel İlke: İki "Tamamlandı" Tanımı

1. **Kod/ekran oluşturuldu.**
2. **Özellik kullanıcı beklentisini karşılıyor ve cihazda güvenilir çalışıyor.**

**Artık yalnızca (2) "tamamlandı" sayılır.** Kalite programının özü budur.

---

## 4. Çalışma Sistemi (yönetişim — CANLI)

### 4.1 WP durum merdiveni (8 aşama)

1. `Planlandı` · 2. `Geliştiriliyor` · 3. `Kod tamamlandı` · 4. `Otomatik test geçti` · 5. `Gerçek cihaz QA geçti` · 6. `Ürün kabulü geçti` · 7. `Yayınlandı` · 8. `Yayın sonrası doğrulandı`

Bir ajan yalnız ilk 3–4 aşamayı kapatabilir. **"Tamamlanan"a geçiş için gerçek cihaz (5) ve ürün kabulü (6) zorunludur.**

### 4.2 Her WP için zorunlu teslim paketi

Problem tanımı · kullanıcı senaryoları · kapsam dışı · tasarım/prototip · teknik tasarım · veri/migration etkisi · RLS/güvenlik · edge-case listesi · otomatik testler · gerçek cihaz test matrisi · performans/batarya · erişilebilirlik · geri alma planı · kanıtlar (ekran/video/test çıktısı) · ürün sahibi kabulü.

### 4.3 Release kalite kapısı

> **Sahip kararı 2026-12-02 (WP-948): beta kanalı kapatıldı.** `beta-v*` yayınlanmaz, release.yml onu reddeder. Aşağıdaki "beta soak", "beta APK" ve "staging = beta" maddeleri **askıda**; cihaz kabulü local derleme ya da stable aday APK ile yapılır. Staging Supabase silinmedi: **yedek sunucu B** olarak production ile aynı migration zincirinde tutulur (`docs/SUNUCU-BOLME-PLANI.md`).

Aşağıdakilerden biri sağlanmıyorsa **stable release çıkmaz:** kritik/ağır bug 0 · migration dry-run başarılı · Supabase staging başarılı · tüm otomatik testler başarılı · Android release build başarılı · gerçek Samsung cihaz testi başarılı · temel kullanıcı yolculukları başarılı · widget/bildirim cold-start başarılı · recovery/admin/RLS testleri başarılı · beta soak ≥ 3 gün · rollback planı hazır.

### 4.3.1 Cihaz kabul adayı politikası

- Android gerçek-cihaz kabulünün varsayılan adayı, **GitHub prerelease olarak yayımlanmış benzersiz beta APK**dır; beta yalnız staging backend'e bağlanır.
- Worker önce adayın tag/SHA/migration head/asset SHA-256 değerlerini doğrular. Aynı aday uygunsa GitHub'dan indirip doğrudan cihaza kurar; aday yoksa veya kod değiştiyse normal preflight sonrası yeni, tekrar kullanılmayan `beta-v<patch*100+sıra>` tag'i ve prerelease oluşturur.
- Bu cihaz-kabul akışında ayrıca “beta yayını çıkarılsın mı?” ürün onayı istenmez; bu politika kalıcı kullanıcı kararıdır. Yine de production/stable tag, production migration/Edge deploy ve Store yayını için somut ayrı GO zorunluluğu aynen korunur.
- Her koşumda beta tag'i, commit SHA, staging migration head, APK SHA-256, cihaz/model/API ve ölçüm sonuçları redacted kabul kaydına yazılır. Başarısızlık yeni bir debug WP'sidir; aynı beta tag'i yeniden kullanılmaz.

### 4.4 Ölçülebilir kabul kriterleri (örnekler)

"Apple seviyesinde" tek başına kriter değildir; ölçülebilir karşılığı:
- Sayaç uygulama kapalıyken 8 saatte ≤ ±1 sn sapar.
- Widget aksiyonu ≤ 500 ms görsel geri bildirim verir.
- Oturum kaydı sonrası uygulama içi istatistik ≤ 1 sn'de değişir.
- Ana ekran stats widget'ı oturum bitiminden ≤ 5 sn sonra yenilenir.
- Hiçbir başarı aynı kademe için iki kez XP vermez.
- Tema değişince ana UI yüzeylerinin ≥ %95'i yeni token setinden beslenir.
- Kritik metinlerde WCAG AA kontrastı sağlanır.
- Samsung ve Pixel test matrisinde bildirim/widget davranışı kanıtlanır.

---

## 5. Altyapı İlkeleri (CANLI)

> Çekirdek: Flutter + Riverpod 3 + Supabase + çift repository + RLS + offline-first; felsefe "yıkma, güçlendir". Tarihsel karar ayrıntısı Git geçmişindedir.

### 5.2 Android native platform sınırları (`Cihazda doğrulanmalı`)

- Bildirimin son **görünümünü sistem/OEM belirler**; Samsung/Pixel/sürümlerde piksel-aynı görünüm garanti edilemez. Hedef `HH:MM:SS` + butonlar ulaşılabilir, layout OEM'e bağlı.
- Bildirim aksiyonları app açmadan native receiver/service ile çalışır; uzun görünür işler foreground service + kalıcı bildirim; **servis başlangıç kısıtları ve sürüm farkları** dikkate alınır.
- Widget'ı **saniyede Flutter'dan yeniden çizmek yanlıştır.** Periyodik güncelleme <30 dk garanti değil, WorkManager <15 dk'ya uygun değil. Canlı süre için native `Chronometer`; state değişimi için receiver/service; stats widget'ları **olay bazlı**.
- Gerekli izinler: `FOREGROUND_SERVICE`(+tip), `WAKE_LOCK`, `SCHEDULE_EXACT_ALARM`/`USE_EXACT_ALARM`, `USE_FULL_SCREEN_INTENT`, `RECEIVE_BOOT_COMPLETED`.

### 5.3 Güvenlik ve veri bütünlüğü (kalite kadar kritik)

- **Sosyal profil görünürlüğü:** yalnız ortak aktif grup üyesi görebilmeli; e-posta görünmemeli; adminlik erişimi otomatik genişletmemeli.
- **Server-authoritative ilerleme:** XP ve achievement progress istemcide hesaplanmaz. Akış: server-side RPC/Edge Function + **idempotent achievement event** + **append-only XP ledger** + denetim/test.

### 5.4 Ortam ve migration yönetişimi (CANLI)

> **Sahip kararı 2026-12-02 (WP-948): beta kanalı kapatıldı.** `beta-v*` yayınlanmaz, release.yml onu reddeder. Aşağıdaki "beta soak", "beta APK" ve "staging = beta" maddeleri **askıda**; cihaz kabulü local derleme ya da stable aday APK ile yapılır. Staging Supabase silinmedi: **yedek sunucu B** olarak production ile aynı migration zincirinde tutulur (`docs/SUNUCU-BOLME-PLANI.md`).

- Üç ortam vardır: local Supabase (geliştirme), ayrı staging Supabase (beta), production Supabase (stable).
- **Beta yalnız staging'e, stable yalnız production'a bağlanır.** Ortam/kanal uyuşmazlığı fail-closed olur.
- `supabase/migrations/` tek kanonik zincirdir; local → staging → production terfisi yapılır. Ortama özel SQL çatalları yasaktır.
- Remote'a uygulanmış migration immutable'dır; düzeltme yeni ileri migration ile gelir.
  - 🔴 **Tek istisna — "yarı uygulanmış zincir" (2026-08-09, WP-549/`0124` ile kanıtlandı):** bir migration *bazı* ortamlara uygulanmış ama başka bir ortamda **kırılıyorsa**, ileri migration çözüm **değildir** — `db push` kırık migration'ı önce koşturur ve zincir hiç ilerlemez. Bu durumda kırık migration **yerinde** düzeltilir. Şartlar: (1) sapma migration'ın kendi başlığında, commit mesajında ve `deploy-contract.json`'da yazılır; (2) uygulanmış ortamda düzeltmenin veri etkisi olmadığı **kanıtlanır** (`0124`'te kanıt: staging'de eşleşen satır olmadığı için orijinal ifade sıfır satıra dokunmuştu — zaten bu yüzden geçmişti); (3) düzeltmeyi ölçen bir test aynı commit'te gelir. Bu üçü yoksa istisna yoktur.
- **Taze kurulumda sıfır satıra dokunan hiçbir ifade "sınandı" sayılmaz.** `where ... is null` biçimindeki backfill'ler boş veritabanında hep geçer; kapı yeşil yanar, kusur production verisinde patlar (`0124`, 27. ifade). Böyle bir ifade yazan migration, satırı **elde kuran** bir pgTAP testi getirmek zorundadır.
- Ürün davranışını bağlayan yazılı kararlar: `docs/URUN-POLITIKALARI.md` (regresyonda eski düzen seçenek kalır · kalıcı ücretsiz+reklamsız · zorlama yok · durdur≠sil · açılışta yalnız TR · araç yığınına girilmez).
- Production mutasyonu için staging kanıtı, cihaz QA, ≥3 gün soak, backup, dry-run, post-check ve o somut deploy'a açık ürün sahibi GO zorunludur.
- `supabase db reset --linked` remote ortamda yasaktır. Normal migration deploy'u SQL Editor değil Supabase CLI üzerinden izlenebilir geçmişle yapılır.
- Ayrıntılı operasyon sözleşmesi: `docs/ORTAM-MIGRATION-YONETISIMI.md`.

---

## 7. Program Sırası ve Eşzamanlılık (CANLI)

**Eşzamanlılık kuralı:** Varsayılan programlarda aynı anda **en fazla iki çalışma
hattı**. Ürün sahibinin 2026-08-08 tarihli kararıyla yürütme modeli **tek lider ajan +
onun açtığı alt ajanlar**dır (`.agents/AGENTS.md §1`); bir dalgada en fazla **3–4 alt
ajan**, hepsi liderin atadığı ayrık SAHİP yollarıyla. *PLAN 5 / v57'nin `progress.md`
içindeki A–D zincirleri iptal edilmiştir.* Aynı fiziksel dosyada iki aktif yazar, aynı
anda iki migration yazarı veya aynı anda iki tam Flutter kalite koşumu yine
yasaktır — kalite koşumunu **yalnız lider, dalga bitince, tek merkezden** yapar.
**Saat, Tema ve Başarım aynı anda açılamaz** — üçü de ortak
theme/navigation/profile/provider yüzeylerine dokunur, büyük çakışma yaratır.

### Program durumu — tarihsel özet

> **2026-09-11 düzeltmesi:** Aşağıdaki tablo ve §8.7/8.9/8.10, eski
> programların yazıldıkları tarihteki durumunu anlatır; güncel iş ataması veya
> migration talimatı değildir. Güncel yayın, ortam, açık işler ve kabul kuyruğu
> yalnız [progress.md](../progress.md) içindedir. Eski “planlandı”, “açık” ve
> “production HOLD” etiketleri oradaki güncel kanıtın yerine kullanılamaz.
> Çalışma sistemi, güvenlik ve kalite kuralları geçerliliğini korur.

| Program | Durum |
|---|---|
| Faz 0A/0B (gerçeklik + test/gözlemlenebilirlik) | ✅ Kapandı |
| V8 Güven Sürümü (A sayaç-tek-doğruluk / B senkron / C IA) | ✅ Yayımlandı (soak ürün kararıyla atlandı) |
| Saat ürünü (WP-58/59/60) | ✅ Tamamlandı |
| Tema Stüdyosu (WP-54/55) | ✅ Tamamlandı |
| Başarım & Sosyal Profil 3.0 (WP-56/57) | ✅ Tamamlandı → **iyileştirme WP-208–211 + WP-216–220** (güvenli claim rollout + tüm süre kaynakları eşit + ölü başarı fix) |
| Windows masaüstü (WP-27/52/53/28/70/71) | ✅ Masaüstü ürün temeli tamamlandı; **Store ürünleştirmesi WP-259–262 açık** |
| Global açık/özel gruplar (WP-92/93) | ✅ Tamamlandı |
| **Google Play production (WP-110–124)** | 🔴 **Açık — NO-GO** (bkz. §8.8) |
| Başarım+Görev+Grup PP (WP-208–220) | 🟡 Tarihsel uygulama kapandı; kalan kabul kanıtı `progress.md` içindeki WP-277'dir. Manuel/sayaç/native süre eşitliği ürün kanonudur; `0063` kabul edilmedi |
| **Kurtarma ve ortam izolasyonu (WP-225–232)** | 🟢 Baseline/izolasyon teslim edildi; `0066–0070` production'a terfi etti (etkin şema `0070`). **Production CLI migration-history zincir onarımı hâlâ açık** (etkin şema doğru ama history uzlaştırılmamış — `docs/recovery/PRODUCTION-BASELINE.md`) |
| **Post-v43 release + bildirim kurtarması (WP-269–285)** | ✅ **Kapandı (2026-07-24).** Stable **v45** yayında (etkin şema `0070`), beta-v4308 staging'de; sahip cihaz kabulünü verdi. Production deploy kapısı yeniden kilitli. Açık ops kabulü: WP-276 (hesap silme), WP-277 (matris). Ortam durum modeli: `progress.md` Proje Gerçekleri |
| **Global Timer + çoklu grup presence V3 (WP-336–346)** | 🟡 **Planlandı.** Delivery A/B mimari kararı kesin; Delivery C, WP-337 compatibility evidence gate sonrası uygulanır. İlk paralel dalga WP-328 + WP-337; migration hattı WP-329 → 336 → 338 → 341 → 344 seridir |
| **PLAN 5 / v57 ürün güveni (WP-429–467)** | 🟢 **Uygulamaya hazır.** Dört ayrık A–D zinciri, tek migration/sıcak-dosya/tam-test kilidi ve final staging-cihaz join kapısı `progress.md` içindedir. Production/stable ayrıca yeni somut sahip GO'su ister |

> Tamamlanmış programların ayrıntısı Git geçmişindedir; güncel iş talimatı değildir.

---

## 8.7 Proje Kurtarma ve Güvenli Teslim Programı (WP-225–232 · tarihsel plan)

Amaç production verisini koruyarak mevcut istemci/DB/migration drift'ini kaldırmak ve aynı sınıf hatanın tekrarını sistemsel olarak engellemektir.

| Faz | WP | Çıktı | Sert kapı |
|---|---|---|---|
| 0 — Freeze/kanıt | WP-225 | Canlı salt-okunur envanter, backup/recovery durumu, oturum/XP baseline | Production yazımı yok |
| 1 — CLI/baseline | WP-226 | Pinli CLI + local replay + manuel 0001–0062 geçmiş uzlaşması | Şema kanıtı olmadan `migration repair` yok |
| 2 — İzolasyon | WP-227 | Beta→staging, stable→production; ayrı kimlik/env; fail-closed | Beta production'a bağlanamaz |
| 3 — Otomasyon | WP-228 | Local/staging otomasyonu + production manual gate | Remote reset yok; secret sızıntısı yok |
| 4A — Sunucu onarımı | WP-229 | Güvenli ileri migration; tüm süre kaynakları eşit; reward zinciri canlı | Session/ledger/reward invariant kaybı 0 |
| 4B — İstemci onarımı | WP-230 | 6 kademe/20k ekonomi, tutarlı XP barı, verified metin temizliği, benzersiz build | Client/server tuple farkı 0 |
| 5 — İstatistik güveni | WP-231 | Açık takvim haftası + ayrı Son 7 Gün; toplam refresh ≤1 sn | Kişisel/grup aynı dönem sözleşmesi |
| 6 — Terfi | WP-232 | Staging migration+cihaz QA+≥3 gün soak; kontrollü production recovery release | Açık ürün sahibi GO |

Kilit ürün kararları:

- Manuel giriş, uygulama kronometresi, geri sayım, Pomodoro ve native/widget sayaç geçerli `study_sessions` olarak aynı istatistik/XP/başarım/grup akışına girer.
- Taç eşikleri `[0, 20k, 75k, 200k, 500k, 1M]`; istemci ve server tek fixture/sözleşmeyle doğrulanır.
- “Bu hafta” Pazartesi 00:00–şimdi takvim haftasıdır ve UI bunu açık yazar; kullanıcı beklentisi için ayrıca “Son 7 Gün” filtresi eklenir.
- Mevcut `0063` production'a uygulanmaz. WP-225 hiçbir remote'a uygulanmadığını kanıtlarsa yayımlanmamış dosya güvenle yeniden yazılabilir; herhangi bir remote'da uygulanmışsa dosya immutable kalır ve yeni ileri migration yazılır. Remote'a uygulanmış `0051–0062` dosyaları değiştirilmez.

---

## 8.8 Google Play Production Hazırlığı (WP-110–124 · AÇIK)

Amaç yalnız AAB üretmek değil; Play politikası, veri yaşam döngüsü, UGC güvenliği, Android platform uygunluğu, backend operasyonu ve gerçek cihaz kanıtlarıyla savunulabilir bir production GO kararı. Tekil WP kartları `progress.md`/arşivde; burada kanonik faz sırası:

| Dalga | WP | Çıktı | Kapı |
|---|---|---|---|
| 1 — Kanal/yasal | WP-110, WP-111 | Play/sideload izolasyonu; gizlilik/koşullar/topluluk kuralları + canlı URL | Play manifestinde installer/self-update yok; URL erişilebilir |
| 2 — Hesap yaşam döngüsü | WP-112 → 113 → 114 | Veri/retention sözleşmesi; idempotent hard-delete; app içi + web silme | WP-66 kararları; staging silme kanıtı |
| 3 — UGC güvenliği | WP-115 → 116; 117 | Raporla/engelle/koşul kabulü; moderasyon kuyruğu + audit | RLS/abuse testleri; uçtan uca kanıt |
| 4 — Android politikası | WP-118 | FGS, exact alarm, FSI, battery opt., exported component uygunluğu | API 33–36 davranış/fallback kanıtı |
| 5 — Beyan/store | WP-119 → 120 | Data Safety envanteri; listing/App Content/reviewer erişimi | Kod–beyan tutarlılığı; eksiksiz Console paketi |
| 6 — Production ops/build | WP-121, WP-122 | Migration/Edge/RLS deploy kapısı; API 36 imzalı AAB | Onaysız canlı mutasyon yok; versionCode > mevcut |
| 7 — Kalite/yayın | WP-123 → 124 | Gerçek cihaz, erişilebilirlik, pre-launch, internal/closed test, soak, staged rollout | Açık GO olmadan submission/rollout yok |

Zorunlu politika ilkeleri: uygulama içi **ve** web'den hesap silme (yalnız "devre dışı" değil) · Play artefaktı GitHub APK kurmaz, `REQUEST_INSTALL_PACKAGES` istemez · UGC yüzeyleri koşul kabulü + raporlama + engelleme + moderasyon olmadan çıkmaz · kısıtlı izinler gerçek cihazda fallback ile kanıtlanır · effective target API 36 (31 Ağustos 2026 takvimi; submit anında yeniden kontrol) · yeni kişisel hesapta closed-test (≥12 tester, 14 gün kesintisiz) kanıtlanır.

Canlı mağaza beyanı ve kapısı: `docs/play-store/DATA-SAFETY.md` ve `docs/play-store/PLAY-RELEASE-GATE.md`.

---

## 8.9 Post-v43 Release ve Bildirim Kurtarması (WP-269–274 · tarihsel plan)

- **Kanıtlı taban:** Stable `v43/fa771ce` production `0065`te korunur. Beta deney tabanı `beta-v4303/3bdf8bb`, staging `0068`dir; Android artefaktı yayımlanmış, Windows artefaktı eksiktir.
- **Eski işlerin sınıfı:** WP-265 rapordur. WP-266/267/268'in kod, local/staging ve beta yayın adımları büyük ölçüde yapılmıştır; gerçek cihaz kabulü, retry worker ve kabul edilmiş timer presentation kontratı olmadığı için “tamamlandı” değildir.
- **WP-269:** Database Gates'i yalnız DB işine indir; release preflight/finalization'ı ayır; production varsayılanını kapat; partial/complete artefakt gerçeğini tek manifestte göster.
- **WP-270:** Zamanlanmış retry worker, salt-okunur health, stuck lease/queue gözlemi ve kullanıcıya görünür self-test hata sınıfı.
- **WP-271:** WP-269/270 sonrası tek staging hesabı+tek Android cihazla en az 20 ölçümlü gerçek remote test; duplicate=0, p95≤10 sn, retry ve terminated-app kanıtı.
- **WP-272:** Kullanıcının kabul ettiği v43 custom timer panelini ana kontrat olarak sabitle; işlevsel fallback'i koru; promoted/Now Bar yolunu stable davranışı değiştirmeyen deney olarak ayır.
- **WP-273:** Windows timer testlerini deterministik yap ve Android+Windows artefaktları hazır olmadan release'i complete sayma.
- **WP-274:** Tools Saat/Kronometre/Dünya erişimi için ürün kararı; öneri v43 girişlerini geri getirmektir.
- **Seri/paralel sıra:** WP-269 ve WP-270 paralel olabilir; WP-272 ayrı native lane olabilir fakat toplam iki lane sınırı korunur. WP-271, WP-269+270 sonrası; WP-273, WP-269 sonrası başlar.
- **Release kapısı:** Gerçek FCM, retry, timer action, Samsung cihaz kabulü, Windows artefaktı ve beta soak olmadan stable çıkmaz. Production migration/Edge/release ayrıca backup+dry-run ve somut kullanıcı GO ister.
- **Kanonik güncel durum:** `progress.md` Proje Gerçekleri ve QA kuyruğu.

## 8.10 Global Timer, Çoklu Grup Presence ve Çoklu Cihaz V3 (WP-336–346 · tarihsel plan)

- **Ürün semantiği:** Aktif çalışma bütün aktif grup üyeliklerinde görünür. Primary grup yalnız görev/hedef/grup progression attribution'ını belirler; direct grup bildirimleri ve timer-sync sinyalleri primary ile filtrelenmez.
- **Otorite modeli:** Yerel native timer anında ve çevrimdışı çalışmaya devam eder. Sunucu hesap-geneli uzlaştırma otoritesidir; run-başına `run_revision` ile kullanıcı-geneli `state_version` ayrı tutulur.
- **Uyumluluk:** Mevcut notification/widget/PendingIntent görünümü, normal local start/stop sırası ve `ACTION_STOP_SILENT` korunur. Legacy `LiveStudyRun/LiveRunStatus` V2 terminal statülerini parse etmez; ayrı DTO/RPC kullanılır.
- **Veri bütünlüğü:** Legacy ve V2 study run'ları aynı advisory lock ve birleşik tek-aktif-run invariant'ını paylaşır. Komut idempotency'si hesap kapsamındadır; session attribution presence projection'ından türetilmez.
- **Rollout:** Additive migration → dual/shadow write → divergence telemetry → foreground mirror → timer-sync signal → iki cihaz/staging/rollback provası. WP-346 kapısı geçmeden varsayılan açılmaz.
- **Kapsam dışı:** Server session finalizer, gün-sınırı algoritmasının yeniden yazılması, geçmiş session'ların eksiksiz retro-attribution'ı ve mutable Pomodoro phase ledger.
- **Kanonik ayrıntı:** `docs/GLOBAL-TIMER-PRESENCE-MULTI-DEVICE-ARCHITECTURE-PLAN.md`; yürütme kartları ve sahip sınırları `progress.md`.

## 9. Cihaz QA Matrisi ve Test Senaryoları (CANLI)

Zorunlu senaryolar (her kalite kapısında koşulur): cold start · force stop · telefon kilidi · yeniden başlatma · internet kaybı · aynı hesap iki cihazda · saat dilimi/gün değişimi · uygulama güncellemesi · batarya optimizasyonu · Samsung One UI + Pixel davranışı · 23:59–00:01 gün sınırı · reboot sonrası alarm/timer recovery · widget/bildirim cold-start. Tek sayfa matris: `docs/qa/DEVICE-QA-MATRIX.md`.

---

## 11. Karar başlıkları — tarihsel kontrol listesi

> Tamamlanan büyük programlara ait eski kararlar (sürüm çerçevesi, Faz 0 başlangıç, native onayı, istatistik sırası, tema derinliği, Saat kapsamı, sosyal profil gizliliği) **çözüldü ve uygulandı** → tarihsel detay arşivde. Aşağıdakiler o tarihteki karar başlıklarıdır; otomatik olarak güncel açık iş sayılmaz.
> Güncel adaylar [backlog.md](../backlog.md), aktif iş ve kabul [progress.md](../progress.md) içindedir.
> Yeni bir işlem öncesi ilgili karar belgesi ve son kanıt okunur:

1. **Hesap silme/retention:** geri alma süresi, kullanıcı export'u, mesaj silme/anonimleşme, admin audit saklama (WP-113 canlı ops önkoşulu).
2. **Play yasal kimliği:** Privacy/Terms domaini, destek e-postası, veri sorumlusu/işletme adı.
3. **Hedef kitle:** 13+/16+ ve çocuklara yönelik mi (rating/reklam/veri beyanını değiştirir).
4. **Alarm politikası:** exact alarm temel işlev mi, yoksa güvenli inexact fallback mi.
5. **Play geliştirici hesabı:** kişisel/organizasyon türü + açılış tarihi (12 tester/14 gün kapısı).
6. **Aylık rapor (WP-69):** DNS + Resend API key ile canlıya alınacak mı.
7. **Yeni grafik türleri (WP-67):** brief hazır; implementasyon onayı.
8. **Windows dağıtım kanalı (çözüldü):** Stable = Microsoft Store MSIX; GitHub Releases = beta/QA. Public Store yayını, Private Audience pilotu ve açık kullanıcı GO sonrası yapılır.

---

## 13. Kaynaklar

- Android bildirimleri — https://developer.android.com/develop/ui/compose/notifications
- Android Live Updates — https://developer.android.com/develop/ui/views/notifications/live-update
- Android foreground services — https://developer.android.com/develop/background-work/services/fgs
- Firebase Cloud Messaging (Flutter) — https://firebase.google.com/docs/cloud-messaging/flutter/receive-messages
- Firebase FCM HTTP v1 — https://firebase.google.com/docs/cloud-messaging/send/v1-api
- Supabase Database Webhooks — https://supabase.com/docs/guides/database/webhooks
- Widget güncelleme kuralları — https://developer.android.com/develop/ui/views/appwidgets/advanced
- Android widget quality — https://developer.android.com/docs/quality-guidelines/widget-quality
- Android Dynamic Color — https://developer.android.com/develop/ui/views/theming/dynamic-colors
- flutter_foreground_task — https://pub.dev/packages/flutter_foreground_task
- flutter_local_notifications (chronometer) — https://pub.dev/packages/flutter_local_notifications
- Flutter Windows deployment — https://docs.flutter.dev/deployment/windows
- MSIX signing — https://learn.microsoft.com/en-us/windows/msix/package/sign-msix-package-guide
