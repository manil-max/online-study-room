// WP-965 — projection kipinde (WP-963b varsayılanı) presence yazımı groupId'siz
// gider: sunucu kişinin bütün gruplarına kendisi yayar. Offline-first cache
// ise yerel iyimser satırı yalnız groupId varsa yazıyordu
// (`offline_cache_store.dart` upsertCachedPresence). Çevrimdışıyken
// durdurulan sayaçta kişinin kendi kamp ateşi koltuğu, sunucudan gelmiş son
// "çalışıyor" satırının lease'i (~100 sn) dolana kadar dolu kalıyordu.

import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/data/models/presence.dart';
import 'package:online_study_room/data/repositories/offline/offline_cache_store.dart';
import 'package:online_study_room/data/repositories/offline/offline_first_presence_repository.dart';
import 'package:online_study_room/data/repositories/presence_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _OfflineRemote implements PresenceRepository {
  @override
  Future<void> setPresence(Presence presence) async =>
      throw StateError('offline');

  @override
  Future<void> heartbeatPresence(Presence presence) async =>
      throw StateError('offline');

  @override
  Stream<List<Presence>> watchGroupPresence(String groupId) =>
      Stream.error(StateError('offline'));

  @override
  Future<PresenceSyncStatus> readSyncStatus() async =>
      const PresenceSyncStatus(pendingCount: 0);
}

Presence _serverRow(String userId, String groupId, DateTime now) => Presence(
  userId: userId,
  groupId: groupId,
  status: PresenceStatus.studying,
  startedAt: now.subtract(const Duration(minutes: 20)),
  todaySeconds: 1200,
  updatedAt: now,
  leaseExpiresAt: now.add(const Duration(seconds: 100)),
);

Future<OfflineCacheStore> _seededCache(DateTime now) async {
  SharedPreferences.setMockInitialValues({});
  final cache = OfflineCacheStore(await SharedPreferences.getInstance());
  // Son çevrimiçi anda sunucudan gelmiş iki grup: ben ikisinde de çalışıyorum.
  await cache.saveGroupPresence('g1', [
    _serverRow('me', 'g1', now),
    _serverRow('ayse', 'g1', now),
  ]);
  await cache.saveGroupPresence('g2', [_serverRow('me', 'g2', now)]);
  return cache;
}

Presence _projectionStop() => Presence(
  userId: 'me',
  groupId: null, // projection: sunucu gruplara kendisi yayar
  status: PresenceStatus.offline,
  startedAt: null,
  todaySeconds: 1200,
  updatedAt: DateTime.now(),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    '🔴 projection: çevrimdışı durdurmada kendi koltuğum her grupta boşalır',
    () async {
      final now = DateTime.now();
      final cache = await _seededCache(now);
      final repo = OfflineFirstPresenceRepository(
        remote: _OfflineRemote(),
        cache: cache,
      );

      await repo.setPresence(_projectionStop());

      for (final g in ['g1', 'g2']) {
        final mine = (await cache.readGroupPresence(g))!.singleWhere(
          (p) => p.userId == 'me',
        );
        expect(
          mine.status,
          PresenceStatus.offline,
          reason: '$g: koltuk lease dolana kadar "çalışıyor" kalıyordu',
        );
        expect(mine.groupId, g, reason: 'satır grubuna bağlı kalmalı');
        expect(
          mine.leaseExpiresAt,
          isNull,
          reason: 'eski sunucu lease\'i yerel satırı canlı tutmamalı',
        );
      }
      final ayse = (await cache.readGroupPresence('g1'))!.singleWhere(
        (p) => p.userId == 'ayse',
      );
      expect(ayse.status, PresenceStatus.studying, reason: 'başkasına dokunma');
      // Sunucuya yine groupId'siz gitmek üzere kuyrukta.
      expect((await cache.readPendingPresence()).single.groupId, isNull);
    },
  );

  test('🔴 projection: açık kamp ateşi akışı değişikliği hemen görür', () async {
    final now = DateTime.now();
    final cache = await _seededCache(now);
    final repo = OfflineFirstPresenceRepository(
      remote: _OfflineRemote(),
      cache: cache,
    );
    final seen = <List<Presence>>[];
    final sub = repo.watchGroupPresence('g1').listen(seen.add);
    addTearDown(sub.cancel);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    seen.clear();

    await repo.setPresence(_projectionStop());
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(seen, isNotEmpty, reason: 'yerel yayın yalnız groupId varsa vardı');
    expect(
      seen.last.singleWhere((p) => p.userId == 'me').status,
      PresenceStatus.offline,
    );
  });
}
