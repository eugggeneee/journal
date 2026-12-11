import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:journal/ui/tour/tour_controller.dart';
import 'package:journal/ui/tour/tour_overlay.dart';
import 'package:journal/ui/tour/tour_steps.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lessons = [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'Математика', room: '1', teacher: 'Альфа')],
  ),
  LessonSlot(
    number: 2,
    entries: [LessonEntry(subject: 'Физика', room: '2', teacher: 'Бета')],
  ),
];

class _Repo extends ScheduleRepo {
  _Repo(super.store, {required this.populated});
  final bool populated;

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    if (!populated || !sameDay(date, today())) {
      return const DayState(DayStatus.dayOff);
    }
    return DayState(
      DayStatus.ok,
      schedule: DaySchedule(
        date: date,
        group: store.settings.group,
        slots: _lessons,
        fetchedAt: journalNow(),
      ),
    );
  }
}

Future<AppStore> _mount(
  WidgetTester tester, {
  bool populated = true,
  bool request = true,
  bool wideWeek = false,
  Size size = const Size(402, 874),
  double scale = 1,
  Brightness brightness = Brightness.light,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.settings
    ..group = '0000'
    ..onboarded = true
    ..tourDone = !request
    ..motion = 2
    ..weekView = wideWeek;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final original = Motion.level;
  Motion.level = 2;
  addTearDown(() => Motion.level = original);
  final now = journalNow();
  final start = (now.hour * 60 + now.minute).clamp(0, 1300);
  final bells = BellProfile(
    slots: {
      1: BellSlot(start: start, end: start + 65),
      2: BellSlot(start: start + 70, end: start + 140),
    },
  );
  for (final key in [kBellWeek, kBellSat, kBellShort]) {
    store.setBellProfile(key, bells);
  }
  if (populated) {
    store.saveTask(Task(id: 'test', text: 'Задачи на проценты', due: today()));
    store.putSchedule(
      DaySchedule(
        date: today(),
        group: store.settings.group,
        slots: _lessons,
        fetchedAt: now,
      ),
    );
  }
  if (request) store.requestTour();
  final repo = _Repo(store, populated: populated);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('auto', brightness),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: StoreScope(store: store, repo: repo, child: navigator!),
      ),
      home: const Shell(),
    ),
  );
  await _wait(tester);
  return store;
}

Finder _step(TourTarget target) => find.byKey(ValueKey('tour-${target.id}'));
Finder _button(String action) => find.byKey(ValueKey('tour-$action'));

Future<void> _wait(WidgetTester tester) async {
  // After post-frame navigation, unresolved anchors are polled for 600 ms;
  // explicit pumps exercise timers even during a quiet transition.
  for (var i = 0; i < 48; i++) {
    await tester.pump(const Duration(milliseconds: 45));
  }
}

Future<void> _tap(WidgetTester tester, String action) async {
  final button = _button(action);
  expect(button, findsOneWidget);
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await _wait(tester);
}

void main() {
  test('контроллер пересчитывает шаги без якорей', () async {
    final closed = <bool>[];
    final controller = TourController(
      prepare: (target) async => target != TourTarget.quickActions,
      onFinished: closed.add,
    );
    await controller.start(omit: [TourTarget.taskSwipe]);
    expect(controller.count, 8);
    expect(controller.step?.target, TourTarget.dayCard);
    await controller.next();
    expect(controller.count, 7);
    expect(controller.index, 1);
    expect(controller.step?.target, TourTarget.dayStrip);
    await controller.back();
    await controller.back();
    expect(controller.active, isFalse);
    expect(closed, [false]);
    controller.dispose();
  });

  testWidgets('девять реальных остановок и неизменные записи', (tester) async {
    final semantics = tester.ensureSemantics();
    try {
      final store = await _mount(tester);
      final before = store.exportMap();
      expect(store.tourRequested, isFalse);
      expect(store.settings.tourDone, isFalse);
      for (final (index, step) in TourStep.all.indexed) {
        expect(_step(step.target), findsOneWidget, reason: step.target.id);
        expect(
          find.bySemanticsLabel(
            '${index + 1} из 9. ${step.title}. ${step.body}',
          ),
          findsOneWidget,
        );
        if (index == 1) {
          final bounds = tester.getRect(find.byType(TourOverlay));
          final outsidePanel = Offset(bounds.right - 5, bounds.bottom - 24);
          await tester.dragFrom(outsidePanel, const Offset(-280, 0));
          await tester.pump();
          expect(store.exportMap(), before);
        }
        await _tap(tester, 'next');
        expect(tester.takeException(), isNull);
      }
      expect(find.byType(TourOverlay), findsNothing);
      expect(store.settings.tourDone, isTrue);
      for (final key in ['grades', 'absences', 'marks', 'tasks']) {
        expect(store.exportMap()[key], before[key]);
      }
    } finally {
      semantics.dispose();
    }
  });

  testWidgets(
    'пустой профиль: нет пар и заданий, закрытие по системному назад',
    (tester) async {
      final store = await _mount(tester, populated: false);
      expect(_step(TourTarget.dayStrip), findsOneWidget);
      await _tap(tester, 'next');
      expect(_step(TourTarget.pullRefresh), findsOneWidget);
      expect(find.text('2 из 4'), findsOneWidget);
      await _tap(tester, 'back');
      expect(_step(TourTarget.dayStrip), findsOneWidget);
      final nav = tester.state<NavigatorState>(find.byType(Navigator));
      await nav.maybePop();
      await _wait(tester);
      expect(find.byType(TourOverlay), findsNothing);
      expect(store.settings.tourDone, isTrue);
    },
  );

  testWidgets(
    'тур повторяется из настроек, а крупный шрифт не прячет действия',
    (tester) async {
      final store = await _mount(
        tester,
        request: false,
        size: const Size(320, 640),
        brightness: Brightness.dark,
        scale: 2,
      );
      expect(find.byType(TourOverlay), findsNothing);
      await tester.tap(find.byTooltip('Настройки'));
      await _wait(tester);
      await tester.scrollUntilVisible(
        find.text('Поведение'),
        160,
        scrollable: find
            .descendant(
              of: find.byType(Scaffold).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Поведение'));
      await tester.pump();
      await tester.tap(find.text('Поведение'));
      await _wait(tester);
      await tester.scrollUntilVisible(
        find.text('Интерактивный тур'),
        160,
        scrollable: find
            .descendant(
              of: find.byType(Scaffold).last,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.ensureVisible(find.text('Интерактивный тур'));
      await tester.pump();
      await tester.tap(find.text('Интерактивный тур'));
      await _wait(tester);
      expect(_step(TourTarget.dayCard), findsOneWidget);
      await _tap(tester, 'next');
      expect(_step(TourTarget.quickActions), findsOneWidget);
      await _tap(tester, 'close');
      expect(find.byType(TourOverlay), findsNothing);
      expect(store.settings.tourDone, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('широкий экран: недельный режим не меняется при туре', (
    tester,
  ) async {
    final store = await _mount(
      tester,
      wideWeek: true,
      size: const Size(960, 580),
    );
    for (final step in TourStep.all) {
      expect(_step(step.target), findsOneWidget, reason: step.target.id);
      expect(store.settings.weekView, isTrue);
      if (step.target == TourTarget.tabs) {
        tester.view.physicalSize = const Size(900, 540);
        await tester.pump();
        await tester.pump();
        expect(_step(TourTarget.tabs), findsOneWidget);
      }
      await _tap(tester, 'next');
    }
    expect(store.settings.weekView, isTrue);
    expect(tester.takeException(), isNull);
  });
}
