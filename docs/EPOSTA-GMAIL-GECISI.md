# E-posta servisi: Gmail SMTP'ye geçiş (WP-952)

## Sorun (2026-12-02, production okundu)

- `custom_smtp_configured=false`: postalar Supabase'in yerleşik servisinden gidiyor.
- Bu servis **yalnız proje ekibinin adresine** posta gönderir (`email_address_not_authorized`),
  üstelik saatte **2** posta sınırı var (`rate_limit_email_sent=2`).
- Sonuç: gerçek kullanıcıların hiçbiri **şifre sıfırlama postası alamıyor**.
- Kurtarma şablonunda `{{ .Token }}` yok. Ücretsiz katmanda özel SMTP bağlı değilken
  Supabase şablon değişikliğini reddediyor. Bu yüzden PC/web'deki kodla sıfırlama kapalı.
- Kayıtta e-posta doğrulaması kapalı (`mailer_autoconfirm=true`). Bu yüzden kayıt postaya
  bağlı değil, çalışıyor. Okul kullanımı için kapalı kalıyor.

## Geçici çözüm (canlı)

Yönetim panelinde (`https://manil-max.github.io/online-study-room/admin/`) **Geçici şifre ver**
düğmesi var. Postaya bağlı değil. Sunucu rastgele 10 karakterlik bir şifre üretir ve bir kez
gösterir. Öğrenci bu şifreyle girer, sonra Hesabım > Şifre değiştir'den kendi şifresini koyar.

## Kalıcı çözüm: Gmail SMTP

Gmail uygulama şifresiyle günde 500 posta gönderilebilir ve ücretsizdir.
Okul için ayrı bir Gmail hesabı önerilir (ör. uygulama adına), kişisel hesap da olur.

### Sahibin yapacağı (yalnız tarayıcı)

1. Gönderici Gmail hesabında 2 adımlı doğrulamayı aç: https://myaccount.google.com/signinoptions/twosv
2. Uygulama şifresi oluştur: https://myaccount.google.com/apppasswords (ad: `Odak Kampi`).
   16 harflik şifre çıkar.
3. GitHub'da production ortamına iki sır ekle:
   https://github.com/manil-max/online-study-room/settings/environments
   → `production` → **Add environment secret**
   - `SMTP_USER` = gönderici Gmail adresi
   - `SMTP_PASS` = 16 harflik uygulama şifresi

Şifre sohbete yazılmaz, yalnız GitHub'a girilir.

> ⚠️ `SMTP_USER`, uygulama şifresini **üreten hesabın gerçek adresi** olmalı. Takma ad
> (alias) ya da başka hesabın adresi yazılırsa Gmail girişi reddeder (535) ve posta gitmez.
> Postalar başka bir adresten görünsün isteniyorsa o adres Gmail'de Ayarlar > Hesaplar >
> "Farklı gönder" ile doğrulanır ve ayrıca `SMTP_FROM` sırrı olarak eklenir.

### Ajanın yapacağı (sırlar eklenince)

1. `Supabase Auth Config` workflow'u: `target=production`, `confirm_production=PRODUCTION`,
   `smtp=gmail`. Bu koşum sırayla:
   - Gmail SMTP'yi bağlar (`smtp.gmail.com:465`, gönderen adı "Odak Kampı"),
   - saatlik posta sınırını 60'a çıkarır,
   - kurtarma şablonuna `{{ .Token }}` ekler (artık reddedilmez),
   - sonucu okuyup doğrular.
2. Kendi adresine "Şifremi unuttum" ile deneme postası gönderir, gelen postada kod ve
   bağlantının olduğunu doğrular.
3. Uygulamada PC/web kod yolunu açar: `RESET_WITH_CODE_ENABLED=true` derleme bayrağı ve
   `passwordResetLinkOpensHere` / `_showDesktopResetUnavailable` dalının kod ekranına
   yönlendirilmesi. Bu değişiklik bir sonraki stable sürümle (ve web sürümüyle) çıkar.
4. Yönetim panelindeki **Sıfırlama postası gönder** düğmesi aynı gün çalışmaya başlar.
   Ayrı bir iş gerekmez.

### Geri alma

Supabase panelinden Authentication > SMTP Settings > "Enable custom SMTP" kapatılır.
Yerleşik servise döner, sıfırlama postası yine yalnız ekibe gider.
