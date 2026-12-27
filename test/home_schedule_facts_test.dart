import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/home/schedule_facts.dart';

import 'package:journal/data/store.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const b1 = BellSlot(start: 500, end: 600);
  const b2 = BellSlot(start: 610, end: 710);
  const b3 = BellSlot(start: 740, end: 840);
  test(
    'частично известные звонки не утверждают начало, окно или конец дня',
    () {
      const middle = BellProfile(slots: {2: b2});
      const numbers = [1, 2, 3];
      for (final m in [499, 500, 609, 710, 900]) {
        expect(homeDayClock(middle, numbers, m).phase, DayPhase.none);
      }
      for (final m in [610, 700, 709]) {
        expect(homeDayClock(middle, numbers, m).phase, DayPhase.lesson);
        expect(homeDayClock(middle, numbers, m).pair, 2);
      }
      const ends = BellProfile(slots: {1: b1, 3: b3});
      expect(homeDayClock(ends, numbers, 620).phase, DayPhase.none);
      expect(homeDayClock(ends, [1, 3], 620).phase, DayPhase.gap);
      expect(homeDayClock(ends, numbers, 490).phase, DayPhase.before);
      const all = BellProfile(slots: {1: b1, 2: b2, 3: b3});
      expect(homeDayClock(all, numbers, 840).phase, DayPhase.after);
      expect(homeDayClock(all, numbers, 600).phase, DayPhase.gap);
    },
  );
  test('успешный пустой день, непроверенные данные и другая идентичность различаются', () {
    final day = DateTime(2026, 12, 22);
    DaySchedule schedule(
      List<LessonSlot> slots, {
      String group = '6312',
      DateTime? date,
    }) => DaySchedule(
      date: date ?? day,
      group: group,
      slots: slots,
      fetchedAt: day,
    );
    DayState? facts(DayState s) => homeScheduleFacts(s, day, '6312');
    final empty = facts(DayState(DayStatus.ok, schedule: schedule([])));
    expect(empty?.status, DayStatus.dayOff);
    expect(empty?.reason, isNull);
    final stale = facts(
      DayState(
        DayStatus.ok,
        schedule: schedule([]),
        fromCache: true,
        note: 'Нет сети',
      ),
    );
    expect(stale?.fromCache, isTrue);
    expect(stale?.showNote, isTrue);
    expect(facts(const DayState(DayStatus.ok))?.status, DayStatus.error);
    expect(
      facts(DayState(DayStatus.ok, schedule: schedule([], group: '8888')))
          ?.status,
      DayStatus.error,
    );
    expect(
      facts(
        DayState(
          DayStatus.ok,
          schedule: schedule([], date: DateTime(2026, 12, 23)),
        ),
      )?.status,
      DayStatus.error,
    );
    expect(
      facts(
        DayState(
          DayStatus.ok,
          schedule: schedule([const LessonSlot(number: 1, entries: [])]),
        ),
      )?.status,
      DayStatus.error,
    );
    const valid = LessonSlot(
      number: 2,
      entries: [LessonEntry(subject: 'Физика', room: '', teacher: '')],
    );
    const blank = LessonSlot(
      number: 2,
      entries: [LessonEntry(subject: '  ', room: '103', teacher: '')],
    );
    for (final invalid in [
      [valid, valid],
      [blank],
    ]) {
      expect(
        facts(DayState(DayStatus.ok, schedule: schedule(invalid)))?.status,
        DayStatus.error,
      );
    }
    for (final status in [
      DayStatus.offline,
      DayStatus.noGroup,
      DayStatus.notPublished,
      DayStatus.archiveUnavailable,
      DayStatus.error,
    ]) {
      expect(facts(DayState(status))?.status, status);
    }
  });
  testWidgets(
    'реальная карточка не объявляет конец дня и сохраняет таймер известной пары',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final repo = ScheduleRepo(store);
      const profile = BellProfile(slots: {2: BellSlot(start: 610, end: 710)});
      final slots = [
        for (int n = 1; n <= 3; n++)
          LessonSlot(
            number: n,
            entries: [
              LessonEntry(subject: 'Предмет $n', room: '10$n', teacher: ''),
            ],
          ),
      ];
      Future<void> draw(int minute) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('default', Brightness.light),
            home: StoreScope(
              store: store,
              repo: repo,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: DayCard(
                    now: DateTime(2026, 12, 22, 0, minute),
                    slots: slots,
                    profile: profile,
                    store: store,
                    header: (_, _) => const SizedBox(),
                    onOpenDay: () {},
                    viewportHeight: 812,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(DayBar), findsNothing);
        expect(find.text('День завершён'), findsNothing);
        expect(find.text('Пары закончились'), findsNothing);
        expect(find.textContaining('ещё 1 пара · до'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      await draw(600);
      expect(find.text('Первая пара'), findsNothing);
      expect(find.text('Расписание на сегодня'), findsOneWidget);
      await draw(650);
      expect(find.text('Идёт сейчас'), findsOneWidget);
      expect(find.text('Предмет 2'), findsOneWidget);
      // The following unknown lesson is valid; giving it a made-up time is not.
      expect(find.text('Следующая пара'), findsOneWidget);
      await draw(715);
      expect(find.text('Расписание на сегодня'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
}
