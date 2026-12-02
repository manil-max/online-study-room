// WP-942: KVKK m.10 aydınlatması hesap açılmadan önce görünür ve kayıtta 13 yaş
// beyanı zorunludur. "Kabul ediyorum" kutusu bilerek yoktur (Kurul 2026/347).
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/core/prefs/app_prefs.dart';
import 'package:online_study_room/features/auth/auth_screen.dart';
import 'package:online_study_room/features/profile/legal_documents.dart';
import 'package:online_study_room/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

late SharedPreferences _prefs;

Widget _app() => ProviderScope(
  overrides: [sharedPreferencesProvider.overrideWithValue(_prefs)],
  child: MaterialApp(
    locale: const Locale('tr'),
    localizationsDelegates: AppLocalizations.localizationsDelegates,
    supportedLocales: AppLocalizations.supportedLocales,
    home: const AuthScreen(),
  ),
);

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    _prefs = await SharedPreferences.getInstance();
  });

  Future<void> pumpAuth(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 3200);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
  }

  Future<void> openRegister(WidgetTester tester) async {
    await tester.tap(find.text('Hesabın yok mu? Kayıt ol'));
    await tester.pumpAndSettle();
  }

  testWidgets('WP-967: açıklama paragrafı yok, bağlantılar giriş ekranında görünür', (
    tester,
  ) async {
    await pumpAuth(tester);

    expect(find.byKey(const Key('auth-legal-notice')), findsNothing);
    expect(find.textContaining('yurt dışındaki'), findsNothing);
    expect(find.byKey(const Key('auth-privacy-link')), findsOneWidget);
    expect(find.byKey(const Key('auth-terms-link')), findsOneWidget);
    expect(find.byKey(const Key('auth-age-declaration')), findsNothing);
  });

  testWidgets('aydınlatma metni oturum açmadan okunabilir', (tester) async {
    await pumpAuth(tester);

    await tester.tap(find.byKey(const Key('auth-privacy-link')));
    await tester.pumpAndSettle();

    expect(find.textContaining(LegalDocuments.controllerName), findsOneWidget);
  });

  testWidgets('yaş beyanı olmadan kayıt ilerlemez', (tester) async {
    await pumpAuth(tester);
    await openRegister(tester);

    expect(find.byKey(const Key('auth-age-declaration')), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Kayıt ol'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auth-age-declaration-error')), findsOneWidget);

    await tester.tap(find.byKey(const Key('auth-age-declaration')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('auth-age-declaration-error')), findsNothing);
  });

  test('aydınlatma metni KVKK m.10 başlıklarını taşır', () {
    final text = LegalDocuments.privacy(turkish: true);
    for (final expected in [
      LegalDocuments.controllerName,
      LegalDocuments.contactEmail,
      'hukuki sebep',
      'Yurt dışına aktarım',
      'Supabase',
      'Firebase',
      'Resend',
      'Saklama süreleri',
      'Haklarınız',
      '30 gün',
      'Kurulu',
    ]) {
      expect(text, contains(expected));
    }
  });
}
