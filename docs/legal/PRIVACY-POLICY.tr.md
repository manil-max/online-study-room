# Kişisel Verilerin Korunması Aydınlatma Metni ve Gizlilik Politikası — Odak Kampı

**Sürüm:** 2026-12-21 · **Uygulama:** Odak Kampı / Focus Camp (`com.manilmax.online_study_room`)

Bu metin, 6698 sayılı Kişisel Verilerin Korunması Kanunu (KVKK) madde 10 uyarınca hazırlanmıştır.

## 1. Veri sorumlusu

- **Veri sorumlusu:** Muhlis Anıl Özkan
- **E-posta:** anilozkan764@gmail.com
- **Başvuru:** yukarıdaki e-posta adresine (bkz. Bölüm 9)

## 2. İşlenen veriler, amaçlar ve hukuki sebepler

| Veri | Örnek | Amaç | Hukuki sebep (KVKK m.5) |
|---|---|---|---|
| Hesap | e-posta, Google/Apple giriş kimliği, kayıt tarihi, son giriş | Hesap açmak, giriş, hesap güvenliği | Sözleşmenin kurulması ve ifası (m.5/2-c) |
| Profil | görünen ad, avatar, kamp hayvanı | Profili grup üyelerine göstermek | Sözleşmenin ifası (m.5/2-c) |
| Çalışma | oturum süreleri, ders, hedef, seri, XP, başarım | Sayaç, istatistik, sıralama | Sözleşmenin ifası (m.5/2-c) |
| Sosyal | grup üyeliği, anlık çalışma durumu, sohbet, dürtme | Birlikte çalışma | Sözleşmenin ifası (m.5/2-c) |
| Destek | geri bildirim, destek mesajları, ekler | Talepleri yanıtlamak | Sözleşmenin ifası (m.5/2-c), meşru menfaat (m.5/2-f) |
| Güvenlik | şikâyet, engelleme, yaptırım ve itiraz kayıtları, şikâyet edilen içeriğin kopyası, kullanıcı şikâyet oranları | Kötüye kullanımı önlemek, kullanıcıları korumak | Meşru menfaat (m.5/2-f), hakkın korunması (m.5/2-e) |
| Cihaz | kurulum kimliği, bildirim jetonu (FCM), platform, uygulama sürümü, dil, saat dilimi | Bildirimleri doğru cihaza ulaştırmak | Sözleşmenin ifası (m.5/2-c) |
| Yerel kayıtlar | tercihler, çevrimdışı kuyruk, sayaç tanı kaydı (cihazda kalır) | Uygulamanın çevrimdışı çalışması | Sözleşmenin ifası (m.5/2-c) |
| Aylık rapor (isteğe bağlı, kapalı başlar) | e-posta, aylık çalışma özeti | Aylık özet göndermek | Açık rıza (m.5/1). Ayarlardan her an kapatılabilir |
| Tanı verisi (isteğe bağlı, kapalı başlar) | çökme türü, sayısal senkron olayları, cihaz ve işletim sistemi bilgisi | Hataları bulup düzeltmek | Açık rıza (m.5/1). Gizlilik ve yasal ekranından her an kapatılabilir |

Reklam kimliği, konum, rehber, takvim ve mikrofon verisi işlenmez. Uygulamada reklam yoktur ve veri satılmaz.

## 3. Toplama yöntemi

Veriler; kayıt formu, Google veya Apple girişi ve uygulamayı kullanırken otomatik yollarla, elektronik ortamda toplanır.

## 4. Kimlerin görebildiği

- **Grup üyeleri:** görünen ad, avatar, çalışma durumu, çalışma özeti, sıralama ve grup mesajları. E-posta adresin diğer üyelere gösterilmez.
- **Avatar:** Profil fotoğrafı herkese açık bir bağlantıyla sunulur. Bağlantıyı bilen biri uygulama dışında da açabilir.
- **Yöneticiler:** destek ve moderasyon için hesap bilgisi, kullanım özeti, şikâyet geçmişi ve oranları. Mesajlar, şikâyetleri incelemek amacıyla yöneticiler tarafından okunabilir.

## 5. Yurt dışına aktarım ve hizmet sağlayıcılar

Hizmet, Türkiye dışında yerleşik sağlayıcılarla yürütülür. Bu nedenle veriler aşağıdaki alıcılara ve amaçlarla yurt dışına aktarılır (KVKK m.9):

| Alıcı | Amaç | Aktarılan veri |
|---|---|---|
| Supabase | Giriş, veritabanı, dosya depolama, sunucu işlemleri | Bu metindeki sunucu verilerinin tümü |
| Google (Firebase Cloud Messaging) | Android, iOS ve web'de bildirim iletmek. Windows sürümü kullanmaz | Bildirim jetonu, bildirim içeriği (dürtme mesajı dahil) |
| Google / Apple | Yalnız bu yolu seçersen hesapla giriş | Sağlayıcının ilettiği e-posta ve kimlik |
| Resend | Yalnız aylık raporu açarsan e-posta göndermek | E-posta adresi, rapor özeti |
| Sentry | Yalnız tanı verisini açarsan hata izleme | Bölüm 2'deki tanı verisi |
| GitHub | Yalnız Google Play, App Store ve Microsoft Store dışı sürümlerde güncelleme indirmek | İndirme isteğinin teknik bilgileri |

Ayrıca hukuken zorunlu olduğunda yetkili kamu kurum ve kuruluşlarına aktarım yapılabilir.

## 6. Saklama süreleri

| Veri | Süre |
|---|---|
| Hesap, profil, çalışma ve sosyal veriler | Hesap açık olduğu sürece. Silme isteğinden sonra 14 gün geri alma süresi, ardından silinir |
| Grup mesajları | Hesabın veya grup silinene kadar. Tek tek silinmesini başvuruyla isteyebilirsin |
| Destek kayıtları ve ekleri | Kayıt kapandıktan 90 gün sonra silinir. Bir şikâyete bağlı destek kayıtları şikâyet kaydıyla birlikte tutulur |
| Şikâyet edilen içeriğin kopyası | Kural olarak 365 gün sonra içerik temizlenir; itiraz edilirse itirazdan sonra en az 180 gün daha tutulur. Şikâyet edilen hesabın kimliği şikâyet kaydında kalır |
| Moderasyon ve denetim kayıtları | Hesap silinince ham kimlik çıkarılır, takma kimlikle olası uyuşmazlıklar için gerekli süre kadar tutulur. Moderasyon nedeniyle değiştirilen eski görünen ad bu kayıtta kalır. Yönetim denetim kayıtları en fazla 2 yıl |
| Bildirim ve e-posta gönderim kayıtları | Gönderimi tamamlananlar 90 gün |
| Cihaz bazında günlük kullanım sayaçları (platform, sürüm, başlatma sayıları) | 30 gün |
| Bildirim jetonu | 45 gün kullanılmazsa kapatılır, 90 gün sonra silinir |

Ayrıntı: Veri Saklama Takvimi ve Hesap ve Veri Silme sayfaları.

## 7. Yaş ve çocuklar

Uygulama 13 yaşından küçükler için değildir. E-postayla kayıtta 13 yaşını doldurduğun beyanı alınır; Google veya Apple ile girişte de 13 yaş şartı geçerlidir. 13 yaşından küçük birine ait olduğunu öğrendiğimiz hesap silinir. 18 yaşından küçüksen bu metni velinle birlikte oku. Veliler bize yazarak çocuklarının hesabıyla ilgili talepte bulunabilir.

## 8. Haklarınız (KVKK m.11)

Veri sorumlusuna başvurarak şunları yapabilirsin:

- Kişisel verilerinin işlenip işlenmediğini öğrenmek ve işlenmişse bilgi istemek
- İşlenme amacını ve amacına uygun kullanılıp kullanılmadığını öğrenmek
- Yurt içinde veya yurt dışında aktarıldığı üçüncü kişileri bilmek
- Eksik veya yanlış işlenmişse düzeltilmesini istemek
- Kanundaki şartlar çerçevesinde silinmesini veya yok edilmesini istemek
- Düzeltme ve silme işlemlerinin aktarılan üçüncü kişilere bildirilmesini istemek
- Münhasıran otomatik analiz sonucu aleyhine çıkan bir sonuca itiraz etmek
- Kanuna aykırı işleme nedeniyle zarara uğradıysan zararın giderilmesini istemek

## 9. Nasıl başvurulur

Başvurunu yukarıdaki e-posta adresine iletebilirsin. Adını soyadını, hesabının e-posta adresini ve talebini yaz. Kimliğini doğrulamak için hesabındaki e-posta adresinden yazmanı isteyebiliriz. Başvurular en geç 30 gün içinde ve kural olarak ücretsiz yanıtlanır. Başvurun reddedilir, yanıt yetersiz bulunur veya süresinde yanıtlanmazsa Kişisel Verileri Koruma Kurulu'na şikâyette bulunabilirsin (m.14).

Uygulama içinden de yapabileceklerin: Ayarlar'dan verilerini dışa aktarma, hesabını silme, aylık raporu ve tanı verisini kapatma.

## 10. AB, AEA ve Birleşik Krallık'taki kullanıcılar için (GDPR)

AB, AEA veya Birleşik Krallık'taysan verilerin, Bölüm 2'deki KVKK sebeplerinin GDPR m.6 karşılıklarına dayanılarak işlenir: sözleşme (m.6/1-b), meşru menfaat (m.6/1-f), açık rıza (m.6/1-a) ve hukuki yükümlülük (m.6/1-c).

Erişim, düzeltme, silme, işlemeyi kısıtlama, veri taşınabilirliği, itiraz ve rızanı geri alma haklarına sahipsin. Bu hakları Bölüm 9'daki yolla ve uygulama içinden verilerini dışa aktararak veya hesabını silerek kullanabilirsin.

Ayrıca bulunduğun ülkedeki veri koruma denetim makamına şikâyette bulunabilirsin.

## 11. Değişiklikler

Metin değiştiğinde sürüm tarihi güncellenir ve yeni sürüm uygulamanın Gizlilik ve yasal ekranında gösterilir.
