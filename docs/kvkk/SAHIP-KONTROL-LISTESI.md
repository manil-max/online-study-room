# Sahibin Yapacakları

Kod bu maddeleri kapatamaz. Sıra önem sırasıdır.

## Yayından önce

- [ ] **Kimliği doğrula.** Metinlere veri sorumlusu olarak git kaydındaki `Muhlis Anıl Özkan` ve destek adresi `anilozkan764@gmail.com` yazıldı. Yanlışsa veya şirket kurulacaksa düzelt: `docs/legal/PRIVACY-POLICY.tr.md`, `docs/legal/PRIVACY-POLICY.en.md`, `docs/legal/TERMS-OF-USE.*.md`, `app/lib/features/profile/legal_documents.dart`.
- [ ] **Yazılı başvuru adresini yaz.** İki gizlilik metnindeki `[YAZILI BAŞVURU ADRESİ]` yerine gerçek adres. Doldurulana kadar yasal site yayını bilerek durur (`build_legal_site.py --check --strict`); canlıda eski metin kalır.
- [ ] **Avukata göster.** Sorulacaklar:
  1. Standart sözleşme: Supabase, Google, Resend, Sentry için nasıl imzalanacak, Kurum'a nasıl bildirilecek?
  2. Hukuki sebepler doğru mu, özellikle aylık rapor ve tanı verisi?
  3. 13 yaş sınırı ve 13–18 yaş için veli bilgilendirmesi yeterli mi?
  4. Moderasyon denetim kayıtları için üst süre ne olmalı?
  5. Gerçek kişi olarak mı, şirket üzerinden mi yürütülmeli?
  6. 5651 ve tüketici mevzuatı yönünden ek yükümlülük var mı?
- [ ] **Supabase bölgesini öğren.** Supabase panelinde Project Settings → General. Sonucu [YURT-DISI-AKTARIM.md](YURT-DISI-AKTARIM.md) dosyasına yaz.
- [ ] **Standart sözleşmeleri yap.** Avukatın yönlendirmesiyle imzala ve imzadan sonra 5 iş günü içinde Kurum'a bildir.

## Yayın sırasında

- [ ] **Veritabanı ve Edge.** `0146` staging ve production'a uygulanacak, `purge-accounts` yeniden yayınlanacak. Sırası önemli: önce `0146`, sonra Edge.
- [ ] **Play Data Safety.** Konsolda tanı verisini "isteğe bağlı" işaretle. Gizlilik adresi aynı kalır.
- [ ] **App Store gizlilik etiketleri.** Aynı beyanı kontrol et.
- [ ] **Mevcut kullanıcılara duyur.** Sonraki sürümün notuna gizlilik metninin güncellendiğini yaz. Avukat ek bildirim isterse uygulama içi duyuru gönder.

## Kalıcı düzen

- [ ] **E-postayı takip et.** Başvuru adresi olan kutuya bakmayı alışkanlık yap, süre 30 gün: [BASVURU-SURECI.md](BASVURU-SURECI.md).
- [ ] **VERBİS durumunu yılda bir kontrol et.** 50'den az çalışan ve 100 milyon TL altı bilançoyla istisna görünüyor. Şirket kurulur veya büyürse yeniden bak.
- [ ] **Sağlayıcı sözleşmelerini sakla.** Supabase, Google, Resend, Sentry veri işleme sözleşmeleri (DPA) bir klasörde dursun.
