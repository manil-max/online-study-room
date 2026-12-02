import 'dart:typed_data';

import '../models/account_deletion_status.dart';
import '../models/profile.dart';

/// WP-319: Hatanın **nedeni** için makine-okunur kod.
///
/// Mevcut ekranlar hatayı Türkçe mesaj metnine `contains` uygulayarak ayırıyor
/// ([auth_screen.dart:254](../../features/auth/auth_screen.dart)); bu kırılgan —
/// mesaj bir gün düzenlenirse dal sessizce yanlış tarafa düşer ve kullanıcı
/// "beklenmeyen hata" görür. Yeni yollar nedeni kodla taşır, UI kodu
/// yerelleştirir. Eski çağrı yerleri değişmedi: `code` isteğe bağlıdır.
/// WP-961: YENİ şifrelerin (kayıt, şifre değiştirme, sıfırlama) istemci
/// tarafı alt sınırı. Sunucu `password_min_length` 6'da kaldı; mevcut 6–7
/// karakterli şifreler girişte etkilenmez.
const int kMinNewPasswordLength = 8;

/// Girişte uygulanan alt sınır — sunucuyla aynı, eski hesaplar girebilsin.
const int kMinSignInPasswordLength = 6;

class AuthErrorCode {
  const AuthErrorCode._();

  /// Mevcut şifre yanlış — **işlem yapılmadı**.
  static const String invalidCurrentPassword = 'invalid_current_password';

  /// Yeni şifre kural sınırının altında; sunucu **sebep bildirmedi**.
  ///
  /// Sebep bildirdiyse aşağıdaki üç alt koddan biri gelir; bu kod yalnız
  /// tanınmayan/boş sebep için kalan gerideki kovadır.
  static const String weakPassword = 'weak_password';

  /// 🔴 WP-834: `weak_password` **alt sebebi** — şifre çok kısa.
  ///
  /// Neden alt kodlar gerekti: sahip v85'te sıfırlama bağlantısından gelip
  /// şifre yazdı, "Beklenmeyen bir hata oluştu." gördü; **tek harf** değiştirince
  /// kabul edildi. Yani sunucu somut bir sebep söylemişti ve arayüz onu yuttu.
  /// gotrue sebebi `AuthWeakPasswordException.reasons` içinde taşır
  /// (gotrue-2.22.0 `lib/src/types/auth_exception.dart:93-105`); tek bir "zayıf
  /// şifre" cümlesi kullanıcıya **neyi** düzelteceğini söylemiyordu.
  static const String weakPasswordLength = 'weak_password_length';

  /// WP-834: `weak_password` alt sebebi — karakter çeşidi yetersiz.
  static const String weakPasswordCharacters = 'weak_password_characters';

  /// WP-834: `weak_password` alt sebebi — şifre bilinen veri sızıntılarında
  /// geçiyor (Supabase'in sızmış şifre kontrolü).
  ///
  /// Bu sebep ötekilerden farklıdır: şifre kurallara **uyuyor** olabilir,
  /// yine de reddedilir. "En az 6 karakter" demek kullanıcıyı yanlış yere
  /// bakmaya iter; ekran ayrı bir cümle kurar.
  static const String weakPasswordPwned = 'weak_password_pwned';

  /// Yeni şifre mevcut şifreyle aynı.
  ///
  /// WP-834: bu kod vardı ama **yalnız istemci ön kontrolünden** üretiliyordu
  /// (`changePassword` içindeki `newPassword == currentPassword`). Sunucunun
  /// `same_password` kodu (gotrue `lib/src/types/error_code.dart:61`) hiçbir
  /// yerde eşlenmiyordu; mevcut şifreyi bilmeyen kurtarma ekranı bu reddi
  /// "beklenmeyen hata" olarak gösteriyordu.
  static const String samePassword = 'same_password';

  /// WP-834: e-postadaki 6 haneli sıfırlama kodu geçersiz veya süresi dolmuş
  /// (gotrue `otp_expired`, `lib/src/types/error_code.dart:63`).
  static const String otpExpired = 'otp_expired';

  /// Ağ/sunucuya ulaşılamadı — **şifre hakkında hiçbir şey söylemez**.
  ///
  /// 🔴 WP-536: bu kod eskiden yoktu ve `signInWithPassword`'dan gelen HER
  /// hata [invalidCurrentPassword] sayılıyordu. Bağlantı titrediğinde
  /// kullanıcıya "mevcut şifre hatalı" deniyordu; sahip sahada tam bunu
  /// yaşadı ("doğru şifre girmeme rağmen birkaç kez hata verdi, sonra girdi").
  static const String network = 'network';

  /// Sunucu hız sınırı: art arda çok fazla deneme.
  static const String rateLimited = 'rate_limited';

  /// Hesap var ama e-posta doğrulaması tamamlanmamış — **giriş yapılamaz**.
  ///
  /// 🔴 WP-539: bu kod eskiden yoktu. Depo doğru cümleyi üretiyordu
  /// ("E-posta doğrulaması gerekiyor.") ama giriş ekranı hatayı **metne göre**
  /// ayırıyor ve yalnız dört alt dizeyi tanıyordu; doğrulanmamış e-posta o
  /// listede olmadığı için kullanıcı "Beklenmeyen bir hata oluştu." görüyordu —
  /// yani ne olduğunu ve ne yapması gerektiğini öğrenemiyordu.
  static const String emailNotConfirmed = 'email_not_confirmed';

  /// Giriş denemesinde e-posta/şifre çifti hatalı.
  ///
  /// [invalidCurrentPassword] ile karıştırılmaz: o, oturum **içindeyken**
  /// yapılan yeniden doğrulamadır ("mevcut şifre"), bu ise giriş ekranıdır ve
  /// hangi alanın hatalı olduğunu söylemez (kullanıcı sayımı koruması).
  static const String invalidCredentials = 'invalid_credentials';

  /// Oturum yok/süresi dolmuş.
  static const String noSession = 'no_session';

  /// Yeni e-posta biçimi geçersiz.
  static const String invalidEmail = 'invalid_email';

  /// Yeni e-posta mevcut e-postayla aynı.
  static const String sameEmail = 'same_email';

  /// Yeni e-posta başka bir hesaba bağlı.
  static const String emailAlreadyInUse = 'email_already_in_use';

  /// WP-831: kullanıcı harici giriş akışını (Google hesap seçici) **kendisi**
  /// kapattı. Bu bir hata değildir: ekran hiçbir şey göstermez.
  static const String cancelled = 'cancelled';

  /// WP-866: Windows Google girişinin sabit loopback portu başka bir süreçte
  /// açık. Başka porta düşülmez (Supabase izin listesinde yalnız o port var);
  /// ekran portu adıyla söyler ki kullanıcı ne kapatacağını bilsin.
  static const String loopbackPortBusy = 'loopback_port_busy';
}

/// WP-319-G: [AuthRepository.changePassword] sonucu.
///
/// Neden `void` değil: şifre yazıldıktan **sonra** diğer cihazların oturumu
/// kapatılır. O adım başarısız olursa şifre **değişmiştir** — istisna atmak
/// kullanıcıya "olmadı, tekrar dene" dedirtir (ve artık geçersiz olan eski
/// şifreyi girdirir), hatayı yutmak ise "diğer cihazlar çıkarıldı" diye yanlış
/// güvence verir. İkisi de yanlış; sonuç bu yüzden **taşınır**.
enum PasswordChangeOutcome {
  /// Şifre değişti **ve** diğer oturumlar kapatıldı.
  done,

  /// Şifre değişti, ama diğer cihazların oturumu kapatılamadı (ağ/sunucu).
  /// Kullanıcıya açıkça söylenir; sessizce başarı sayılmaz.
  otherSessionsKept,
}

/// WP-458: [AuthRepository.changeEmail] isteğinin güvenli son durumu.
///
/// Supabase'in güvenli e-posta değişikliği açıksa yazma anında kullanıcı e-postası
/// değiştirilmez; sağlayıcının mevcut ve yeni adrese gönderdiği doğrulama
/// bağlantıları tamamlanana kadar [verificationPending] döner. Sağlayıcı
/// doğrulamayı kapatmışsa veya doğrulama e-postası olmayan bellek-içi backend
/// kullanılıyorsa değişiklik aynı çağrıda [confirmed] olur.
enum EmailChangeOutcome { verificationPending, confirmed }

/// Kimlik doğrulama hatası (kullanıcıya gösterilebilir Türkçe mesaj taşır).
class AuthException implements Exception {
  const AuthException(this.message, {this.code});
  final String message;

  /// Varsa [AuthErrorCode] sabitlerinden biri; UI bunu yerelleştirir.
  final String? code;

  @override
  String toString() => message;
}

/// Kimlik doğrulama soyutlaması. Şimdilik bellek-içi implementasyonu kullanılır;
/// ileride Supabase implementasyonu ile değiştirilecek (bkz. project.md §4).
abstract class AuthRepository {
  /// Oturum durumu akışı: giriş yapan kullanıcı veya null (çıkış/giriş yok).
  Stream<Profile?> authStateChanges();

  /// O an giriş yapmış kullanıcı (yoksa null).
  Profile? get currentUser;

  /// O an giriş yapmış kullanıcının e-posta adresi (yoksa null).
  String? get currentUserEmail;

  /// WP-902: giriş yapmış hesabın **şifresi var mı** (e-posta/şifre kimliği)?
  ///
  /// Yalnız Apple/Google ile açılmış hesabın şifresi yoktur; şifreyle
  /// yeniden doğrulama isteyen yollar (hesap silme) o hesabı kilitlerdi.
  /// Bilinmiyorsa true (eski davranış: şifre sorulur). Oturum yoksa false.
  bool get currentUserHasPassword;

  /// [legalNoticeVersion]: kayıtta gösterilen aydınlatma metninin sürümü. Hesap
  /// verisine yazılır; aydınlatmanın yapıldığının kanıtıdır (WP-942).
  Future<Profile> signUp({
    required String email,
    required String password,
    required String displayName,
    String? legalNoticeVersion,
  });

  Future<Profile> signIn({required String email, required String password});

  /// WP-831: "Google ile devam et" — Google ID token'ı ile oturum açar.
  ///
  /// Hesap yoksa sunucu oluşturur (görünen adı Google metadata'sından DB
  /// trigger'ı yazar; istemci `display_name` yazmaz). Kullanıcı hesap
  /// seçiciyi kapatırsa [AuthErrorCode.cancelled] kodlu [AuthException]
  /// atılır ve ekran bunu hata olarak göstermez. Google girişi olmayan
  /// backend/platformda çağrı kodsuz [AuthException] ile düşer.
  Future<Profile> signInWithGoogle();

  /// WP-867: bekleyen tarayıcı tabanlı Google girişinden (Windows) vazgeçer.
  ///
  /// Bekleyen [signInWithGoogle] çağrısı [AuthErrorCode.cancelled] ile
  /// düşer (ekran sessiz kalır) ve dönüş dinleyicisinin portu hemen
  /// bırakılır. Bekleyen akış yoksa veya akış tarayıcı kullanmıyorsa
  /// (Android hesap seçici, bellek-içi arka uç) hiçbir şey yapmaz.
  Future<void> cancelGoogleSignIn();

  /// WP-902: "Apple ile giriş yap" (iOS, App Store Kuralı 4.8).
  ///
  /// Apple kimlik token'ı + ham nonce ile oturum açar; Apple'a nonce'un
  /// SHA-256 özeti verilir (token o özeti taşır, Supabase ham nonce'u
  /// özetleyip karşılaştırır). Apple tam adı **yalnız ilk girişte** verir:
  /// profilde ad yoksa o ad yazılır, varsa ezilmez. Kullanıcı Apple
  /// sayfasını kapatırsa [AuthErrorCode.cancelled] kodlu [AuthException]
  /// atılır (ekran sessiz kalır). Apple girişi olmayan backend/platformda
  /// çağrı kodsuz [AuthException] ile düşer.
  Future<Profile> signInWithApple();

  /// WP-587: kayıt doğrulama e-postasını **yeniden** gönderir.
  ///
  /// 🔴 Neden sözleşmeye giriyor: e-posta doğrulaması açıkken kayıt bir
  /// oturum döndürmez ([signUp] bunu söyler), fakat uygulamada o
  /// e-postayı yeniden isteyecek **hiçbir yol yoktu** (`lib/` genelinde
  /// `resend` araması 0 sonuç). Posta gelmezse — ücretsiz katmanın
  /// saatlik gönderim sınırı, spam klasörü, kuyruğun düşmesi —
  /// kullanıcının hesabı **var**, girişi yok ve çıkışı da yok.
  ///
  /// Sağlayıcı hız sınırına takılırsa çağrı
  /// [AuthErrorCode.rateLimited] koduyla düşer: "biraz bekle" ile "bir
  /// şeyler ters gitti" kullanıcıya aynı şeyi söylemez.
  Future<void> resendVerificationEmail(String email);

  /// E-postaya şifre sıfırlama bağlantısı (ve şablonda `{{ .Token }}` varsa 6
  /// haneli kod) gönderir. Güvenlik için e-posta kayıtlı değilse bile kullanıcıya
  /// hesap var/yok bilgisi sızdırılmamalıdır (user-enumeration koruması).
  Future<void> sendPasswordResetEmail(String email);

  /// WP-287: E-postadaki 6 haneli recovery kodu ile şifreyi sıfırlar.
  /// Derin bağlantının olmadığı platformlarda (Windows/masaüstü) ve link'in
  /// açılmadığı durumlarda tek çalışan yol budur; her platformda geçerlidir.
  Future<void> resetPasswordWithCode({
    required String email,
    required String code,
    required String newPassword,
  });

  /// Giriş yapan kullanıcının şifresini günceller.
  ///
  /// 🔴 **Mevcut şifreyi doğrulamaz.** Yalnız kimliğin **zaten** kanıtlandığı
  /// yerde kullanılır: recovery (OTP/derin bağlantı) oturumu. Ayarlar
  /// ekranından çağrılmaz — orası [changePassword] kullanır.
  Future<void> updatePassword(String newPassword);

  /// WP-319: Giriş yapan kullanıcının şifresini **mevcut şifresini doğrulayarak**
  /// değiştirir.
  ///
  /// Neden ayrı metot: Supabase `updateUser(password:)` eski şifreyi **kontrol
  /// etmez** — oturumu ele geçiren biri şifreyi sessizce değiştirebilir ve
  /// kullanıcı "mevcut şifre" alanını doldurduğu için korunduğunu sanır. Bu,
  /// alanın hiç olmamasından kötüdür. Doğrulama sorumluluğunu ekrana bırakmak
  /// yerine tek yere, repository sözleşmesine koyuyoruz: bu metodu çağıran
  /// doğrulamayı **atlayamaz**.
  ///
  /// Doğrulama başarısızsa hiçbir şey yazılmaz ve
  /// [AuthErrorCode.invalidCurrentPassword] kodlu [AuthException] atılır.
  ///
  /// WP-319-G (sahip kararı, 2026-07-26): şifre değiştikten sonra **diğer tüm
  /// oturumlar kapatılır**, bu cihazınki açık kalır. "Şifremi değiştirdim"
  /// diyen kullanıcı *"o kişi artık giremesin"* demek ister; oturumlar açık
  /// kalırsa şifre değişikliği saldırganı **dışarı atmaz** ve kullanıcı
  /// korunduğunu sanır. Bu da doğrulama gibi ekrana bırakılmaz — sözleşmede.
  Future<PasswordChangeOutcome> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  /// WP-458: Giriş yapan kullanıcının e-postasını mevcut şifreyle yeniden
  /// doğrulayarak değiştirmeyi başlatır.
  ///
  /// Ekran bu doğrulamayı atlayamaz: repository önce [currentPassword] ile aynı
  /// hesabı yeniden doğrular, sonra sağlayıcının güvenli e-posta doğrulama akışını
  /// başlatır. [EmailChangeOutcome.verificationPending] dönerse eski e-posta,
  /// sağlayıcı bağlantıları başarıyla doğrulanana kadar geçerli kalır. Süresi
  /// dolmuş, iptal edilmiş veya daha önce kullanılmış bağlantılar sağlayıcı
  /// tarafından reddedilir; uygulama özel doğrulama kodu üretmez.
  Future<EmailChangeOutcome> changeEmail({
    required String currentPassword,
    required String newEmail,
  });

  /// Yalnızca şifre sıfırlama (recovery) oturumu başladığında tetiklenir.
  Stream<void> get passwordRecoveryEvents;

  /// Giriş yapan kullanıcının görünen adını günceller.
  Future<void> updateDisplayName(String displayName);

  /// Giriş yapan kullanıcının günlük hedefini (dakika) günceller (§3.7).
  Future<void> updateDailyGoal(int minutes);

  /// Giriş yapan kullanıcının kamp hayvanını günceller (§2G). [animal] katalog
  /// kimliğidir (bkz. `core/animals/camp_animal.dart`).
  Future<void> updateAnimal(String animal);

  /// WP-475: profilde gösterilecek ünvanı seçer; [achievementId] null ise
  /// ünvan kaldırılır.
  ///
  /// "Bu başarımı gerçekten kazandın mı" kontrolü **sunucudadır** (0115
  /// trigger, kaynak `xp_ledger`). Ekran kilitli bir başarımı gönderirse
  /// çağrı `title_not_earned` ile düşer; istemci kontrolü kozmetiktir.
  Future<void> updateTitle(String? achievementId);

  /// Profil fotoğrafını yükler ve `avatar_url`'ı günceller (Supabase Storage gerekir).
  Future<void> updateAvatar({
    required Uint8List bytes,
    required String contentType,
  });

  /// Aylık çalışma raporu e-postası tercihini günceller.
  Future<void> updateMonthlyReportOptIn(bool value);

  /// WP-114: hesap silme isteği (14 gün grace, sunucu).
  Future<AccountDeletionStatus> requestAccountDeletion();

  /// Grace içinde iptal.
  Future<AccountDeletionStatus> cancelAccountDeletion();

  /// Son istek durumu.
  Future<AccountDeletionStatus> fetchAccountDeletionStatus();

  Future<void> signOut();
}
