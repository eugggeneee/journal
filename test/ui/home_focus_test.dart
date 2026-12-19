import 'dart:ui' show Tristate;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _task = 'Решить пример по математике';
const _tasksTab = ValueKey<String>('home-focus-tasks');
const _scheduleTab = ValueKey<String>('home-focus-schedule');
const _tasksPane = ValueKey<String>('home-focus-tasks-content');
const _schedulePane = ValueKey<String>('home-focus-schedule-content');
const _primary = ValueKey<String>('home-primary-pane');
const _overview = ValueKey<String>('home-overview-pane');
const _lesson = LessonSlot(
  number: 1,
  entries: [
    LessonEntry(subject: 'Математика', room: '201', teacher: 'А. Бета'),
  ],
);
const _bells = BellProfile(slots: {1: BellSlot(start: 0, end: 1439)});

class _FakeRepo extends ScheduleRepo {
  _FakeRepo(super.store);

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    final schedule = store.cachedSchedule('0000', date);
    return schedule == null
        ? const DayState(DayStatus.notPublished)
        : DayState(DayStatus.ok, schedule: schedule);
  }
}

Future<AppStore> _fixture() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('0000');
  store.setAutoRefresh(false);
  final day = today();
  for (final key in [kBellWeek, kBellSat]) {
    store.setBellProfile(key, _bells);
  }
  for (var delta = -7; delta <= 7; delta++) {
    final date = addDays(day, delta);
    store.putSchedule(
      DaySchedule(
        date: date,
        group: '0000',
        slots: const [_lesson],
        fetchedAt: journalNow(),
      ),
      memoryOnly: true,
    );
  }
  store.saveTask(Task(id: 'demo-task', text: _task, due: addDays(day, 1)));
  store.saveGrade(
    Grade(id: 'demo-grade', date: day, subject: 'Алгебра', value: 9),
  );
  return store;
}

Future<void> _mount(
  WidgetTester tester,
  AppStore store, {
  Size size = const Size(402, 980),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  ValueChanged<int>? onTab,
  ValueChanged<DateTime>? onDay,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor(
        'default',
        brightness,
      ).copyWith(platform: TargetPlatform.android),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: StoreScope(
          store: store,
          repo: _FakeRepo(store),
          child: navigator!,
        ),
      ),
      home: Scaffold(
        body: HomePage(onTab: onTab ?? (_) {}, onDay: onDay ?? (_) {}),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final pane = find.byKey(_overview).evaluate().isEmpty
        ? _primary
        : _overview;
    final scroller = find
        .descendant(of: find.byKey(pane), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(target, 220, scrollable: scroller);
  }
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
}

void main() {
  testWidgets(
    'focus swaps only overview: hero and task/day actions stay real',
    (tester) async {
      final store = await _fixture();
      addTearDown(store.dispose);
      final dates = <DateTime>[];
      final tabs = <int>[];
      await _mount(tester, store, onDay: dates.add, onTab: tabs.add);
      final hero = find.byType(DayCard);
      final heroElement = tester.element(hero);
      final heroSize = tester.getSize(hero);

      await _reveal(tester, find.byKey(_tasksTab));
      expect(find.byKey(_tasksPane), findsOneWidget);
      expect(find.byKey(_schedulePane), findsNothing);
      expect(find.text(_task), findsOneWidget);
      expect(find.text('Эта неделя'), findsNothing);

      await tester.tap(find.byKey(_scheduleTab));
      await tester.pumpAndSettle();
      expect(find.byKey(_schedulePane), findsOneWidget);
      expect(find.byKey(_tasksPane), findsNothing);
      expect(find.text(_task), findsNothing);
      expect(find.text('Эта неделя'), findsOneWidget);
      expect(tester.element(hero), same(heroElement));
      expect(tester.getSize(hero), heroSize);

      final tomorrow = find.textContaining('Завтра · ');
      await _reveal(tester, tomorrow);
      await tester.tap(tomorrow);
      await tester.pumpAndSettle();
      expect(dates, [addDays(today(), 1)]);
      expect(tabs, isEmpty);

      await _reveal(tester, find.byKey(_tasksTab));
      await tester.tap(find.byKey(_tasksTab));
      await tester.pumpAndSettle();
      final taskRow = find.byKey(const ValueKey('home-task-demo-task'));
      await _reveal(tester, taskRow);
      await tester.tap(taskRow);
      await tester.pumpAndSettle();
      expect(find.text(_task), findsWidgets);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator).first).canPop(),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switching a scrolled overview keeps the selector anchored', (
    tester,
  ) async {
    final store = await _fixture();
    addTearDown(store.dispose);
    final day = today();
    for (var i = 0; i < 2; i++) {
      store.saveTask(
        Task(
          id: 'long-task-$i',
          text:
              'Учебное задание $i: решить задачи по новой теме, проверить ответы и оформить результат',
          due: addDays(day, 1 + i),
        ),
      );
      store.saveGrade(
        Grade(
          id: 'extra-grade-$i',
          date: addDays(day, -1 - i),
          subject: 'Информатика',
          value: 8,
        ),
      );
    }
    await _mount(tester, store, size: const Size(402, 874));
    final tasks = find.byKey(_tasksTab);
    final schedule = find.byKey(_scheduleTab);
    await _reveal(tester, tasks);
    await Scrollable.ensureVisible(tester.element(tasks), alignment: .29);
    await tester.pumpAndSettle();
    final scroller = find
        .descendant(of: find.byKey(_primary), matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scroller).position;
    final beforeScroll = position.pixels;
    final beforeTop = tester.getTopLeft(tasks).dy;
    expect(beforeScroll, greaterThan(0));
    expect(schedule.hitTestable(), findsOneWidget);

    await tester.tap(schedule);
    await tester.pumpAndSettle();
    expect(find.byKey(_schedulePane), findsOneWidget);
    expect(position.pixels, closeTo(beforeScroll, .01));
    expect(tester.getTopLeft(tasks).dy, closeTo(beforeTop, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden panes disappear; previous focus survives a fallback', (
    tester,
  ) async {
    final store = await _fixture();
    addTearDown(store.dispose);
    await _mount(tester, store);
    final tasks = find.byKey(_tasksTab);
    final schedule = find.byKey(_scheduleTab);
    await _reveal(tester, schedule);
    await tester.tap(schedule);
    await tester.pumpAndSettle();
    expect(find.byKey(_schedulePane), findsOneWidget);

    store.setHomeLayout(kHomeBlocks, [kBlockWeek, kBlockTomorrow]);
    await tester.pumpAndSettle();
    expect(tasks, findsNothing);
    expect(schedule, findsNothing);
    expect(find.byKey(_tasksPane), findsOneWidget);
    expect(find.byKey(_schedulePane), findsNothing);
    expect(find.text('Эта неделя'), findsNothing);

    store.setHomeLayout(kHomeBlocks, []);
    await tester.pumpAndSettle();
    await _reveal(tester, schedule);
    expect(find.byKey(_schedulePane), findsOneWidget);
    expect(find.byKey(_tasksPane), findsNothing);

    store.setHomeLayout(kHomeBlocks, kHomeBlocks);
    await tester.pumpAndSettle();
    expect(tasks, findsNothing);
    expect(schedule, findsNothing);
    expect(find.byKey(_tasksPane), findsNothing);
    expect(find.byKey(_schedulePane), findsNothing);
    expect(find.byType(DayCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale, brightness) in const [
    (Size(320, 540), 2.0, Brightness.dark),
    (Size(960, 600), 1.0, Brightness.light),
  ]) {
    testWidgets('focus labels and hit areas fit $size ×$scale', (tester) async {
      final store = await _fixture();
      addTearDown(store.dispose);
      await _mount(
        tester,
        store,
        size: size,
        textScale: scale,
        brightness: brightness,
      );
      final tasks = find.byKey(_tasksTab);
      final schedule = find.byKey(_scheduleTab);
      await _reveal(tester, tasks);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(tester.getSize(tasks).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(schedule).height, greaterThanOrEqualTo(48));
        expect(
          tester
              .getSemantics(tasks)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(
          tester.getSemantics(tasks).getSemanticsData().label,
          'Режим главной: Задания',
        );
        expect(
          tester.getSemantics(schedule).getSemanticsData().label,
          'Режим главной: Расписание',
        );
        await tester.tap(schedule);
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(schedule)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(find.byKey(_schedulePane), findsOneWidget);
        expect(find.byKey(_tasksPane), findsNothing);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }
}
