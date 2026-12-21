# Veri Saklama Takvimi — Odak Kampı

**Sürüm:** 2026-12-21

| Veri | Saklama süresi | Süre sonunda |
|---|---|---|
| Hesap (giriş bilgisi + profil) | Hesap açık olduğu sürece, silme isteğinden sonra 14 gün | Silinir |
| Çalışma oturumları, XP, başarımlar | Hesapla birlikte | Silinir |
| Grup üyeliği | Hesapla birlikte | Silinir |
| Grup mesajları | Hesap veya grup silinene kadar | Silinir |
| Avatar ve kullanıcı dosyaları | Hesapla birlikte | Dosya silinir |
| Destek kayıtları ve ekleri | Kapandıktan sonra 90 gün, en geç hesapla birlikte. Şikâyete bağlı destek kayıtları şikâyet kaydıyla birlikte tutulur | Silinir |
| Şikâyet edilen içeriğin kopyası | Kural olarak 365 gün; itiraz edilirse itirazdan sonra en az 180 gün (açık itiraz varsa itiraz bitene kadar) | İçerik temizlenir; şikâyet edilen hesabın kimliği kayıtta kalır |
| Moderasyon denetim kayıtları | Olası uyuşmazlıklar için gerekli süre kadar | Hesap silinince takma kimlikle kalır; moderasyonla değiştirilen eski görünen ad kayıtta kalır |
| Yönetim denetim kayıtları | En fazla 2 yıl | Silinir. Hesap silinince e-posta ve ham kimlik en geç 1 gün içinde çıkarılır |
| Sayaç komut kayıtları (başlat/durdur tekrar koruması) | 30 gün | Silinir |
| Bildirim gönderim kayıtları | Gönderimi tamamlananlar 90 gün | Silinir |
| E-posta gönderim kayıtları | Gönderimi tamamlananlar 90 gün | Silinir |
| Cihaz bazında günlük kullanım sayaçları (platform, sürüm, başlatma sayıları) | 30 gün | Silinir |
| Dürtmeler, çalışma durumu ve hedef olayları (uygulama açılışı dahil), grup tercih geçmişi | Hesapla birlikte | Silinir |
| Bildirim jetonu | 45 gün kullanılmazsa kapatılır, 90 gün sonra silinir | Silinir |
| Aylık e-posta tercihi | Hesapla birlikte; silme isteğinde hemen kapanır | Silinir |
| Tanı verisi (Sentry) | Yalnız açıksa ve sürümde tanı servisi tanımlıysa gönderilir (Windows Microsoft Store sürümünde tanımlı değil); sağlayıcının saklama süresi kadar | Sağlayıcıda silinir |
| Cihazdaki kayıtlar | Çıkış yapılana veya uygulama kaldırılana kadar | Cihazdan silinir |
| Sağlayıcı yedekleri | Yedek döngüsü boyunca | Döngü dolunca silinir |
| Hesap silme kaydı (kullanıcı kimliğinin özeti olan takma kimlik, sonuç) | Süresiz | Silinmez; ham kimlik içermez |

Sunucu temizliği günlük olarak otomatik çalışır.
