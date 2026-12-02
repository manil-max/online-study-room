import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/core/prefs/app_prefs.dart';
import 'package:online_study_room/data/providers/auth_providers.dart';
import 'package:online_study_room/data/repositories/auth_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_auth_repository.dart';
import 'package:online_study_room/features/auth/auth_screen.dart';
import 'package:online_study_room/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WP-961: yeni şifreler en az 8 karakter; girişte eski 6 kuralı kalır ki
/// 6–7 karakterli mevcut hesaplar kilitlenmesin.

Future<InMemoryAuthRepository> _pump(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final auth = InMemoryAuthRepository();
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        authRepositoryProvider.overrideWithValue(auth),
      ],
      child: const MaterialApp(
        locale: Locale('tr'),
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        home: AuthScreen(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return auth;
}

void main() {
  test('sabitler: yeni 8, giris 6 (sunucu 6 degismedi)', () {
    expect(kMinNewPasswordLength, 8);
    expect(kMinSignInPasswordLength, 6);
  });

  testWidgets('kayitta 7 karakterlik sifre reddedilir', (tester) async {
    await _pump(tester);
    await tester.ensureVisible(find.text('Hesabın yok mu? Kayıt ol'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hesabın yok mu? Kayıt ol'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Şifre'),
      '1234567',
    );
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Kayıt ol'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Kayıt ol'));
    await tester.pumpAndSettle();
    expect(find.text('Şifre en az 8 karakter olmalı.'), findsOneWidget);
  });

  testWidgets('6 karakterli MEVCUT hesap girisde engellenmez', (tester) async {
    final auth = await _pump(tester);
    await auth.signUp(
      email: 'eski@okul.com',
      password: '123456',
      displayName: 'Eski Hesap',
    );
    await auth.signOut();
    await tester.pumpAndSettle();

    await tester.enterText(
      find.widgetWithText(TextFormField, 'E-posta'),
      'eski@okul.com',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Şifre'),
      '123456',
    );
    await tester.ensureVisible(find.widgetWithText(FilledButton, 'Giriş yap'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Giriş yap'));
    await tester.pumpAndSettle();

    expect(find.text('Şifre en az 8 karakter olmalı.'), findsNothing);
    expect(find.text('Şifre en az 6 karakter olmalı'), findsNothing);
    expect(auth.currentUserEmail, 'eski@okul.com');
  });
}
