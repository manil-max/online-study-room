// WP-947 — 30 kişilik grupta dürtme yağmuru (sunucu `0149` ile parite).
//
//   * aynı kişiye bekleme 60 dk,
//   * gönderen saatte en fazla 5 dürtme,
//   * alıcı saatte en fazla 3 dürtme alır; fazlası sessizce düşer,
//   * istemci tercihi "dürtmeleri seyrek göster": saatte en fazla 1 bildirim.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/core/notifications/app_push_notification_service.dart';
import 'package:online_study_room/core/notifications/notification_preferences.dart';
import 'package:online_study_room/data/models/profile.dart';
import 'package:online_study_room/data/repositories/in_memory/in_memory_nudge_repository.dart';
import 'package:online_study_room/data/repositories/nudge_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

Profile _p(String id) =>
    Profile(id: id, displayName: 'Uye $id', createdAt: DateTime(2026));

void main() {
  test('sabitler sunucuyla aynı', () {
    expect(kNudgeCooldown, const Duration(minutes: 60));
    expect(kNudgeSenderHourlyLimit, 5);
    expect(kNudgeRecipientHourlyLimit, 3);
    final sql = File(
      '../supabase/migrations/0149_nudge_crowd_limits.sql',
    ).readAsStringSync();
    expect(sql, contains("interval '60 minutes'"));
    expect(sql, contains("raise exception 'nudge_sender_limit'"));
    expect(sql, contains(') >= 5 then'));
    expect(sql, contains(') >= 3 then'));
  });

  test('gönderen saatte 6. dürtmede senderLimit alır', () async {
    final repo = InMemoryNudgeRepository();
    addTearDown(repo.dispose);
    final ada = _p('ada');
    for (var i = 0; i < kNudgeSenderHourlyLimit; i++) {
      await repo.sendNudge(groupId: 'g', sender: ada, recipient: _p('r$i'));
    }
    await expectLater(
      repo.sendNudge(groupId: 'g', sender: ada, recipient: _p('r9')),
      throwsA(
        isA<NudgeException>().having(
          (e) => e.code,
          'code',
          NudgeErrorCode.senderLimit,
        ),
      ),
    );
  });

  test('alıcı saatte 3 dürtme alır, 4. sessizce düşer', () async {
    final repo = InMemoryNudgeRepository();
    addTearDown(repo.dispose);
    final ece = _p('ece');
    for (var i = 0; i < 5; i++) {
      // Gönderen başarı görür (hata yok).
      await repo.sendNudge(groupId: 'g', sender: _p('s$i'), recipient: ece);
    }
    final received = await repo.watchReceivedNudges('ece').first;
    expect(received, hasLength(kNudgeRecipientHourlyLimit));
  });

  group('dürtmeleri seyrek göster (cihaz)', () {
    test('kapalıyken her dürtme gösterilir', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final t = DateTime.utc(2026, 12, 2, 12);
      expect(await nudgeHourlyLimitAllows(prefs, now: t), isTrue);
      expect(await nudgeHourlyLimitAllows(prefs, now: t), isTrue);
    });

    test('açıkken saatte en fazla bir bildirim', () async {
      SharedPreferences.setMockInitialValues({
        NotificationPreferencesNotifier.kNudgeHourlyLimit: true,
      });
      final prefs = await SharedPreferences.getInstance();
      final t = DateTime.utc(2026, 12, 2, 12);
      expect(await nudgeHourlyLimitAllows(prefs, now: t), isTrue);
      expect(
        await nudgeHourlyLimitAllows(
          prefs,
          now: t.add(const Duration(minutes: 30)),
        ),
        isFalse,
      );
      expect(
        await nudgeHourlyLimitAllows(
          prefs,
          now: t.add(const Duration(minutes: 61)),
        ),
        isTrue,
      );
    });
  });
}
