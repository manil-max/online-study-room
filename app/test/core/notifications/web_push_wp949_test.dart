import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/core/config/firebase_push_config.dart';
import 'package:online_study_room/core/notifications/app_push_notification_service.dart';
import 'package:online_study_room/core/notifications/web_push_support.dart';
import 'package:online_study_room/data/providers/push_notification_providers.dart';
import 'package:online_study_room/data/repositories/supabase/supabase_push_registration_repository.dart';
import 'package:online_study_room/features/notifications/notification_center_screen.dart';
import 'package:online_study_room/l10n/app_localizations.dart';

/// WP-949: web (iPhone'da ana ekrana eklenmiş uygulama dahil) bildirimleri.
void main() {
  group('Firebase web seçenekleri', () {
    const android = FirebasePlatformValues(
      projectId: 'odak',
      apiKey: 'android-key',
      appId: '1:42:android:aa',
      messagingSenderId: '42',
    );
    const ios = FirebasePlatformValues(
      projectId: 'odak',
      apiKey: 'ios-key',
      appId: '1:42:ios:bb',
      messagingSenderId: '42',
      iosBundleId: 'com.manilmax.focuscamp',
    );
    const web = FirebasePlatformValues(
      projectId: 'odak',
      apiKey: 'web-key',
      appId: '1:42:web:cc',
      messagingSenderId: '42',
    );

    test(
      'web tam değerlerle web anahtarını kullanır, Android anahtarını değil',
      () {
        // iPhone'daki Safari'de defaultTargetPlatform iOS'tur; web yine kazanır.
        final options = FirebasePushConfig.optionsFor(
          isIos: true,
          android: android,
          ios: ios,
          isWeb: true,
          web: web,
        );
        expect(options.apiKey, 'web-key');
        expect(options.appId, '1:42:web:cc');
        expect(options.iosBundleId, isNull);
        expect(options.authDomain, 'odak.firebaseapp.com');
      },
    );

    test(
      'web değerleri yoksa push fail-closed kapalı (Android değerine düşmez)',
      () {
        expect(
          FirebasePushConfig.statusFor(
            isIos: false,
            android: android,
            ios: ios,
            isWeb: true,
          ),
          FirebasePushConfigStatus.notConfigured,
        );
        expect(
          () => FirebasePushConfig.optionsFor(
            isIos: false,
            android: android,
            ios: ios,
            isWeb: true,
          ),
          throwsStateError,
        );
      },
    );

    test('web dışında davranış aynı kalır', () {
      final options = FirebasePushConfig.optionsFor(
        isIos: false,
        android: android,
        ios: ios,
        web: web,
      );
      expect(options.apiKey, 'android-key');
      expect(options.authDomain, isNull);
    });
  });

  test('web cihazı sunucuya android olarak yazılır (iPhone Safari dahil)', () {
    expect(pushPlatformName(TargetPlatform.iOS, isWeb: true), 'android');
    expect(pushPlatformName(TargetPlatform.iOS, isWeb: false), 'ios');
  });

  test('web dışı platformda Web Push desteği yok', () {
    expect(webPushAvailable(), isFalse);
    expect(AppPushNotificationService.webServiceWorkerPath, 'push/sw.js');
  });

  group('WebPushPermissionCard', () {
    Future<_FakePushHealth> pump(
      WidgetTester tester,
      PushHealthState state, {
      bool isIos = true,
    }) async {
      final fake = _FakePushHealth(state);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [pushHealthProvider.overrideWith(() => fake)],
          child: MaterialApp(
            locale: const Locale('tr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: Scaffold(body: WebPushPermissionCard(isIosOverride: isIos)),
          ),
        ),
      );
      await tester.pump();
      return fake;
    }

    String note(WidgetTester tester) => tester
        .widget<Text>(find.byKey(const Key('web_push_permission_note')))
        .data!;

    testWidgets('iPhone Safari sekmesi: ana ekrana ekleme yolu, düğme yok', (
      tester,
    ) async {
      await pump(tester, _state(PushHealthReadiness.unsupported));
      expect(note(tester), contains('Ana Ekrana Ekle'));
      expect(find.byKey(const Key('web-push-enable')), findsNothing);
    });

    testWidgets('desteklemeyen masaüstü tarayıcı: ayrı açıklama', (
      tester,
    ) async {
      await pump(tester, _state(PushHealthReadiness.unsupported), isIos: false);
      expect(note(tester), contains('desteklemiyor'));
    });

    testWidgets('izin sorulmamış: düğme izin isteğini başlatır', (
      tester,
    ) async {
      final fake = await pump(
        tester,
        _state(PushHealthReadiness.permissionRequired),
      );
      await tester.tap(find.byKey(const Key('web-push-enable')));
      await tester.pump();
      expect(fake.asks, 1);
    });

    testWidgets('izin verilmiş: açık yazar, düğme yok', (tester) async {
      await pump(
        tester,
        _state(
          PushHealthReadiness.ready,
          permission: AppPushPermission.authorized,
        ),
      );
      expect(note(tester), contains('açık'));
      expect(find.byKey(const Key('web-push-enable')), findsNothing);
    });

    testWidgets('izin reddedilmiş: ayarlardan açma yolu, düğme yok', (
      tester,
    ) async {
      await pump(
        tester,
        _state(
          PushHealthReadiness.permissionRequired,
          permission: AppPushPermission.denied,
        ),
      );
      expect(note(tester), contains('ayarlarından'));
      expect(find.byKey(const Key('web-push-enable')), findsNothing);
    });

    testWidgets('yapılandırma yoksa düğme yok', (tester) async {
      await pump(tester, _state(PushHealthReadiness.notConfigured));
      expect(find.byKey(const Key('web-push-enable')), findsNothing);
    });
  });
}

PushHealthState _state(
  PushHealthReadiness readiness, {
  AppPushPermission permission = AppPushPermission.notDetermined,
}) => PushHealthState(
  readiness: readiness,
  snapshot: AppPushSnapshot(
    supported: readiness != PushHealthReadiness.unsupported,
    configStatus: FirebasePushConfigStatus.configured,
    initialized: true,
    permission: permission,
    notificationsEnabled: permission == AppPushPermission.authorized,
    hasToken: false,
  ),
);

class _FakePushHealth extends PushHealthController {
  _FakePushHealth(this._initial);

  final PushHealthState _initial;
  int asks = 0;

  @override
  PushHealthState build() => _initial;

  @override
  Future<void> requestPermissionAndSync() async => asks++;
}
