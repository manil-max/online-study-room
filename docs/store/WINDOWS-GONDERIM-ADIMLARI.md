# Microsoft Store — yeniden gönderim adımları (v92)

> **Durum (2026-12-20):** Store kimliği `9PCS5SRM93CX`, rezerve ad `Focus Camp`.
> İlk gönderim 2026-09-18'de **yalnız** 10.1.1.11 (kutucuk logosu) yüzünden
> reddedildi; logo düzeltildi ve v92 paketinde doğrulandı. Bu belge, aynı ürüne
> **elle** yeniden gönderimin Partner Center tıklama sırasıdır.
>
> - Paket ve teknik durum: `docs/WINDOWS-STORE-YOLU.md` → "Güncel durum".
> - Yapıştırılacak metinler: `docs/store/MICROSOFT-STORE-LISTING.md` (§ numaraları aşağıda).
> - API ile yükleme (`msstore-upload.yml`) **kapalı**: `MS_STORE_*` secret'ları yok ve
>   API yayınlanmış bir gönderim olmadan çalışmıyor. Bu yüzden her şey tarayıcıdan.

**İşaretler:** 🤖 **İşçi yapabilir** (tarayıcıda oturum açıkken, para/kimlik
gerektirmeyen tıklama ve yapıştırma) · 👤 **Yalnız kullanıcı** (giriş, CAPTCHA,
SMS/2FA, kimlik doğrulama, para, ya da sahip kararı/sahibe ait bilgi).

---

## 0. Gönderimden önce — elde olması gerekenler

| # | Şey | Kim | Durum |
|---|---|---|---|
| 0.1 | v92 MSIX: `odak-kampi-windows-stable-store.msix`, sha256 `58bb51f2afb7e4e19261099f1b107e227f956f0010dc2660deffcb68a04786c1` | 🤖 | Release Orchestrator koşusu [47670984475](https://github.com/manil-max/online-study-room/actions/runs/47670984475) → artefakt `windows-store-package`. **Son indirme: 2027-03-06 16:06 UTC.** İndirdikten sonra sha256'yı karşılaştır |
| 0.2 | En az 1, tercihen 4 masaüstü ekran görüntüsü (PNG, ≥1366×768) | 👤 | ❌ Depoda yok — Windows'ta çekilmesi gerek (`MICROSOFT-STORE-LISTING.md` §15) |
| 0.3 | İnceleme test hesabı (bir gruba üye, grupta birkaç mesaj olsun) | 👤 | ❌ Sahip açar. Parola **hiçbir belgeye/commit'e yazılmaz** |
| 0.4 | Destek e-postası kararı | 👤 | ⚠️ Gizlilik politikası §1'deki adres mi, ayrı adres mi — sahip seçer |

## 1. Giriş

| Adım | Kim |
|---|---|
| <https://partner.microsoft.com/dashboard> → Microsoft hesabıyla giriş (parola, 2FA/SMS, olası CAPTCHA) | 👤 |
| Apps and games → **Focus Camp** (`9PCS5SRM93CX`) ürününü aç | 🤖 |

## 2. Gönderimi aç

| Adım | Kim |
|---|---|
| Ürün özetinde reddedilmiş gönderimi gör. Ret raporunda 10.1.1.11 dışında madde olmadığını bir kez daha oku | 🤖 |
| **Update** / **Start update** ile yeni bir gönderim aç (reddedilen gönderim taslak olarak açık duruyorsa onu düzenle). Düğmenin tam adı **Partner Center'dan kontrol et** | 🤖 |

## 3. Packages

| Adım | Kim |
|---|---|
| **Packages** → eski (reddedilen) paket listedeyse kaldır | 🤖 |
| `odak-kampi-windows-stable-store.msix` (v92, `1.0.92.0`) dosyasını sürükle-bırak | 🤖 |
| Doğrulama yeşil olmalı. Beklenen: Identity `MuhlisAnlZKAN.FocusCamp`, Publisher `CN=AA270E61-…`, x64, Windows 10 1809+. Ad/yayıncı hatası çıkarsa **dur** ve raporla — paket yeniden üretilmeden düzelmez | 🤖 |
| Device family: yalnız **Windows 10/11 Desktop** işaretli kalsın | 🤖 |
| **Save** | 🤖 |

## 4. Pricing and availability

| Adım | Kim |
|---|---|
| Markets: **tüm pazarlar** (varsayılan). Kısıtlama istenirse sahip kararı | 🤖 (varsayılanla) / 👤 (değişiklik) |
| Visibility: **Public** | 🤖 |
| Price: **Free**. Ücretsiz deneme yok, uygulama içi satış yok | 🤖 |
| Ücretli fiyat ya da ödeme/vergi profili **istenirse durdur** — bu ürün ücretsiz; para içeren her ekran | 👤 |
| Schedule: "as soon as possible" (sertifikasyon biter bitmez yayın) — farklı tarih sahip kararı | 🤖 |
| **Save** | 🤖 |

## 5. Properties

| Adım | Kim |
|---|---|
| Category: **Productivity** (yedek: Education → Study aids) — `LISTING` §7 | 🤖 |
| Privacy policy URL: `https://manil-max.github.io/online-study-room/legal/privacy-en.html` — `LISTING` §10 | 🤖 |
| Website: `https://manil-max.github.io/online-study-room` | 🤖 |
| **Support contact info** (e-posta) | 👤 — adres sahip kararı, belgeye yazılmaz |
| Product declarations — `LISTING` §13 (ör. "kullanıcılar birbiriyle iletişim kurabilir" → **Evet**) | 🤖 |
| System requirements: boş bırak — `LISTING` §11 | 🤖 |
| **Save** | 🤖 |

## 6. Age ratings (IARC)

Anket daha önce doldurulduysa sertifika görünür; v92'de etkileşim özellikleri
genişlediği için (30 kişilik gruplar, açık gruplar, sohbet) **cevapları gözden
geçir**, gerekiyorsa yeniden doldur.

| Adım | Kim |
|---|---|
| IARC'nin istediği iletişim e-postası alanı | 👤 |
| Kategori: uygulama (oyun değil) — tam seçenek adını **Partner Center'dan kontrol et** | 🤖 |
| Aşağıdaki cevaplar (ayrıntı ve kanıt: `LISTING` §12) | 🤖 (sahip son bakışla onaylar) |
| Sonuç sertifikasını kaydet | 🤖 |

**Önerilen cevaplar — koddaki gerçek özelliklere göre:**

| Soru | Cevap | Dayanak |
|---|---|---|
| Şiddet, cinsellik/çıplaklık, korku, ayrımcılık | **Hayır** | Uygulama bir çalışma sayacı; böyle içerik yok |
| Uygulamanın kendi içeriğinde küfür | **Hayır** | Kullanıcı yazdıkları ayrı soruda beyan edilir |
| Uyuşturucu/alkol/tütün | **Hayır** | Yok |
| Kumar / şans / ganimet kutusu / sanal para | **Hayır** | XP ve başarımlar satın alınmaz, rastgele ödül yok |
| Kullanıcılar birbiriyle etkileşebilir / içerik paylaşabilir mi | 🔴 **EVET** | Grup sohbeti (`supabase/migrations/0015_class_chat.sql`), dürtme bildirimi, canlı çalışma durumu |
| Etkileşim türü | **Metin + kullanıcının yüklediği görsel** (profil ve grup fotoğrafı, diğer üyelere görünür). Sesli/görüntülü yok | Sohbet metni; görsel yükleme `supabase_auth_repository.dart` (`avatars` kovası), grup fotoğrafı `class_detail_screen.dart` (`_GroupAvatarEditor`). Anket "görsel paylaşımı" ayrıca soruyorsa **Evet** |
| Tanımadığı kişilerle karşılaşma | **Evet** | Herkese açık grup keşfi (`0032_public_group_discovery.sql`) |
| Bildirme / engelleme / moderasyon | **Evet** | `report_ugc`, `block_user`, moderasyon kuyruğu (`0038_ugc_moderation.sql`), topluluk kuralları. Windows'ta her mesajın yanındaki ⋮ düğmesi (`class_chat_card.dart`) |
| Konum paylaşımı | **Hayır** | Konum API'si yok |
| Kişisel bilginin başka kullanıcılara/üçüncü taraflara açılması | Üçüncü taraflara satış/reklam **yok**. Ama diğer kullanıcılar görünen adı, profil fotoğrafını, çalışma durumunu ve sohbet mesajlarını görür; profil fotoğrafı herkese açık bağlantıyla sunulur. Soru kullanıcılar arası görünürlüğü de kapsıyorsa **Evet** de ("Shares Info" etiketi doğru sonuçtur). `LISTING` §12.2 ile aynı cevap verilmeli | Gizlilik politikası §4–§5 |
| Kısıtsız web erişimi (uygulama içi tarayıcı) | **Hayır** | Uygulama içi tarayıcı yok; Windows'ta dış tarayıcı yalnız Google girişi için açılır |
| Uygulama içi satın alma / dijital ürün | **Hayır** | `in_app_purchase` bağımlılığı yok |
| Reklam | **Hayır** | Reklam SDK'sı yok |
| Hedef kitle | **13+**, genel kitle; çocuklara yönelik **değil** (Partner Center'da "under 13" bildirimi yapılmaz) | E-postayla kayıtta 13 yaş beyanı kutusu (`auth_screen.dart` `_ageDeclared`). ⚠️ Google ile ilk girişte bu kutu **sorulmuyor** (`_continueWithGoogle`), yani beyan her yolda alınmıyor |

Beklenen sonuç: düşük yaş derecesi + "Users Interact" (ve olası "Shares Info")
etiketi. Bu doğrudur, düzeltmeye çalışma. Kesin derece IARC'ye kalır.

## 7. Store listings

Her dil için ayrı listing (`Turkish (Turkey)` ve `English (United States)`).

| Adım | Kim |
|---|---|
| Product name: rezerve addan seç — kesin olan `Focus Camp`. `Odak Kampı` rezerve mi **Partner Center'dan kontrol et** (`LISTING` §0) | 🤖 |
| Description — `LISTING` §3 (TR / EN) | 🤖 |
| What's new in this version — `LISTING` §4 | 🤖 |
| Product features — `LISTING` §5 | 🤖 |
| Short description — `LISTING` §2 | 🤖 |
| Search terms — `LISTING` §6 | 🤖 |
| Copyright — `LISTING` §8 (ad seçimi sahip kararı) | 🤖 / 👤 |
| Additional license terms — `LISTING` §9 | 🤖 |
| **Screenshots** (Desktop): sahibin çektiği PNG'ler, her dile kendi dilindeki kareler | 👤 kareleri sağlar · 🤖 yükler |
| Store logos (isteğe bağlı; gerekiyorsa `app/windows/runner/resources/store_logo.png`) | 🤖 |
| **Save** (her dil için) | 🤖 |

## 8. Submission options — Notes for certification

| Adım | Kim |
|---|---|
| `LISTING` §14'teki İngilizce metni yapıştır | 🤖 |
| Test hesabının **e-posta ve parolasını** metindeki `...` yerlerine yaz | 👤 |
| Publishing hold options: "Publish as soon as it passes certification" (varsayılan) | 🤖 |
| **Save** | 🤖 |

## 9. Gönder

| Adım | Kim |
|---|---|
| Gönderim özetinde her bölüm "Complete" mu bak | 🤖 |
| **Submit to the Store** | 👤 — son onay sahipte (gönderim dışa dönük, geri alınamaz) |
| Sertifikasyonu izle (genelde saatler–birkaç gün). Ret gelirse raporu olduğu gibi kopyala, tahminle düzeltme | 🤖 |

## 10. Yayından sonra

- İlk gönderim yayınlanınca API yolu açılır: `MS_STORE_TENANT_ID` /
  `MS_STORE_CLIENT_ID` / `MS_STORE_CLIENT_SECRET` üretimi
  (`docs/WINDOWS-STORE-YOLU.md` → "Sahibin yapacağı tek şey") 👤 — Entra yöneticisi
  yetkisi ve gizli anahtar gerektirir.
- Manifestteki `Description` hâlâ `A new Flutter project.` (`app/pubspec.yaml`).
  Mağaza sayfasında görünmez, engel değil; sonraki sürümde ayrı WP ile düzeltilmeli.

## Bilinmeyenler — Partner Center'dan kontrol et

- Reddedilen gönderimin taslak mı durduğu, yoksa yeni "Update" mi gerektiği.
- `Odak Kampı` adının rezerve olup olmadığı.
- Daha önce doldurulmuş IARC sertifikasının hâlâ geçerli görünüp görünmediği.
- Listing'de "Store logos" alanının zorunlu olup olmadığı.
- Önceki gönderimin paket sürümü (v92 = `1.0.92.0` ondan büyük olmalı; 2026-09 paketi daha küçük bir sürüm olmalı ama depodan kesin değil).
