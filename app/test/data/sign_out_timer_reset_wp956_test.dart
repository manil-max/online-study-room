import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/core/notifications/timer_notification_service.dart';
import 'package:online_study_room/core/prefs/app_prefs.dart';
import 'package:online_study_room/data/providers/auth_providers.dart';
import 'package:online_study_room/data/providers/group_providers.dart';
import 'package:online_study_room/data/providers/study_providers.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_auth_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_group_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_study_repository.dart';
import 'package:online_study_room/features/android_widgets/android_widget_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WP-956 — okul testi: aynı cihazda hesap değişince önceki hesabın "bugün"
/// süresi (settling*) ve çalışan koşusu yeni hesaba geçiyordu.

class _NoopTimerNotificationService implements TimerNotificationGateway {
  const _NoopTimerNotificationService();
  @override
  Stream<TimerNotificationAction> get commands => const Stream.empty();
  @override
  Future<void> cancel() async {}
  @override
  Future<void> requestPermissionIfNeeded() async {}
}

class _NoopAndroidWidgetService implements AndroidWidgetGateway {
  const _NoopAndroidWidgetService();
  @override
  Future<void> refresh({Iterable<StudyHomeWidget>? widgets}) async {}
  @override
  Future<void> saveSnapshot(AndroidWidgetSnapshot snapshot) async {}
  @override
  Future<void> seedPlaceholder() async {}
}

typedef _Device = ({
  ProviderContainer container,
  InMemoryAuthRepository auth,
  InMemoryStudyRepository study,
  String userA,
});

/// A hesabı açık, sayacı [startedAt]'ten beri çalışan ortak bir cihaz.
Future<_Device> _sharedDevice(DateTime startedAt) async {
  SharedPreferences.setMockInitialValues({
    'timer_active_started_at': startedAt.toIso8601String(),
    'timer_active_started_at_ms': startedAt.millisecondsSinceEpoch,
    'timer_active_mode': 'stopwatch',
    'timer_active_phase': 'work',
    'timer_fg_mode': 'running',
  });
  final prefs = await SharedPreferences.getInstance();
  final auth = InMemoryAuthRepository();
  final a = await auth.signUp(
    email: 'a@okul.com',
    password: '123456',
    displayName: 'Öğrenci A',
  );
  final study = InMemoryStudyRepository();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authRepositoryProvider.overrideWithValue(auth),
      groupRepositoryProvider.overrideWithValue(InMemoryGroupRepository()),
      studyRepositoryProvider.overrideWithValue(study),
      timerNotificationServiceProvider.overrideWithValue(
        const _NoopTimerNotificationService(),
      ),
      androidWidgetServiceProvider.overrideWithValue(
        const _NoopAndroidWidgetService(),
      ),
    ],
  );
  addTearDown(container.dispose);
  container.listen(authStateProvider, (_, _) {});
  container.listen(studyTimerProvider, (_, _) {});
  await container.read(authStateProvider.future);
  await _pump();
  expect(container.read(studyTimerProvider).isRunning, isTrue);
  return (container: container, auth: auth, study: study, userA: a.id);
}

Future<void> _pump() => Future<void>.delayed(const Duration(milliseconds: 80));

Future<String> _switchToB(_Device d) async {
  await d.auth.signOut();
  await _pump();
  final b = await d.auth.signUp(
    email: 'b@okul.com',
    password: '123456',
    displayName: 'Öğrenci B',
  );
  await _pump();
  return b.id;
}

int _todayFor(ProviderContainer c) => todayDisplayTotalFor(
  recordedToday: 0, // B'nin hiç kaydı yok
  timer: c.read(studyTimerProvider),
  now: DateTime.now(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'çıkış düğmesi: A\'nın koşusu A\'ya yazılır, B\'nin bugünü 0 başlar',
    () async {
      final d = await _sharedDevice(
        DateTime.now().subtract(const Duration(minutes: 20)),
      );

      await d.container.read(studyTimerProvider.notifier).stopBeforeSignOut();
      await _pump();
      final aSessions = await d.study.watchUserSessions(d.userA).first;
      expect(
        aSessions,
        hasLength(1),
        reason: 'A\'nın 20 dakikası kaybolmamalı',
      );
      expect(aSessions.single.durationSeconds, greaterThanOrEqualTo(19 * 60));

      final userB = await _switchToB(d);
      final timer = d.container.read(studyTimerProvider);
      expect(timer.isRunning, isFalse);
      expect(
        timer.settlingSeconds,
        0,
        reason: 'A\'nın settling\'i B\'ye geçti',
      );
      expect(timer.settlingBaseline, 0);
      expect(timer.settlingDay, isNull);
      expect(_todayFor(d.container), 0);
      expect(await d.study.watchUserSessions(userB).first, isEmpty);
    },
  );

  test('çıkış düğmesiz (oturum düştü): A\'nın koşusu B\'ye taşınmaz', () async {
    final d = await _sharedDevice(
      DateTime.now().subtract(const Duration(minutes: 20)),
    );

    final userB = await _switchToB(d);
    final timer = d.container.read(studyTimerProvider);
    expect(
      timer.isRunning,
      isFalse,
      reason: 'B girince A\'nın sayacı akmaya devam ediyordu',
    );
    expect(timer.startedAt, isNull);
    expect(_todayFor(d.container), 0);

    final prefs = d.container.read(sharedPreferencesProvider);
    expect(prefs.getString('timer_active_started_at'), isNull);
    expect(prefs.getString('timer_fg_mode'), 'idle');

    // B durdur'a basarsa A'nın 20 dakikası B'ye yazılmamalı.
    await d.container.read(studyTimerProvider.notifier).stop();
    await _pump();
    expect(await d.study.watchUserSessions(userB).first, isEmpty);
  });
}
