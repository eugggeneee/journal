import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/home/rest_hero.dart';
import 'package:journal/ui/home/schedule_status.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(super.store, this.response);
  final DayState response;
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async => response;
}

void main() {
  for (final (status, branch) in [
    (DayStatus.ok, DayCard),
    (DayStatus.dayOff, HomeRestHero),
    (DayStatus.offline, HomeScheduleStatus),
  ]) {
    for (final theme in [1, 2]) {
      testWidgets(
        'Исходные показатели под героем: ${status.name}, тема $theme',
        (t) async {
          t.view.physicalSize = const Size(402, 874);
          t.view.devicePixelRatio = 1;
          addTearDown(t.view.reset);
          SharedPreferences.setMockInitialValues({
            'release.checked': DateTime.now().millisecondsSinceEpoch,
          });
          final store = await AppStore.load();
          store.settings
            ..onboarded = true
            ..group = '0000'
            ..themeMode = theme
            ..autoRefresh = false
            ..followThemeIcon = false
            ..haptics = false
            ..motion = 2;
          final day = DaySchedule(
            group: store.settings.group,
            date: studyDay(),
            fetchedAt: journalNow(),
            slots: const [
              LessonSlot(
                number: 1,
                entries: [
                  LessonEntry(subject: 'История', room: '', teacher: ''),
                ],
              ),
            ],
          );
          final response = DayState(
            status,
            schedule: status == DayStatus.ok ? day : null,
          );
          await t.pumpWidget(
            JournalApp(store: store, repo: _LocalRepo(store, response)),
          );
          await t.pumpAndSettle();
          expect(find.byType(branch), findsOneWidget);
          final hero = find.byType(HeroSurface);
          final originalHeight = t.getSize(hero).height;
          final first = find.byKey(const ValueKey('metric-tile-0'));
          final last = find.byKey(const ValueKey('metric-tile-2'));
          expect(find.descendant(of: hero, matching: first), findsOneWidget);

          await t.tap(find.byTooltip('Свернуть карточку'));
          await t.pumpAndSettle();
          final outer = t.getRect(hero);
          final row = t.getRect(first).expandToInclude(t.getRect(last));
          expect(find.descendant(of: hero, matching: first), findsNothing);
          expect(row.top - outer.bottom, closeTo(12, .001));
          expect(row.height, closeTo(86, .001));
          expect(row.left, closeTo(16, .001));
          expect(row.right, closeTo(386, .001));
          expect(outer.height, lessThan(originalHeight));
          for (var index = 0; index < 3; index++) {
            final tile = find.byKey(ValueKey('metric-tile-$index'));
            expect(tile.hitTestable(), findsOneWidget);
            expect(t.getSize(tile).height, row.height);
          }

          await t.tap(find.byTooltip('Развернуть карточку'));
          await t.pumpAndSettle();
          expect(find.descendant(of: hero, matching: first), findsOneWidget);
          expect(t.getSize(hero).height, originalHeight);
          expect(t.takeException(), isNull);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpAndSettle();
          await store.flushData();
          store.dispose();
        },
      );
    }
  }
}
