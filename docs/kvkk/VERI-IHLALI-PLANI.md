# Veri İhlali Planı

Kişisel veri yetkisiz ele geçirildiyse Kurul'a **öğrenildiği andan itibaren en geç 72 saat içinde** bildirilir, etkilenen kişilere de makul en kısa sürede haber verilir (KVKK m.12/5, Kurul'un 2019/10 sayılı kararı). Süre, incelemenin bitmesini beklemez.

## İlk 1 saat: durdur

1. Saati not et. 72 saat bu andan başlar.
2. Sızıntıyı kapat: ilgili anahtarı döndür (`service_role`, Supabase anahtarları, FCM, Resend), açık uç noktayı kapat, gerekirse uygulamayı bakım moduna al.
3. Kanıtı silme: Supabase kayıtlarını, GitHub Actions kayıtlarını ve ekran görüntülerini güvenli yere kopyala.

## İlk 24 saat: anla

- Hangi veri? (e-posta, mesaj, oturum, dosya)
- Kaç kişi? 18 yaşından küçükler var mı?
- Ne zaman başladı, ne zaman fark edildi?
- Sebep ne, hâlâ sürüyor mu?
- Kişiler için olası sonuç ne?

## 72 saate kadar: bildir

1. Avukatı ara.
2. Kurum'un sitesindeki Veri İhlali Bildirim Formu ile bildir. Bilgi eksikse de süresinde bildir, eksikleri sonra tamamla. Gecikirse gerekçesini yaz.
3. Etkilenen kullanıcılara e-posta ve uygulama içi duyuru: ne oldu, hangi veri, ne yapmalı, nasıl ulaşılır.
4. Sağlayıcıdan kaynaklıysa sağlayıcıdan yazılı bilgi iste.

## Sonrası

- Bu dosyanın altındaki kayıt tablosuna işle. Tüm ihlaller, bildirim gerekmese bile kaydedilir.
- Sebebi kapatan düzeltmeyi test ile birlikte yap.

## İhlal kaydı

| Tarih | Ne oldu | Etkilenen | Kurul bildirimi | Kişi bildirimi | Alınan önlem |
|---|---|---|---|---|---|
| — | Kayıt yok | — | — | — | — |
