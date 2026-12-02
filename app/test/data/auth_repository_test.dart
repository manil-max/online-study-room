import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/data/repositories/auth_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_auth_repository.dart';

void main() {
  test('updateDisplayName görünen adı değiştirir', () async {
    final repo = InMemoryAuthRepository();
    await repo.signUp(email: 'a@b.com', password: '123456', displayName: 'Ali');
    await repo.updateDisplayName('Ali Veli');
    expect(repo.currentUser?.displayName, 'Ali Veli');
  });

  test('updateDisplayName boş ad reddedilir', () async {
    final repo = InMemoryAuthRepository();
    await repo.signUp(email: 'a@b.com', password: '123456', displayName: 'Ali');
    expect(() => repo.updateDisplayName('   '), throwsA(isA<AuthException>()));
  });

  test('updateTitle ünvanı seçer ve null ile kaldırır', () async {
    final repo = InMemoryAuthRepository();
    await repo.signUp(email: 'a@b.com', password: '123456', displayName: 'Ali');

    await repo.updateTitle('marathon_total');
    expect(repo.currentUser?.titleAchievementId, 'marathon_total');

    await repo.updateTitle(null);
    expect(repo.currentUser?.titleAchievementId, isNull);
  });

  test(
    'updateAvatar bellek-içi modda desteklenmez (Supabase gerekli)',
    () async {
      final repo = InMemoryAuthRepository();
      await repo.signUp(
        email: 'a@b.com',
        password: '123456',
        displayName: 'Ali',
      );
      expect(
        () => repo.updateAvatar(
          bytes: Uint8List.fromList([1, 2, 3]),
          contentType: 'image/png',
        ),
        throwsA(isA<AuthException>()),
      );
    },
  );

  test(
    'sendPasswordResetEmail geçerli e-postada hesap var/yok sızdırmaz',
    () async {
      final repo = InMemoryAuthRepository();

      await repo.sendPasswordResetEmail('kimse@ornek.com');

      expect(repo.currentUser, isNull);
    },
  );

  test('sendPasswordResetEmail geçersiz e-postayı reddeder', () async {
    final repo = InMemoryAuthRepository();

    expect(
      () => repo.sendPasswordResetEmail('yanlis'),
      throwsA(isA<AuthException>()),
    );
  });

  // WP-287: e-postadaki kod ile şifre sıfırlama (her platformda çalışan yol).
  test('resetPasswordWithCode hesabın şifresini günceller', () async {
    final repo = InMemoryAuthRepository();
    await repo.signUp(email: 'a@b.com', password: 'eski1234', displayName: 'Ali');
    await repo.signOut();

    await repo.resetPasswordWithCode(
      email: 'a@b.com',
      code: '123456',
      newPassword: 'yeni1234',
    );

    final profile = await repo.signIn(email: 'a@b.com', password: 'yeni1234');
    expect(profile.displayName, 'Ali');
  });

  test('resetPasswordWithCode bilinmeyen e-postada hesap var/yok sızdırmaz',
    () async {
      final repo = InMemoryAuthRepository();

      // Kayıtlı olmayan e-posta: hata fırlatmadan sessizce başarılı döner.
      await repo.resetPasswordWithCode(
        email: 'kimse@ornek.com',
        code: '123456',
        newPassword: 'yeni1234',
      );

      expect(repo.currentUser, isNull);
  });

  test('resetPasswordWithCode boş kodu reddeder', () async {
    final repo = InMemoryAuthRepository();

    expect(
      () => repo.resetPasswordWithCode(
        email: 'a@b.com',
        code: '   ',
        newPassword: 'yeni1234',
      ),
      throwsA(isA<AuthException>()),
    );
  });

  test('resetPasswordWithCode kısa şifreyi reddeder', () async {
    final repo = InMemoryAuthRepository();

    expect(
      () => repo.resetPasswordWithCode(
        email: 'a@b.com',
        code: '123456',
        newPassword: '123',
      ),
      throwsA(isA<AuthException>()),
    );
  });

  // WP-319: şifre değiştirmede mevcut şifre **gerçekten** doğrulanır.
  //
  // Buranın asıl derdi "hata fırlatıyor mu" değil, **şifre değişmemiş olması**.
  // Yalnız `throwsA` iddiası, doğrulamayı yapıp yine de yeni şifreyi yazan bir
  // implementasyonu yakalayamaz — o yüzden her olumsuz durumdan sonra eski
  // şifreyle giriş **hâlâ çalışıyor mu** diye bakılıyor.
  group('WP-319 changePassword — mevcut şifre doğrulaması', () {
    Future<InMemoryAuthRepository> signedIn() async {
      final repo = InMemoryAuthRepository();
      await repo.signUp(
        email: 'a@b.com',
        password: 'eski1234',
        displayName: 'Ali',
      );
      return repo;
    }

    test('doğru mevcut şifreyle değişir; eski şifre artık geçmez', () async {
      final repo = await signedIn();

      final outcome = await repo.changePassword(
        currentPassword: 'eski1234',
        newPassword: 'yeni1234',
      );

      // WP-319-G: bellek-içi repository'nin çok cihazlı oturum kavramı yok,
      // kapatılacak başka oturum da yok. Gerçek iptal Supabase tarafındadır ve
      // `auth_session_revocation_contract_test.dart` ile korunur.
      expect(outcome, PasswordChangeOutcome.done);

      await repo.signOut();
      final profile = await repo.signIn(email: 'a@b.com', password: 'yeni1234');
      expect(profile.displayName, 'Ali');
      await repo.signOut();
      expect(
        () => repo.signIn(email: 'a@b.com', password: 'eski1234'),
        throwsA(isA<AuthException>()),
        reason: 'eski şifre geçersiz kılınmalı',
      );
    });

    test('🔴 yanlış mevcut şifre reddedilir ve şifre DEĞİŞMEZ', () async {
      final repo = await signedIn();

      await expectLater(
        repo.changePassword(
          currentPassword: 'yanlis99',
          newPassword: 'yeni1234',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.invalidCurrentPassword,
          ),
        ),
      );

      await repo.signOut();
      // Asıl kanıt: yazma HİÇ olmamalı.
      expect(
        () => repo.signIn(email: 'a@b.com', password: 'yeni1234'),
        throwsA(isA<AuthException>()),
        reason: 'reddedilen istek yeni şifreyi yazmış olamaz',
      );
      final profile = await repo.signIn(email: 'a@b.com', password: 'eski1234');
      expect(profile.displayName, 'Ali', reason: 'eski şifre korunmalı');
    });

    test('kısa yeni şifre reddedilir (kod: weak_password)', () async {
      final repo = await signedIn();

      await expectLater(
        repo.changePassword(currentPassword: 'eski1234', newPassword: '123'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.weakPassword,
          ),
        ),
      );
    });

    test('yeni şifre mevcutla aynı olamaz (kod: same_password)', () async {
      final repo = await signedIn();

      await expectLater(
        repo.changePassword(currentPassword: 'eski1234', newPassword: 'eski1234'),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.samePassword,
          ),
        ),
      );
    });

    test('oturum yokken reddedilir (kod: no_session)', () async {
      final repo = InMemoryAuthRepository();

      await expectLater(
        repo.changePassword(
          currentPassword: 'eski1234',
          newPassword: 'yeni1234',
        ),
        throwsA(
          isA<AuthException>().having(
            (e) => e.code,
            'code',
            AuthErrorCode.noSession,
          ),
        ),
      );
    });

    // Recovery (OTP/derin bağlantı) yolunun mevcut şifreye ihtiyacı YOKTUR;
    // kimlik zaten kanıtlanmıştır. `updatePassword` bu yüzden duruyor —
    // yanlışlıkla silinirse şifre sıfırlama akışı çöker.
    test('updatePassword recovery yolu için mevcut şifre istemez', () async {
      final repo = await signedIn();

      await repo.updatePassword('yeni1234');

      await repo.signOut();
      final profile = await repo.signIn(email: 'a@b.com', password: 'yeni1234');
      expect(profile.displayName, 'Ali');
    });
  });
}
