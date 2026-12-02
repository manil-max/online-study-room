// WP-957 — okul testinden çıkan küçük arayüz düzeltmeleri.
//
// Her blok bir maddeyi ölçer; "widget var" değil, davranış iddiası.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:online_study_room/core/prefs/app_prefs.dart';
import 'package:online_study_room/core/tour/tour_controller.dart';
import 'package:online_study_room/core/tour/tour_models.dart';
import 'package:online_study_room/core/tour/tour_prefs.dart';
import 'package:online_study_room/data/models/profile.dart';
import 'package:online_study_room/data/models/study_group.dart';
import 'package:online_study_room/data/providers/auth_providers.dart';
import 'package:online_study_room/data/providers/group_providers.dart';
import 'package:online_study_room/features/classroom/classroom_screen.dart';
import 'package:online_study_room/features/classroom/widgets/campfire_split.dart';
import 'package:online_study_room/features/classroom/widgets/class_detail_screen.dart';
import 'package:online_study_room/features/profile/account_settings_screen.dart';
import 'package:online_study_room/l10n/app_localizations.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('1 — grup sınırı', () {
    test('sınırlar: gizli 30, herkese açık 8', () {
      expect(maxGroupMemberLimitFor(GroupVisibility.private), 30);
      expect(maxGroupMemberLimitFor(GroupVisibility.public), 8);
    });

    test('ipucu ve Üyeler başlığı sayıyla yazılır', () async {
      final tr = await AppLocalizations.delegate.load(const Locale('tr'));
      expect(tr.groupMemberLimitHint(30), 'En fazla 30 kişi');
      expect(
        membersHeaderText(tr, memberCount: 9, memberLimit: 30),
        'Üyeler · 9/30',
      );
      // Liste gelmeden uydurma sayı yok.
      expect(
        membersHeaderText(tr, memberCount: null, memberLimit: 30),
        tr.classroomUyeler,
      );
      final en = await AppLocalizations.delegate.load(const Locale('en'));
      expect(
        membersHeaderText(en, memberCount: 9, memberLimit: 30),
        'Members · 9/30',
      );
    });
  });

  group('2 — çadır listesi doğal sıralı', () {
    test('Öğrenci 4, Öğrenci 10dan önce gelir', () {
      final names = [
        'Öğrenci 10',
        'öğrenci 2',
        'Ali',
        'Öğrenci 4',
        'Öğrenci 1',
        'Öğrenci 11',
      ]..sort(naturalNameCompare);
      expect(names, [
        'Ali',
        'Öğrenci 1',
        'öğrenci 2',
        'Öğrenci 4',
        'Öğrenci 10',
        'Öğrenci 11',
      ]);
    });

    test('sıra kararlı: yalnız harf büyüklüğü farklıysa da tek sonuç', () {
      expect(naturalNameCompare('ali', 'Ali'), isNot(0));
      expect(naturalNameCompare('a1', 'a01'), isNot(0));
      expect(naturalNameCompare('x', 'x'), 0);
    });

    test('çadır, sıralı girişin sırasını korur', () {
      final members = List.generate(12, (i) => 'Öğrenci ${i + 1}')
        ..sort(naturalNameCompare);
      final split = splitCampfires<String>(
        members,
        isActive: (m) => m == 'Öğrenci 1',
      );
      expect(split.inTent.first, 'Öğrenci 2');
      expect(
        split.inTent.indexOf('Öğrenci 4'),
        lessThan(split.inTent.indexOf('Öğrenci 10')),
      );
    });
  });

  group('3 — hesap silme son tarihi', () {
    setUpAll(() async {
      await initializeDateFormatting('tr');
      await initializeDateFormatting('en');
    });

    test('yerel biçim, ham DateTime metni değil', () {
      final when = DateTime(2026, 12, 16, 17, 33, 13, 73);
      final tr = formatDeletionDeadline(when, 'tr');
      expect(tr, '16 Aralık 2026 17:33');
      expect(tr, isNot(contains('.073')));
      expect(formatDeletionDeadline(when, 'en'), 'December 16, 2026 17:33');
      expect(formatDeletionDeadline(null, 'tr'), '');
    });
  });

  group('4 — ilk "Atla" tüm turları kapatır', () {
    test('bayrak her turu görüldü sayar; sıfırlama geri getirir', () async {
      SharedPreferences.setMockInitialValues({'tour.home.v1.mehmet': true});
      final prefs = await SharedPreferences.getInstance();

      await markAllToursSkipped(prefs, userId: 'ayse');

      for (final id in ['home.v1', 'groups.v1', 'stats.v3', 'timer.v1']) {
        expect(tourSeen(prefs, storageId: id, userId: 'ayse'), isTrue);
      }
      // Aynı cihazdaki başka hesap etkilenmez.
      expect(
        tourSeen(prefs, storageId: 'groups.v1', userId: 'mehmet'),
        isFalse,
      );

      await resetToursForUser(prefs, userId: 'ayse');
      expect(tourSeen(prefs, storageId: 'groups.v1', userId: 'ayse'), isFalse);
    });

    test('controller.skip sonrası başka sekmenin turu başlamaz', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authStateProvider.overrideWith(
            (ref) => Stream.value(
              Profile(
                id: 'ayse',
                displayName: 'Ayşe',
                createdAt: DateTime(2026),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authStateProvider, (_, _) {});
      await container.read(authStateProvider.future);
      final controller = container.read(tourControllerProvider.notifier);

      TourDefinition tour(String id) => TourDefinition(
        id: id,
        version: 1,
        steps: const [
          TourStep(id: 'a', text: 'a'),
          TourStep(id: 'b', text: 'b'),
        ],
      );

      expect(
        controller.maybeStart(
          tour('home'),
          routeIsCurrent: true,
          appResumed: true,
        ),
        isTrue,
      );
      await controller.skip();

      for (final id in ['groups', 'stats', 'profile']) {
        expect(
          controller.maybeStart(
            tour(id),
            routeIsCurrent: true,
            appResumed: true,
          ),
          isFalse,
          reason: '$id turu Atla sonrası açılmamalı',
        );
      }
    });

    test('turu sonuna kadar izlemek diğer turları kapatmaz', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          authStateProvider.overrideWith(
            (ref) => Stream.value(
              Profile(
                id: 'ayse',
                displayName: 'Ayşe',
                createdAt: DateTime(2026),
              ),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);
      container.listen(authStateProvider, (_, _) {});
      await container.read(authStateProvider.future);
      final controller = container.read(tourControllerProvider.notifier);
      final home = TourDefinition(
        id: 'home',
        version: 1,
        steps: [TourStep(id: 'a', text: 'a')],
      );
      final groups = TourDefinition(
        id: 'groups',
        version: 1,
        steps: [TourStep(id: 'a', text: 'a')],
      );

      controller.maybeStart(home, routeIsCurrent: true, appResumed: true);
      await controller.next();

      expect(
        controller.maybeStart(groups, routeIsCurrent: true, appResumed: true),
        isTrue,
      );
    });
  });

  group('5 — boş Gruplar ekranı 800 px genişlikte ortalı', () {
    testWidgets('Grup oluştur düğmesi yatayda ortada', (tester) async {
      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({
        // Turlar ölçümü örtmesin.
        'tour.all-skipped.me-1': true,
      });
      final prefs = await SharedPreferences.getInstance();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            authStateProvider.overrideWith(
              (ref) => Stream.value(
                Profile(
                  id: 'me-1',
                  displayName: 'Ben',
                  createdAt: DateTime(2026),
                ),
              ),
            ),
            userGroupsProvider.overrideWith(
              (ref) => Stream.value(const <StudyGroup>[]),
            ),
          ],
          child: const MaterialApp(
            locale: Locale('tr'),
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            supportedLocales: AppLocalizations.supportedLocales,
            home: ClassroomScreen(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final tr = await AppLocalizations.delegate.load(const Locale('tr'));
      final create = find.text(tr.classroomGrupOlustur);
      expect(create, findsOneWidget);
      final screen = tester.getRect(find.byType(ClassroomScreen));
      // Metnin değil düğmenin tamamı: ikon metni sağa kaydırır.
      final button = tester.getRect(
        find.ancestor(
          of: create,
          matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
        ),
      );
      expect(
        (button.center.dx - screen.center.dx).abs(),
        lessThan(2),
        reason: 'düğme merkezi ${button.center.dx}, ekran ${screen.center.dx}',
      );
    });
  });
}
