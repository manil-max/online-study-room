import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/core/background/timer_v2_command_outbox.dart';
import 'package:online_study_room/core/notifications/timer_notification_service.dart';
import 'package:online_study_room/core/prefs/app_prefs.dart';
import 'package:online_study_room/data/models/global_timer.dart';
import 'package:online_study_room/data/models/study_session.dart';
import 'package:online_study_room/data/providers/auth_providers.dart';
import 'package:online_study_room/data/providers/global_timer_providers.dart';
import 'package:online_study_room/data/providers/group_providers.dart';
import 'package:online_study_room/data/providers/study_providers.dart';
import 'package:online_study_room/data/repositories/global_timer_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_auth_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_group_repository.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_study_repository.dart';
import 'package:online_study_room/features/android_widgets/android_widget_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// WP-944 — şikayet: "Tabletten süreyi açınca ve telefondan kapatınca
/// tabletten süre kapanmıyor ve devam ediyor."
///
/// Üretim kanıtı (1 Ara): tablet 10:06 başlattı, telefon 10:10 durdurdu,
/// tablet 11:35'e kadar aktı ve 88 dk oturum yazıldı. Sunucu snapshot'ı "koşu
/// yok" diyordu; tablet ise koşunun sahibi olduğu için bunu `deferred` geçti.

/// Telefonun koşuyu çoktan durdurduğu sunucu.
class _StoppedServer implements GlobalTimerRepository {
  final acks = <String>[];

  @override
  Future<GlobalTimerSnapshot> fetchSnapshot({String? deviceId}) async =>
      GlobalTimerSnapshot(stateVersion: 9, serverTime: DateTime.now().toUtc());

  @override
  Future<GlobalTimerSnapshot> applyCommand({
    required String commandId,
    required String deviceId,
    required String action,
    String? runId,
    int? expectedRunRevision,
    DateTime? clientOccurredAt,
    Map<String, Object?> payload = const {},
  }) async {
    if (action == 'heartbeat') {
      // Sunucunun gerçek cevabı (0101 migration): durmuş koşuya heartbeat.
      throw Exception('PostgrestException: global_timer_run_not_active');
    }
    return GlobalTimerSnapshot(
      stateVersion: 10,
      serverTime: DateTime.now().toUtc(),
      resultCode: 'already_stopped',
    );
  }

  @override
  Future<GlobalTimerSnapshot> acknowledge({
    required String deviceId,
    required int stateVersion,
    required String status,
    String? runId,
    int? runRevision,
    String? errorCode,
  }) async {
    acks.add(status);
    return GlobalTimerSnapshot(
      stateVersion: stateVersion,
      serverTime: DateTime.now().toUtc(),
    );
  }
}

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

typedef _Tablet = ({
  ProviderContainer container,
  InMemoryStudyRepository study,
  String userId,
  _StoppedServer server,
});

Future<_Tablet> _tablet({
  required DateTime startedAt,
  DateTime? lastAliveAt,
  String? ownRunId = 'run-tablet',
}) async {
  SharedPreferences.setMockInitialValues({
    'timer_active_started_at': startedAt.toIso8601String(),
    'timer_active_started_at_ms': startedAt.millisecondsSinceEpoch,
    'timer_active_mode': 'stopwatch',
    'timer_active_phase': 'work',
    'timer_fg_mode': 'running',
    globalTimerDeviceIdKey: 'device-tablet',
    TimerV2CommandEnvelope.runIdKey: ?ownRunId,
    if (ownRunId != null) TimerV2CommandEnvelope.runRevisionKey: '1',
    if (ownRunId != null && lastAliveAt != null)
      GlobalTimerCoordinator.lastAliveKey:
          '$ownRunId|${lastAliveAt.toUtc().toIso8601String()}',
  });
  final prefs = await SharedPreferences.getInstance();
  final auth = InMemoryAuthRepository();
  final user = await auth.signUp(
    email: 'tablet@ornek.com',
    password: '123456',
    displayName: 'Tablet QA',
  );
  final study = InMemoryStudyRepository();
  final server = _StoppedServer();
  final container = ProviderContainer(
    overrides: [
      sharedPreferencesProvider.overrideWithValue(prefs),
      authRepositoryProvider.overrideWithValue(auth),
      groupRepositoryProvider.overrideWithValue(InMemoryGroupRepository()),
      studyRepositoryProvider.overrideWithValue(study),
      globalTimerModeProvider.overrideWithValue(
        GlobalTimerMode.foregroundMirror,
      ),
      globalTimerRepositoryProvider.overrideWithValue(server),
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
  await container.read(authStateProvider.future);
  return (container: container, study: study, userId: user.id, server: server);
}

Future<void> _settle(ProviderContainer c) async {
  for (var i = 0; i < 60; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 10));
    if (!c.read(studyTimerProvider).isRunning) break;
  }
  await Future<void>.delayed(const Duration(milliseconds: 50));
}

Future<List<StudySession>> _sessions(_Tablet h) =>
    h.study.watchUserSessions(h.userId).first;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'telefon durdurdu: tablet FCM olmadan da durur, yalniz GERCEK sureyi yazar',
    () async {
      final now = DateTime.now();
      final h = await _tablet(
        startedAt: now.subtract(const Duration(minutes: 90)),
        // Son canlılık 85 dk önce: telefon o civarda durdurdu.
        lastAliveAt: now.subtract(const Duration(minutes: 85)),
      );
      h.container.listen(studyTimerProvider, (_, _) {});
      await _settle(h.container);

      final state = h.container.read(studyTimerProvider);
      expect(state.isRunning, isFalse, reason: 'tablet akmaya devam etmemeli');
      expect(state.globalTimerStoppedRemotelyAt, isNotNull);
      expect(h.server.acks, contains('native_applied'));

      final sessions = await _sessions(h);
      expect(sessions, hasLength(1));
      final minutes = sessions.single.durationSeconds / 60;
      // 5 dk canlı + en fazla bir heartbeat aralığı (1 dk). 90 dk DEĞİL.
      expect(minutes, inInclusiveRange(5, 6.1));

      final prefs = h.container.read(sharedPreferencesProvider);
      expect(prefs.getString(TimerV2CommandEnvelope.runIdKey), isNull);
    },
  );

  test('canlilik kaniti yoksa en fazla baslangic + 1 dk yazilir', () async {
    final h = await _tablet(
      startedAt: DateTime.now().subtract(const Duration(minutes: 30)),
    );
    h.container.listen(studyTimerProvider, (_, _) {});
    await _settle(h.container);

    expect(h.container.read(studyTimerProvider).isRunning, isFalse);
    final sessions = await _sessions(h);
    expect(sessions, hasLength(1));
    expect(sessions.single.durationSeconds, lessThanOrEqualTo(61));
  });

  test('sunucuya henuz ulasmamis yerel kosu (kimlik yok) KAPANMAZ', () async {
    final h = await _tablet(
      startedAt: DateTime.now().subtract(const Duration(seconds: 5)),
      ownRunId: null,
    );
    h.container.listen(studyTimerProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 300));

    expect(h.container.read(studyTimerProvider).isRunning, isTrue);
    expect(await _sessions(h), isEmpty);
  });

  test('heartbeat "kosu yok" hatasini runNotActive olarak bildirir', () async {
    final h = await _tablet(
      startedAt: DateTime.now().subtract(const Duration(minutes: 3)),
    );
    final result = await h.container
        .read(globalTimerCoordinatorProvider)
        .heartbeat();
    expect(result, GlobalTimerHeartbeatResult.runNotActive);
  });
}
