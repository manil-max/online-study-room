// WP-946 — 30 kişilik grup ve çoklu kamp ateşi.
//
// Sahip kararı (2026-12-02): özel grup 30 kişiye kadar. Tek ateşin başına en
// fazla 8 kişi oturur; 8'den kalabalık grupta yalnız aktifler (çalışan +
// molada) ateşe oturur, dengeli bölünür, çevrimdışılar "çadırda" sayılır.

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:online_study_room/data/models/presence.dart';
import 'package:online_study_room/data/models/profile.dart';
import 'package:online_study_room/data/providers/auth_providers.dart';
import 'package:online_study_room/data/providers/group_providers.dart';
import 'package:online_study_room/data/providers/presence_providers.dart';
import 'package:online_study_room/data/providers/study_providers.dart';
import 'package:online_study_room/features/classroom/widgets/campfire_layout.dart';
import 'package:online_study_room/features/classroom/widgets/campfire_scene.dart';
import 'package:online_study_room/features/classroom/widgets/campfire_split.dart';
import 'package:online_study_room/l10n/app_localizations.dart';

void main() {
  group('splitCampfires (birim)', () {
    List<int> ids(int n) => [for (var i = 0; i < n; i++) i];

    test('8 kişi ve altı: tek ateş, herkes başında (eski davranış)', () {
      final split = splitCampfires<int>(ids(8), isActive: (_) => false);
      expect(split.fires, [ids(8)]);
      expect(split.inTent, isEmpty);
      expect(split.isMultiFire, isFalse);
    });

    test('kalabalık grupta yalnız aktifler ateşe oturur', () {
      final split = splitCampfires<int>(ids(20), isActive: (i) => i < 5);
      expect(split.fires, [
        [0, 1, 2, 3, 4],
      ]);
      expect(split.inTent, hasLength(15));
      expect(split.isMultiFire, isTrue);
    });

    test('9 aktif 8+1 değil 5+4 oturur', () {
      final split = splitCampfires<int>(ids(12), isActive: (i) => i < 9);
      expect(split.fires.map((f) => f.length), [5, 4]);
    });

    test('30 aktif → 4 ateş, her ateş ≤ 8 ve dengeli', () {
      final split = splitCampfires<int>(ids(30), isActive: (_) => true);
      expect(split.fires.map((f) => f.length), [8, 8, 7, 7]);
      expect(split.fires.expand((f) => f), ids(30));
    });

    test('kimse aktif değilse tek boş ateş', () {
      final split = splitCampfires<int>(ids(15), isActive: (_) => false);
      expect(split.fires, [<int>[]]);
      expect(split.inTent, hasLength(15));
    });

    test('her aktif sayısı için ateş başına en fazla 8, fark en fazla 1', () {
      for (var n = 1; n <= 30; n++) {
        final chunks = balancedChunks(ids(n), kCampfireSeatsPerFire);
        final sizes = chunks.map((c) => c.length).toList();
        expect(sizes.reduce((a, b) => a + b), n);
        expect(sizes.every((s) => s <= kCampfireSeatsPerFire), isTrue);
        expect(
          sizes.reduce((a, b) => a > b ? a : b) -
              sizes.reduce((a, b) => a < b ? a : b),
          lessThanOrEqualTo(1),
        );
        expect(chunks.length, (n / kCampfireSeatsPerFire).ceil());
      }
    });

    test('görüntüleyenin ateşi bulunur; yoksa 0', () {
      final split = splitCampfires<int>(ids(12), isActive: (i) => i < 9);
      expect(campfireIndexOf<int>(split, (i) => i == 7), 1);
      expect(campfireIndexOf<int>(split, (i) => i == 11), 0);
    });
  });

  group('sahne (widget)', () {
    testWidgets('12 kişi, 9 aktif: iki ateş, çadır çipi, görüntüleyenin '
        'ateşiyle açılır', (tester) async {
      final members = [
        for (var i = 0; i < 12; i++)
          _profil('u$i', 'Uye ${'$i'.padLeft(2, '0')}'),
      ];
      final presence = [
        for (var i = 0; i < 9; i++)
          Presence(
            userId: 'u$i',
            status: PresenceStatus.studying,
            todaySeconds: 60,
            startedAt: DateTime(2026, 12, 2, 12),
          ),
      ];
      // Ad sırası: Uye 00..Uye 08 aktif → ateş 1: 00–04, ateş 2: 05–08.
      await tester.pumpWidget(
        _scene(members: members, presence: presence, viewer: members[7]),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('campfire-fires')), findsOneWidget);
      expect(find.text('Ateş 2/2'), findsOneWidget);
      expect(find.text('3 kişi çadırda'), findsOneWidget);
      // Rozet grubun TOPLAM çalışan sayısını gösterir.
      expect(find.textContaining('9 ·'), findsWidgets);

      await tester.tap(find.byKey(const Key('campfire-previous-fire')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('Ateş 1/2'), findsOneWidget);

      await tester.tap(find.byKey(const Key('campfire-tent-chip')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('campfire-tent-sheet')), findsOneWidget);
      expect(find.text('Uye 11'), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('8 kişilik grup eskisi gibi tek ateş (çoklu kip yok)', (
      tester,
    ) async {
      final members = [for (var i = 0; i < 8; i++) _profil('u$i', 'Uye $i')];
      await tester.pumpWidget(
        _scene(members: members, presence: const [], viewer: members.first),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byKey(const Key('campfire-fires')), findsNothing);
      expect(find.byKey(const Key('campfire-tent-chip')), findsNothing);

      await tester.pumpWidget(const SizedBox());
    });
  });

  test('0147 sunucu sınırı istemci sabitleriyle aynı', () {
    final sql = File(
      '../supabase/migrations/0147_group_member_limit_30.sql',
    ).readAsStringSync();
    expect(sql, contains('check (member_limit between 2 and 30)'));
    expect(
      sql,
      contains("check (visibility = 'private' or member_limit <= 8)"),
    );
    expect(sql, contains('public_group_member_limit'));
    expect(
      sql,
      contains('create or replace function public.create_group_with_access('),
    );
    expect(
      sql,
      contains('create or replace function public.update_group_access('),
    );
  });
}

Profile _profil(String id, String ad) => Profile(
  id: id,
  displayName: ad,
  animal: 'rabbit',
  createdAt: DateTime(2026, 1, 1),
);

Widget _scene({
  required List<Profile> members,
  required List<Presence> presence,
  required Profile viewer,
}) {
  return ProviderScope(
    overrides: [
      authStateProvider.overrideWith((ref) => Stream.value(viewer)),
      groupMembersProvider.overrideWith((ref) => Stream.value(members)),
      groupPresenceProvider.overrideWith((ref) => Stream.value(presence)),
      groupTodaySecondsProvider.overrideWithValue({
        for (final m in members) m.id: 60,
      }),
    ],
    child: MaterialApp(
      locale: const Locale('tr'),
      localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: true),
        child: child!,
      ),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 400,
            height: kCampfireSceneHeight,
            child: CampfireScene(clock: () => DateTime(2026, 12, 2, 12, 30)),
          ),
        ),
      ),
    ),
  );
}
