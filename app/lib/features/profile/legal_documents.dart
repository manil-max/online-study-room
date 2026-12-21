/// WP-111: Yasal metin gövdeleri (TR/EN) — uygulama içi gösterim.
/// Kaynak dosyalar: `docs/legal/*`. Sürüm/tarih burada sabitlenir.
class LegalDocuments {
  const LegalDocuments._();

  static const policyVersion = '2026-12-21';

  /// WP-942: KVKK m.10 veri sorumlusu kimliği. Başvuru e-postayla yapılır
  /// (`docs/legal/PRIVACY-POLICY.tr.md` §1, §9).
  static const controllerName = 'Muhlis Anıl Özkan';
  static const contactEmail = 'anilozkan764@gmail.com';
  static const communityVersion = '1';

  /// Canlı HTTPS tabanı (GitHub Pages vb.). Boşsa yalnız uygulama içi metin.
  static const legalBaseUrl = String.fromEnvironment(
    'LEGAL_BASE_URL',
    defaultValue: '',
  );

  static bool get hasPublicLegalSite => legalBaseUrl.trim().isNotEmpty;

  static String? publicUrl(String path) {
    if (!hasPublicLegalSite) return null;
    final base = legalBaseUrl.replaceAll(RegExp(r'/+$'), '');
    return '$base/$path';
  }

  static String privacy({required bool turkish}) =>
      turkish ? _privacyTr : _privacyEn;

  static String terms({required bool turkish}) =>
      turkish ? _termsTr : _termsEn;

  static String community({required bool turkish}) =>
      turkish ? _communityTr : _communityEn;

  static const _privacyTr = '''
Aydınlatma Metni ve Gizlilik Politikası — Odak Kampı
Sürüm: $policyVersion

Bu metin 6698 sayılı KVKK madde 10 uyarınca hazırlanmıştır.

1) Veri sorumlusu
$controllerName · $contactEmail
Başvuru: yukarıdaki e-posta adresine (bkz. Bölüm 9).

2) İşlenen veriler, amaçlar ve hukuki sebepler
• Hesap (e-posta, Google/Apple giriş kimliği), profil (ad, avatar, hayvan), çalışma (oturum, ders, hedef, XP, başarım), sosyal (grup, çalışma durumu, sohbet, dürtme), cihaz (kurulum kimliği, bildirim jetonu, platform, sürüm, dil, saat dilimi): hesabı ve özellikleri sunmak için, sözleşmenin ifası (m.5/2-c).
• Destek kayıtları: talepleri yanıtlamak için, sözleşmenin ifası ve meşru menfaat (m.5/2-c, f).
• Şikâyet, engelleme, yaptırım, itiraz kayıtları, şikâyet edilen içeriğin kopyası, şikâyet oranları: kötüye kullanımı önlemek için, meşru menfaat ve hakkın korunması (m.5/2-f, e).
• Aylık rapor (isteğe bağlı, kapalı başlar): e-posta ve çalışma özeti, açık rıza (m.5/1).
• Tanı verisi (isteğe bağlı, kapalı başlar): çökme türü, sayısal senkron olayları, cihaz bilgisi, açık rıza (m.5/1).
Reklam kimliği, konum, rehber, takvim ve mikrofon verisi işlenmez. Reklam yoktur, veri satılmaz.

3) Toplama yöntemi
Kayıt formu, Google/Apple girişi ve uygulama kullanımı sırasında otomatik yollarla, elektronik ortamda.

4) Kimler görebilir
Grup üyeleri: ad, avatar, çalışma durumu ve özeti, sıralama, grup mesajları (e-posta görünmez). Profil fotoğrafı herkese açık bağlantıyla sunulur. Yöneticiler: destek ve moderasyon için hesap bilgisi, kullanım özeti, şikâyet geçmişi. Mesajlar, şikâyetleri incelemek amacıyla yöneticiler tarafından okunabilir.

5) Yurt dışına aktarım
Hizmet Türkiye dışındaki sağlayıcılarla yürütülür; veriler şu alıcılara aktarılır (m.9): Supabase (giriş, veritabanı, depolama), Google Firebase (Android, iOS ve web'de bildirim; Windows sürümü kullanmaz), Google/Apple (seçersen giriş), Resend (aylık raporu açarsan e-posta), Sentry (tanı verisini açarsan hata izleme), GitHub (Google Play, App Store ve Microsoft Store dışı sürümde güncelleme). Hukuken zorunlu olduğunda yetkili kurumlara da aktarılabilir.

6) Saklama süreleri
Hesap verileri hesap açıkken; silme isteğinden sonra 14 gün geri alma, ardından silme. Grup mesajları hesap veya grup silinene kadar. Destek kayıtları kapanıştan 90 gün sonra silinir; şikâyete bağlı olanlar şikâyet kaydıyla kalır. Şikâyet edilen içeriğin kopyası kural olarak 365 gün sonra temizlenir, itiraz edilirse itirazdan sonra en az 180 gün kalır; şikâyet edilen hesabın kimliği kayıtta kalır. Moderasyon kayıtları hesap silinince takma kimlikle kalır; moderasyonla değiştirilen eski görünen ad bu kayıtta kalır; yönetim denetim kayıtları en fazla 2 yıl. Gönderimi tamamlanan bildirim ve e-posta kayıtları 90 gün. Cihaz bazında günlük kullanım sayaçları 30 gün. Bildirim jetonu 45 gün kullanılmazsa kapatılır, 90 gün sonra silinir.

7) Yaş ve çocuklar
Uygulama 13 yaşından küçükler için değildir. E-postayla kayıtta 13 yaşını doldurduğun beyanı alınır; Google veya Apple ile girişte de 13 yaş şartı geçerlidir. 13 yaşından küçük birine ait olduğunu öğrendiğimiz hesap silinir. 18 yaşından küçüksen bu metni velinle birlikte oku.

8) Haklarınız (m.11)
Verilerinin işlenip işlenmediğini öğrenme, bilgi isteme, işlenme amacını ve amaca uygunluğunu öğrenme, aktarıldığı kişileri bilme, düzeltilmesini isteme, silinmesini veya yok edilmesini isteme, bu işlemlerin üçüncü kişilere bildirilmesini isteme, yalnız otomatik analizle aleyhine çıkan sonuca itiraz etme, zararın giderilmesini isteme.

9) Başvuru
Adını, hesap e-postanı ve talebini $contactEmail adresine yaz. Başvurular en geç 30 gün içinde, kural olarak ücretsiz yanıtlanır. Reddedilirse, yanıt yetersizse veya süresinde gelmezse Kişisel Verileri Koruma Kurulu'na şikâyet edebilirsin (m.14). Ayarlar'dan verilerini dışa aktarabilir, hesabını silebilir, aylık raporu ve tanı verisini kapatabilirsin.

10) AB, AEA ve Birleşik Krallık'taki kullanıcılar için (GDPR)
Verilerin, 2. bölümdeki KVKK sebeplerinin GDPR m.6 karşılıklarına dayanılarak işlenir: sözleşme (m.6/1-b), meşru menfaat (m.6/1-f), açık rıza (m.6/1-a), hukuki yükümlülük (m.6/1-c). Erişim, düzeltme, silme, kısıtlama, taşınabilirlik, itiraz ve rızanı geri alma haklarını 9. bölümdeki yolla ya da Ayarlar'dan dışa aktarma ve hesap silmeyle kullanabilirsin. Bulunduğun ülkedeki veri koruma denetim makamına şikâyet edebilirsin.

11) Değişiklikler
Metin değişince sürüm tarihi güncellenir ve yeni sürüm bu ekranda görünür.
''';

  static const _privacyEn = '''
Privacy Notice and Policy — Odak Kampı
Version: $policyVersion

Provided under Article 10 of Turkish Personal Data Protection Law No. 6698 (KVKK). The Turkish version prevails.

1) Data controller
$controllerName · $contactEmail
Requests: to the email address above (see section 9).

2) Data, purposes and legal bases
• Account (email, Google/Apple sign-in identifier), profile (name, avatar, animal), study (sessions, subject, goals, XP, achievements), social (groups, study status, chat, nudges), device (installation ID, push token, platform, version, language, time zone): to provide the account and features, contract (Art. 5/2-c).
• Support records: to answer requests, contract and legitimate interest (5/2-c, f).
• Reports, blocks, sanctions, appeals, a copy of reported content, report ratios: to prevent abuse, legitimate interest and protecting rights (5/2-f, e).
• Monthly report (optional, off by default): email and study summary, explicit consent (5/1).
• Diagnostics (optional, off by default): crash type, numeric sync events, device information, explicit consent (5/1).
No advertising ID, location, contacts, calendar or microphone data. No ads, no sale of data.

3) How data is collected
Electronically, through the sign-up form, Google/Apple sign-in, and automatically while you use the app.

4) Who can see it
Group members: name, avatar, study status and summary, rankings, group messages (not your email). Your profile photo is served through a public link. Administrators: account information, usage summary, report history, for support and moderation. Messages may be read by administrators to review reports.

5) International transfers
The service runs on providers outside Türkiye; data is transferred to these recipients (Art. 9): Supabase (sign-in, database, storage), Google Firebase (notifications on Android, iOS and web; not used by the Windows version), Google/Apple (sign-in, if chosen), Resend (email, if the monthly report is on), Sentry (error tracking, if diagnostics are on), GitHub (updates in versions outside Google Play, the App Store and the Microsoft Store). Data may also be disclosed to authorized bodies where the law requires it.

6) Retention
Account data while the account is open; after a deletion request, a 14-day undo window, then deletion. Group messages until the account or the group is deleted. Support records deleted 90 days after closing; those linked to a report stay with the report. Copies of reported content are normally cleared after 365 days, or kept at least 180 days after an appeal; the reported account's identifier stays in the report record. Moderation records stay under a pseudonym after account deletion; a previous display name changed by moderation stays in that record; admin audit records at most 2 years. Completed notification and email delivery records 90 days. Daily per-device usage counters 30 days. Push token disabled after 45 days without use, deleted 90 days later.

7) Age and children
The app is not for children under 13. Email sign-up asks for an age declaration; the age requirement of 13 also applies to Google or Apple sign-in. If we learn an account belongs to a child under 13, we delete it. If you are under 18, read this with your parent or guardian.

8) Your rights (Art. 11)
To learn whether your data is processed, request information, learn the purpose and whether data is used accordingly, know the recipients, request correction, request erasure or destruction, have those actions notified to recipients, object to an adverse result produced solely by automated analysis, and claim compensation.

9) How to apply
Write your name, account email and request to $contactEmail. Requests are answered within 30 days at the latest and generally free of charge. If rejected, insufficient or late, you can complain to the Turkish Personal Data Protection Board (Art. 14). In Settings you can export your data, delete your account, and turn off the monthly report and diagnostics.

10) For users in the EU, EEA and UK (GDPR)
Your data is processed on the GDPR Art. 6 equivalents of the KVKK bases in section 2: contract (Art. 6(1)(b)), legitimate interest (Art. 6(1)(f)), consent (Art. 6(1)(a)), legal obligation (Art. 6(1)(c)). You can use the rights of access, rectification, erasure, restriction, portability, objection and withdrawal of consent as described in section 9, or by exporting your data and deleting your account in Settings. You can complain to the data protection supervisory authority in your country.

11) Changes
When this notice changes, the version date is updated and the new version appears on this screen.
''';

  static const _termsTr = '''
Kullanım Koşulları — Odak Kampı
Sürüm: $policyVersion

Hizmeti sunan: $controllerName

1. Hizmet çalışma takibi, sınıf, istatistik ve motivasyon amaçlıdır.
2. Hesap güvenliği kullanıcıya aittir. Uygulamayı kullanmak için 13 yaşını doldurmuş olmak gerekir; 18 yaşından küçükler velisinin bilgisi dahilinde kullanmalıdır.
3. Yasa dışı, taciz, spam ve izinsiz veri paylaşımı yasaktır (Topluluk Kuralları).
4. Kullanıcı içeriğinden (sohbet, grup adı, profil) kullanıcı sorumludur.
5. Uygulama hakları saklıdır.
6. Hizmet “olduğu gibi” sunulur; yasal izin verilen ölçüde sorumluluk sınırlıdır.
7. Aykırılıkta erişim askıya alınabilir.
8. Koşullar güncellenebilir.
9. İletişim: geri bildirim veya $contactEmail.
10. Kişisel veriler: Aydınlatma Metni ve Gizlilik Politikası'nda anlatılır.
11. Türk hukuku uygulanır. Tüketici mevzuatından doğan haklar saklıdır.
''';

  static const _termsEn = '''
Terms of Use — Odak Kampı
Version: $policyVersion

Provider: $controllerName

1. Service for study tracking, classes, stats, and motivation.
2. You must secure your account. You must be at least 13; if you are under 18, use the app with your parent or guardian's knowledge.
3. No illegal content, harassment, spam, or unauthorized data sharing (Community Guidelines).
4. You are responsible for user content (chat, group names, profile).
5. App IP reserved.
6. Service “as is”; liability limited as permitted by law.
7. Access may be suspended for violations.
8. Terms may update.
9. Contact: feedback or $contactEmail.
10. Personal data: described in the Privacy Notice and Policy.
11. Turkish law applies. Rights under consumer law are reserved.
''';

  static const _communityTr = '''
Topluluk Kuralları — Odak Kampı
Sürüm: $communityVersion · $policyVersion

Yasak: nefret, taciz, tehdit, yasa dışı içerik, spam, dolandırıcılık, kimlik taklidi, özel veri sızdırma, platforma saldırı.

Beklenen: saygı, çalışma odaklı sınıf, güvenli davet kodu yönetimi.

Raporlama/engelleme uygulama içinden (etkinleştirildikçe). Acil durumda yerel yetkililer.

Yaptırım: uyarı, içerik gizleme, askı, hesap sonlandırma. İtiraz: geri bildirim.
''';

  static const _communityEn = '''
Community Guidelines — Odak Kampı
Version: $communityVersion · $policyVersion

Prohibited: hate, harassment, threats, illegal content, spam, fraud, impersonation, leaking private data, attacking the platform.

Expected: respect, study-focused classes, safe invite codes.

Report/block in-app when enabled. Emergencies: local authorities.

Enforcement: warning, hide content, suspension, termination. Appeal via feedback.
''';
}
