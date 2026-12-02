import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/data/models/global_timer.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_global_timer_repository.dart';

void main() {
  test('V2 command is idempotent and start has a versioned snapshot', () async {
    final repo = InMemoryGlobalTimerRepository();
    final first = await repo.applyCommand(
      commandId: 'cmd-1',
      deviceId: 'device-1',
      action: 'start',
    );
    final retry = await repo.applyCommand(
      commandId: 'cmd-1',
      deviceId: 'device-1',
      action: 'start',
    );
    expect(first.stateVersion, 1);
    expect(first.run?.status, 'running');
    expect(retry.stateVersion, first.stateVersion);
  });

  test('stop clears the V2 run without touching a legacy model', () async {
    final repo = InMemoryGlobalTimerRepository();
    final started = await repo.applyCommand(
      commandId: 'cmd-1',
      deviceId: 'device-1',
      action: 'start',
    );
    final stopped = await repo.applyCommand(
      commandId: 'cmd-2',
      deviceId: 'device-1',
      action: 'stop',
      runId: started.run!.id,
      expectedRunRevision: started.run!.revision,
    );
    expect(stopped.run, isNull);
    expect(stopped.stateVersion, 2);
  });

  test(
    'foreground planner mirrors only a complete remote running snapshot',
    () {
      final directive = planGlobalTimerForegroundApply(
        snapshot: GlobalTimerSnapshot(
          stateVersion: 4,
          serverTime: DateTime.utc(2026, 7, 26),
          run: GlobalTimerRun(
            id: 'run-1',
            status: 'running',
            revision: 2,
            effectiveStartedAt: DateTime.utc(2026, 7, 26),
          ),
        ),
        localRunning: false,
        localIsMirror: false,
        localMirrorRunId: null,
      );
      expect(directive.kind, GlobalTimerForegroundDirectiveKind.mirrorStart);
    },
  );

  test('remote stop cannot close a normal local timer', () {
    final directive = planGlobalTimerForegroundApply(
      snapshot: GlobalTimerSnapshot(
        stateVersion: 5,
        serverTime: DateTime.utc(2026, 7, 26),
      ),
      localRunning: true,
      localIsMirror: false,
      localMirrorRunId: null,
    );
    expect(directive.kind, GlobalTimerForegroundDirectiveKind.deferred);
  });
  group('WP-944: uzaktan durdurulan sahip koşu', () {
    GlobalTimerSnapshot snap({GlobalTimerRun? run}) => GlobalTimerSnapshot(
      stateVersion: 7,
      serverTime: DateTime.utc(2026, 12, 2, 12),
      run: run,
    );

    test('tabletin onaylı koşusu sunucuda bitti → ownerStop', () {
      final directive = planGlobalTimerForegroundApply(
        snapshot: snap(),
        localRunning: true,
        localIsMirror: false,
        localMirrorRunId: null,
        localOwnRunId: 'run-tablet',
      );
      expect(directive.kind, GlobalTimerForegroundDirectiveKind.ownerStop);
    });

    test('sunucuda başka koşu çalışıyor → sahip koşu yine kapanır', () {
      final directive = planGlobalTimerForegroundApply(
        snapshot: snap(
          run: GlobalTimerRun(
            id: 'run-phone',
            status: 'running',
            revision: 1,
            effectiveStartedAt: DateTime.utc(2026, 12, 2, 12),
          ),
        ),
        localRunning: true,
        localIsMirror: false,
        localMirrorRunId: null,
        localOwnRunId: 'run-tablet',
      );
      expect(directive.kind, GlobalTimerForegroundDirectiveKind.ownerStop);
    });

    test('aynı koşu hâlâ çalışıyor → dokunulmaz', () {
      final directive = planGlobalTimerForegroundApply(
        snapshot: snap(
          run: GlobalTimerRun(
            id: 'run-tablet',
            status: 'running',
            revision: 2,
            effectiveStartedAt: DateTime.utc(2026, 12, 2, 12),
          ),
        ),
        localRunning: true,
        localIsMirror: false,
        localMirrorRunId: null,
        localOwnRunId: 'run-tablet',
      );
      expect(directive.kind, GlobalTimerForegroundDirectiveKind.deferred);
    });

    test('henüz yayınlanmamış yeni yerel koşu (kimlik yok) kapanmaz', () {
      for (final id in [null, '', '  ']) {
        final directive = planGlobalTimerForegroundApply(
          snapshot: snap(),
          localRunning: true,
          localIsMirror: false,
          localMirrorRunId: null,
          localOwnRunId: id,
        );
        expect(directive.kind, GlobalTimerForegroundDirectiveKind.deferred);
      }
    });
  });
}
