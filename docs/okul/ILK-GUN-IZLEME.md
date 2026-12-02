# İlk Okul Günü — İzleme Listesi

> Odak Kampı ücretsiz Supabase planında çalışıyor. Bu sayfa, okulda ilk toplu
> kullanım günü sunucunun sınırlara yaklaşıp yaklaşmadığını görmek içindir.
> Proje: **online-study-room** (production). Panel: supabase.com → proje.

## Ne zaman bakılır

1. Dersten **önce** bir kez (her şey sıfıra yakın olmalı).
2. **Ders arası / ortak açılıştan 5 dakika sonra** (en yoğun an).
3. Gün sonunda bir kez (günlük toplam).

## Nereye bakılır ve eşikler

| Ne | Panelde yeri | Ücretsiz sınır | Rahat | Dikkat | Sorun |
|---|---|---|---|---|---|
| Aynı anda açık uygulama | Reports → Realtime → **Peak connections** | 200 | < 120 | 120–180 | > 180 |
| Saniyelik canlı mesaj | Reports → Realtime → **Messages** (saniye başı) | 100 / sn | < 50 | 50–90 | > 90 |
| Aylık canlı mesaj | Organization → Usage → **Realtime Messages** | 2.000.000 / ay | < %50 | %50–80 | > %80 |
| Şifre sıfırlama postası | Authentication → Logs (ve Gmail “Gönderilenler”) | 60 / saat | < 30 | 30–50 | > 50 |
| Veritabanı boyutu | Organization → Usage → **Database size** | 500 MB | < 300 MB | 300–400 | > 400 |
| Giriş hız sınırı (okul Wi-Fi) | Authentication → **Rate Limits** | Okul ayarı: giriş/kayıt 300, yenileme 900 (5 dk’da) | — | — | 30/150 görünüyorsa okul ayarı uygulanmamış |

Beklenen (hesap, ölçüm değil): 150 öğrenci, 30’luk gruplar, herkes çalışırken
~20–25 mesaj/sn. Herkes **aynı anda** “başlat”a basarsa birkaç saniyelik tepe
100’ü geçebilir; bu normaldir, kalıcı değildir.

## Aşılırsa ne olur, ne yapılır

**200 bağlantı aşıldı**
- Ne olur: Sonradan açanlar uygulamayı kullanır, süre kaydedilir; yalnız
  “kim çalışıyor” canlı güncellenmez, 30 sn’de bir yenilenir.
- Ne yapılır: Kullanmayan cihazlarda uygulamayı kapattırın (öğretmen
  bilgisayarı, yedek telefon). Kalıcıysa: Pro plan (ayda 25 $, 500 bağlantı)
  ya da sunucu bölme (`docs/SUNUCU-BOLME-PLANI.md`).

**Saniyelik mesaj tepesi 100’ü geçti**
- Ne olur: Canlı durum 30–60 sn gecikir, sonra kendiliğinden düzelir.
  Çalışma süresi kaybolmaz.
- Ne yapılır: Tek seferlikse hiçbir şey. Her ders arası tekrarlıyorsa
  grupların aynı anda başlatmamasını isteyin (1–2 dk arayla) ve geliştiriciye haber verin.

**Aylık mesaj %80’i geçti**
- Ne olur: Kota dolarsa Supabase canlı yayını kısıtlayabilir; uygulama
  30 sn’lik yenilemeyle çalışmaya devam eder.
- Ne yapılır: Geliştiriciye haber verin. Seçenekler: Pro plan ya da sunucu bölme.

**Şifre sıfırlama postası 60/saati geçti**
- Ne olur: O saat içinde sıfırlama isteyen sonraki öğrenciler posta almaz.
- Ne yapılır: Bir saat bekletin ya da öğretmen hesabından şifre sıfırlamayı
  yönetin. Ders başında toplu “şifremi unuttum”dan kaçının.

**Okul Wi-Fi’ında “çok fazla istek” hatası**
- Ne olur: Aynı ağdan kısa sürede çok giriş/kayıt yapılınca sonrakiler reddedilir.
- Ne yapılır: Panelde Rate Limits değerlerine bakın; 30/150 görünüyorsa okul
  ayarı uygulanmamıştır (`supabase-auth-config.yml`, `rate_limits=school`).
  O an için öğrencileri 5 dk arayla gruplar halinde giriş yaptırın ya da mobil veriyle girdirin.

## Gün sonu notu

Şunları bir satırda yazın (geliştirici için yeterli):
tepe bağlantı · tepe mesaj/sn · günlük mesaj toplamı · gönderilen posta sayısı ·
yaşanan hata (varsa, saatiyle).
