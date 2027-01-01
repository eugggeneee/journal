import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/app/record_day.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordsRepo extends ScheduleRepo {
  _RecordsRepo(super.store);
  final loads = <(String, String)>[];
  final pending = <String, Completer<DayState>>{};
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    final group = store.settings.group;
    loads.add((group, ymd(date)));
    if (pending[ymd(date)] case final c?) return c.future;
    return const DayState(DayStatus.dayOff);
  }

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

class _DelayedService extends ScheduleService {
  final pending = <(String, String), Completer<FetchResult>>{};
  final loads = <(String, String)>[];
  @override
  Future<FetchResult> fetch(DateTime date, String group) async {
    final key = (group, ymd(date));
    loads.add(key);
    return pending[key]?.future ?? const FetchResult(FetchStatus.offline);
  }
}

List<LessonSlot> _slots(String name) => [
  LessonSlot(
    number: 2,
    entries: [LessonEntry(subject: name, teacher: '', room: '201')],
  ),
];

void main() {
  test('Полночь в Минске, номер пары и однозначная привязка', () {
    final instant = DateTime.utc(2024, 12, 31, 21);
    final day = RecordDay(instant);
    expect(day.date, DateTime(2025, 1, 1));
    expect(RecordDay(DateTime(2024, 12, 31)).date, DateTime(2024, 12, 31));
    final absence = Absence(
      id: 'a',
      date: instant,
      lesson: 2,
      subject: 'Тест',
      hours: 2,
    );
    final request = RecordDay(instant, absence: absence);
    const entry = LessonEntry(subject: 'Тест', room: '1', teacher: '');
    const slot = LessonSlot(number: 2, entries: [entry]);
    expect(day.lessonIn([slot]), isNull);
    expect(request.lessonIn([slot]), 2);
    expect(request.lessonIn([slot, slot]), isNull);
    expect(
      request.lessonIn([
        const LessonSlot(number: 1, entries: [entry]),
      ]),
      isNull,
    );
    expect(
      request.lessonIn([
        const LessonSlot(number: 2, entries: [entry, entry]),
      ]),
      isNull,
    );
  });
  for (final (grades, date) in [
    (true, DateTime(2024, 12, 31)),
    (false, DateTime(2024, 12, 31)),
    (true, DateTime(2019, 12, 31)),
    (false, DateTime(2100, 1, 2)),
    (true, DateTime(1)),
    (false, DateTime(9999, 12, 31)),
  ]) {
    final section = grades ? 'Отметки' : 'Пропуски';
    testWidgets(
      '$section открывают дату записи ${ymd(date)}, отдельное редактирование и возврат',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..motion = 2
          ..haptics = false;
        const title = 'Геометрия';
        if (grades) {
          store.saveGrade(
            Grade(id: 'row', subject: title, value: 9, date: date),
          );
        } else {
          store.saveAbsence(
            Absence(id: 'row', date: date, lesson: 3, subject: title, hours: 2),
          );
        }
        final repo = _RecordsRepo(store);
        final pending = repo.pending[ymd(date)] = Completer<DayState>();
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(402, 874);
        addTearDown(t.view.reset);
        await t.pumpWidget(JournalApp(store: store, repo: repo));
        await t.pumpAndSettle();
        await t.tap(find.widgetWithText(NavigationDestination, section));
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Журнал').last);
        await t.tap(find.text('Журнал').last);
        await t.pumpAndSettle();
        final row = find.byKey(ValueKey(grades ? 'g-row' : 'a-row'));
        await t.scrollUntilVisible(
          row,
          200,
          scrollable: find
              .byWidgetPredicate(
                (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
              )
              .last,
        );
        await t.pumpAndSettle();
        final before = t.getTopLeft(row);
        await t.tap(find.descendant(of: row, matching: find.text(title)));
        await t.pump();
        await t.pump(const Duration(milliseconds: 30));
        expect(
          t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
          1,
        );
        expect(
          t.widget<SchedulePage>(find.byType(SchedulePage)).controller.selected,
          date,
        );
        expect(
          t
              .widgetList<DayView>(find.byType(DayView))
              .where((e) => e.visible)
              .single
              .date,
          date,
        );
        expect(
          repo.loads.where((entry) => entry == ('6312', ymd(date))),
          hasLength(1),
        );
        expect(find.byKey(const ValueKey('day-loading')), findsOneWidget);
        pending.complete(const DayState(DayStatus.error));
        await t.pumpAndSettle();
        expect(find.byKey(const ValueKey('day-error')), findsOneWidget);
        expect(
          t.widget<SchedulePage>(find.byType(SchedulePage)).controller.selected,
          date,
        );
        final retry = repo.pending[ymd(date)] = Completer<DayState>();
        await t.tap(find.text('Повторить'));
        await t.pump();
        expect(
          repo.loads.where((entry) => entry == ('6312', ymd(date))),
          hasLength(2),
        );
        retry.complete(
          DayState(
            DayStatus.ok,
            schedule: DaySchedule(
              group: '6312',
              date: date,
              fetchedAt: date,
              slots: const [
                LessonSlot(
                  number: 1,
                  entries: [
                    LessonEntry(subject: 'История', room: '106', teacher: ''),
                  ],
                ),
                LessonSlot(
                  number: 3,
                  entries: [
                    LessonEntry(subject: title, room: '201', teacher: ''),
                  ],
                ),
              ],
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('schedule-day-timeline')),
          findsOneWidget,
        );
        expect(
          t.widget<SchedulePage>(find.byType(SchedulePage)).controller.selected,
          date,
        );
        await t.tap(find.byTooltip('Календарь'));
        await t.pumpAndSettle();
        expect(
          find.byWidgetPredicate(
            (w) => w is CalendarDayCell && w.date == date && w.isStart,
          ),
          findsOneWidget,
        );
        if (date.year == 9999) {
          // The college day and the device date can differ around Minsk midnight.
          await t.tap(find.text('Сегодня'));
          await t.pumpAndSettle();
          expect(
            find.byWidgetPredicate(
              (w) =>
                  w is CalendarDayCell &&
                  sameDay(w.date, studyDay()) &&
                  w.isToday &&
                  w.isStart,
            ),
            findsOneWidget,
          );
          expect(
            find.text('Сегодня, ${shortDate(studyDay())}'),
            findsOneWidget,
          );
        }
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(t.getTopLeft(row), before);
        expect(
          t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
          grades ? 2 : 3,
        );
        expect(
          find.byTooltip(grades ? 'Изменить отметку' : 'Изменить пропуск'),
          findsOneWidget,
        );
        expect(
          grades ? store.grades.single.date : store.absences.single.date,
          date,
        );
        await t.tap(
          find.byTooltip(grades ? 'Изменить отметку' : 'Изменить пропуск'),
        );
        await t.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final grades in [true, false]) {
    testWidgets(
      'Последняя запись, смена группы и возврат из фона, отметки = $grades',
      (t) async {
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(402, 874);
        addTearDown(t.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..autoRefresh = false
          ..haptics = false
          ..motion = 0;
        final service = _DelayedService();
        final repo = ScheduleRepo(store, service: service);
        final first = DateTime(2024, 12, 31);
        final last = DateTime(2025, 1, 3);
        for (final (id, date) in [('first', first), ('last', last)]) {
          if (grades) {
            store.saveGrade(Grade(id: id, date: date, value: 8, subject: id));
          } else {
            store.saveAbsence(
              Absence(id: id, date: date, lesson: 2, subject: id, hours: 2),
            );
          }
        }
        final old = service.pending[('6312', ymd(first))] =
            Completer<FetchResult>();
        final former = service.pending[('6312', ymd(last))] =
            Completer<FetchResult>();
        final fresh = service.pending[('7312', ymd(last))] =
            Completer<FetchResult>();
        await t.pumpWidget(JournalApp(store: store, repo: repo));
        await t.pumpAndSettle();
        await t.tap(
          find.widgetWithText(
            NavigationDestination,
            grades ? 'Отметки' : 'Пропуски',
          ),
        );
        await t.pumpAndSettle();
        await t.ensureVisible(find.text('Журнал').last);
        await t.tap(find.text('Журнал').last);
        await t.pumpAndSettle();
        Future<void> open(String name) async {
          final row = find.byKey(ValueKey('${grades ? 'g' : 'a'}-$name'));
          await t.ensureVisible(row);
          await t.pump();
          await t.tap(find.descendant(of: row, matching: find.text(name)));
          await t.pump();
          await t.pump(const Duration(milliseconds: 32));
          await t.pump();
        }

        void check(DateTime date) {
          expect(
            t
                .widget<SchedulePage>(find.byType(SchedulePage))
                .controller
                .selected,
            date,
          );
          expect(
            t
                .widgetList<DayView>(find.byType(DayView))
                .where((d) => d.visible)
                .single
                .date,
            date,
          );
        }

        await open('first');
        check(first);
        expect(find.byKey(const ValueKey('day-loading')), findsOneWidget);
        final also = repo.load(first);
        expect(
          service.loads.where((item) => item == ('6312', ymd(first))),
          hasLength(1),
        );
        await t.binding.handlePopRoute();
        await t.pump();
        await t.pump(const Duration(milliseconds: 16));
        await open('last');
        check(last);
        expect(
          service.loads.where((item) => item == ('6312', ymd(last))),
          hasLength(1),
        );
        store.setGroup('7312');
        await t.pump();
        await t.pump();
        expect(
          service.loads.where((item) => item == ('7312', ymd(last))),
          hasLength(1),
        );
        fresh.complete(
          FetchResult(FetchStatus.ok, slots: _slots('Математика')),
        );
        await t.pumpAndSettle();
        check(last);
        former.complete(
          FetchResult(FetchStatus.ok, slots: _slots('Старая группа')),
        );
        old.complete(FetchResult(FetchStatus.ok, slots: _slots('Другая дата')));
        await also;
        await t.pumpAndSettle();
        check(last);
        expect(
          store
              .cachedSchedule('7312', last)
              ?.slots
              .single
              .entries
              .single
              .subject,
          'Математика',
        );
        expect(store.cachedSchedule('6312', first), isNull);
        expect(store.cachedSchedule('6312', last), isNull);
        expect(find.text('Старая группа'), findsNothing);
        expect(find.text('Другая дата'), findsNothing);
        expect(find.text('Математика'), findsWidgets);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
        await t.pump(const Duration(seconds: 30));
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await t.pumpAndSettle();
        check(last);
        final cached = await repo.load(last);
        expect(cached.fromCache, isTrue);
        expect(
          service.loads.where((item) => item == ('7312', ymd(last))),
          hasLength(1),
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
