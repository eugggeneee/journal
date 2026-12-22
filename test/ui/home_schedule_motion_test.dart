import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _bells = BellProfile(slots: {1: BellSlot(start: 600, end: 680)});
final _midweek = DateTime(2026, 11, 18);

List<LessonSlot> _lessons(DateTime date) => [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'Пара ${ymd(date)}', room: '', teacher: '')],
  ),
];

class _FixtureRepo extends ScheduleRepo {
  _FixtureRepo(super.store);
  final pending = <String, Completer<DayState>>{};
  bool delayAll = false;

  DayState stateFor(DateTime date) => DayState(
    DayStatus.ok,
    schedule: DaySchedule(
      date: date,
      group: store.settings.group,
      slots: _lessons(date),
      fetchedAt: DateTime(2026, 11, 18, 10),
    ),
  );

  @override
  Future<DayState> load(DateTime date, {bool force = false}) =>
      force || delayAll
      ? pending.putIfAbsent(ymd(date), Completer<DayState>.new).future
      : Future.value(stateFor(date));
}

void main() {
  late AppStore store;
  late _FixtureRepo repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
    store.setBellProfile(kBellWeek, _bells);
    store.setBellProfile(kBellSat, _bells);
    repo = _FixtureRepo(store);
    Motion.level = 0;
  });

  tearDown(() => Motion.level = 0);

  Future<void> mount(
    WidgetTester tester,
    Widget body, {
    bool reduce = false,
    Size size = const Size(402, 860),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor(AppPalette.auto, Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
          child: StoreScope(store: store, repo: repo, child: child!),
        ),
        home: Scaffold(body: body),
      ),
    );
    if (!reduce &&
        find.byKey(const ValueKey('home-day-wave')).evaluate().isNotEmpty) {
      await tester.pump(const Duration(milliseconds: 650));
    } else {
      await tester.pumpAndSettle();
    }
  }

  testWidgets('соседний день выбирается сразу, повторный тап меняет цель', (
    tester,
  ) async {
    final controller = ScheduleController();
    final selected = <DateTime>[];
    controller.addListener(() => selected.add(controller.selected));
    await mount(tester, SchedulePage(controller: controller));
    controller.jumpTo(_midweek);
    await tester.pumpAndSettle();
    selected.clear();
    final thursday = addDays(_midweek, 1);
    Finder chip(DateTime date) => find.byWidgetPredicate(
      (widget) => widget is CalendarDate && sameDay(widget.date, date),
    );

    await tester.tap(chip(thursday));
    expect(controller.selected, thursday);
    await tester.pump();
    expect(tester.widget<CalendarDate>(chip(thursday)).selected, isTrue);

    await tester.tap(chip(_midweek));
    expect(controller.selected, _midweek);
    await tester.pumpAndSettle();
    expect(selected, [thursday, _midweek]);
    expect(tester.widget<CalendarDate>(chip(_midweek)).selected, isTrue);
    final page = find.byWidgetPredicate(
      (widget) => widget is DayView && sameDay(widget.date, _midweek),
    );
    expect(tester.getCenter(page).dx, closeTo(201, .01));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('прикосновение к прокручиваемому дню отменяет движение к цели', (
    tester,
  ) async {
    final controller = ScheduleController();
    await mount(tester, SchedulePage(controller: controller));
    controller.jumpTo(_midweek);
    await tester.pumpAndSettle();
    controller.jumpTo(addDays(_midweek, 1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 10));
    final gesture = await tester.startGesture(const Offset(200, 500));
    await tester.pump();
    await gesture.up();
    await tester.pumpAndSettle();
    expect(controller.selected, _midweek);
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('без движения соседний день виден уже в первом кадре', (
    tester,
  ) async {
    final controller = ScheduleController();
    await mount(tester, SchedulePage(controller: controller), reduce: true);
    controller.jumpTo(_midweek);
    await tester.pumpAndSettle();
    final thursday = addDays(_midweek, 1);
    controller.jumpTo(thursday);
    await tester.pump();
    final page = find.byWidgetPredicate(
      (widget) => widget is DayView && sameDay(widget.date, thursday),
    );
    expect(controller.selected, thursday);
    expect(tester.getCenter(page).dx, closeTo(201, .01));
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('обновление недели сохраняет старые карточки до ответа', (
    tester,
  ) async {
    final selected = ValueNotifier((_midweek, 0));
    await mount(
      tester,
      ValueListenableBuilder(
        valueListenable: selected,
        builder: (_, target, _) => WeekView(
          refresh: target.$2,
          selected: target.$1,
          onShift: (_) {},
          onOpenDay: (_) {},
        ),
      ),
      size: const Size(1040, 800),
    );
    final oldLesson = find.text('Пара ${ymd(_midweek)}');
    expect(oldLesson, findsOneWidget);
    final position = tester.getTopLeft(oldLesson);
    selected.value = (_midweek, 1);
    await tester.pump();
    expect(repo.pending, hasLength(7));
    expect(tester.getTopLeft(oldLesson), position);

    final nextWeek = addDays(_midweek, 7);
    selected.value = (nextWeek, 1);
    await tester.pumpAndSettle();
    expect(oldLesson, findsNothing);
    final newLesson = find.text('Пара ${ymd(nextWeek)}');
    expect(newLesson, findsOneWidget);
    final monday = addDays(_midweek, 1 - _midweek.weekday);
    for (var i = 0; i < 7; i++) {
      final date = addDays(monday, i);
      repo.pending[ymd(date)]!.complete(repo.stateFor(date));
    }
    await tester.pumpAndSettle();
    expect(oldLesson, findsNothing);
    expect(newLesson, findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    selected.dispose();
  });

  testWidgets('загрузка главной неподвижна при системном ограничении', (
    tester,
  ) async {
    repo.delayAll = true;
    await mount(tester, HomePage(onTab: (_) {}, onDay: (_) {}), reduce: true);
    final spinner = find.byType(CircularProgressIndicator);
    expect(spinner, findsOneWidget);
    expect(tester.widget<CircularProgressIndicator>(spinner).value, isNotNull);
    expect(find.bySemanticsLabel('Загружаем расписание'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('декорация ожидания расписания завершает движение сама', (
    tester,
  ) async {
    repo.delayAll = true;
    await mount(tester, DayView(date: _midweek, onJump: (_) {}));
    final panel = find.byKey(const ValueKey('fixed-schedule-panel'));
    final loading = find.byKey(const ValueKey('day-loading'));
    expect(panel, findsOneWidget);
    expect(loading, findsOneWidget);
    final frame = tester.getRect(panel);
    await tester.pump(const Duration(seconds: 2));
    expect(tester.getRect(panel), frame);
    expect(tester.hasRunningAnimations, isFalse);
    expect(
      find.descendant(
        of: panel,
        matching: find.text('Загружаем расписание дня…'),
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox());
  });

  for (final reduce in [false, true]) {
    testWidgets('новое время сразу, сворачивание карточки: reduce=$reduce', (
      tester,
    ) async {
      final time = ValueNotifier(DateTime(2026, 11, 18, 10, 10));
      await mount(
        tester,
        SingleChildScrollView(
          child: ListenableBuilder(
            listenable: Listenable.merge([store, time]),
            builder: (_, _) => DayCard(
              now: time.value,
              slots: _lessons(time.value),
              profile: _bells,
              store: store,
              header: (_, _) => const Text('Заголовок'),
              onOpenDay: () {},
              viewportHeight: 860,
            ),
          ),
        ),
        reduce: reduce,
      );
      final card = find.byType(DayCard);
      final clock = find.byKey(const ValueKey('home-timer-clock'));
      final fullHeight = tester.getSize(card).height;
      expect(tester.widget<Text>(clock).data, '1:10');
      time.value = DateTime(2026, 11, 18, 10, 11);
      await tester.pump();
      expect(tester.widget<Text>(clock).data, '1:09');
      final fade = find.ancestor(
        of: clock,
        matching: find.byType(FadeTransition),
      );
      expect(
        tester.widget<FadeTransition>(fade.first).opacity.value,
        reduce ? 1 : lessThan(1),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      await tester.tap(find.byTooltip('Свернуть карточку'));
      await tester.pump();
      expect(store.settings.dayCardFolded, isTrue);
      expect(find.byTooltip('Развернуть карточку'), findsOneWidget);
      final initial = tester.getSize(card).height;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 650));
      final settled = tester.getSize(card).height;
      expect(settled, lessThan(fullHeight));
      expect(initial, reduce ? settled : fullHeight);
      await tester.pumpWidget(const SizedBox());
      time.dispose();
    });
  }
}
