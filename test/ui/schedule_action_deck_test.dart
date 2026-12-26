import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/inputs/settings_tiles.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart'
    show journalGroupRow;
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _slots = [
  LessonSlot(
    number: 1,
    entries: [
      LessonEntry(subject: 'История', room: '101', teacher: 'А. А. Альфа'),
    ],
  ),
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(subject: 'Физика', room: '212', teacher: 'А. А. Бета'),
    ],
  ),
];

class _TeacherSource extends ScheduleService {
  @override
  Future<FetchResult> download(DateTime date) async =>
      const FetchResult(FetchStatus.notPublished);
}

class _Repo extends ScheduleRepo {
  _Repo(AppStore store) : super(store, service: _TeacherSource());
  final refreshed = <DateTime>[];
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    if (force) refreshed.add(date);
    return DayState(
      DayStatus.ok,
      schedule: DaySchedule(
        date: date,
        group: store.settings.group,
        fetchedAt: date,
        slots: _slots,
      ),
    );
  }

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

class _RouteAudit extends NavigatorObserver {
  int pushes = 0, pops = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => pushes++;
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => pops++;
}

class _Binding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

void main() {
  _Binding();
  late AppStore store;
  late _Repo repo;
  late ScheduleController controller;
  final capture = Platform.environment['JOURNAL_DECK_CAPTURE'];
  final boundary = GlobalKey();
  final tomorrow = addDays(studyDay(), 1);
  const deckKey = ValueKey('schedule-action-deck');
  final deck = find.byKey(deckKey);
  Finder option(String label) =>
      find.descendant(of: deck, matching: find.text(label));

  setUpAll(() async {
    if (capture == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
    store.settings.haptics = false;
    final old = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = old);
    repo = _Repo(store);
    controller = ScheduleController();
    for (final d in [studyDay(), tomorrow]) {
      store.putSchedule(
        DaySchedule(date: d, group: '6312', slots: _slots, fetchedAt: d),
        memoryOnly: true,
      );
    }
  });

  Future<void> mount(
    WidgetTester t, {
    required Size size,
    required double scale,
    required Brightness brightness,
    bool reduce = false,
    bool future = true,
    bool systemTheme = false,
    TextDirection direction = TextDirection.ltr,
    List<NavigatorObserver> observers = const [],
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          navigatorObservers: observers,
          theme: AppTheme.themeFor(
            'auto',
            systemTheme ? Brightness.light : brightness,
          ),
          darkTheme: systemTheme
              ? AppTheme.themeFor('auto', Brightness.dark)
              : null,
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: reduce,
            ),
            child: StoreScope(
              store: store,
              repo: repo,
              child: Directionality(
                textDirection: direction,
                child: navigator!,
              ),
            ),
          ),
          home: Scaffold(body: SchedulePage(controller: controller)),
        ),
      ),
    );
    await t.pumpAndSettle();
    if (future) {
      controller.jumpTo(tomorrow);
      await t.pumpAndSettle();
    }
  }

  Future<void> open(WidgetTester t) async {
    await t.tap(find.byTooltip('Ещё').hitTestable());
    await t.pumpAndSettle();
    expect(deck, findsOneWidget);
    expect(option('Быстрые действия'), findsOneWidget);
    final dateText = t.widget<Text>(
      find.byKey(const ValueKey('schedule-action-deck-date')),
    );
    expect(dateText.data, startsWith(longDate(controller.selected)));
  }

  Future<void> dispose(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    controller.dispose();
    store.dispose();
  }

  for (final (size, scale, brightness, reduce) in [
    (const Size(390, 844), 1.0, Brightness.light, false),
    (const Size(390, 844), 1.0, Brightness.dark, false),
    (const Size(320, 640), 2.0, Brightness.dark, true),
    (const Size(844, 390), 1.0, Brightness.light, false),
    (const Size(1024, 800), 1.0, Brightness.dark, true),
  ]) {
    testWidgets(
      'actual action deck: $size $scale $brightness reduced=$reduce',
      (t) async {
        await mount(
          t,
          size: size,
          scale: scale,
          brightness: brightness,
          reduce: reduce,
        );
        await open(t);
        for (final title in [
          'Сегодня',
          'Добавить отметку',
          'Пометка на день',
          'Отметить пропуск всего дня',
          'Сокращённый день',
          'Звонки на этот день',
          'Показать неделю',
          'Обновить расписание',
          'Сменить группу',
        ]) {
          final tile = option(title);
          expect(tile, findsOneWidget);
          await t.ensureVisible(tile);
          await t.pumpAndSettle();
          expect(tile.hitTestable(), findsOneWidget);
          expect(t.takeException(), isNull);
        }
        if (capture != null && size == const Size(390, 844)) {
          await t.ensureVisible(option('Быстрые действия'));
          await t.pumpAndSettle();
          final render =
              boundary.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = render.toImageSync(pixelRatio: 2);
          await t.runAsync(() async {
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            final target = Directory(capture)..createSync(recursive: true);
            File('${target.path}/schedule-deck-${brightness.name}.png')
                .writeAsBytesSync(bytes!.buffer.asUint8List());
          });
          image.dispose();
        }
        final width = t.getSize(deck).width;
        expect(width, lessThanOrEqualTo(size.width));
        await t.sendKeyEvent(LogicalKeyboardKey.escape);
        await t.pumpAndSettle();
        expect(deck, findsNothing);
        await open(t);
        await t.ensureVisible(option('Обновить расписание'));
        await t.tap(option('Обновить расписание'));
        await t.pumpAndSettle();
        expect(repo.refreshed.where((d) => sameDay(d, tomorrow)), hasLength(1));
        expect(deck, findsNothing);
        await dispose(t);
      },
    );
  }

  testWidgets('a repeated rapid deck request cannot leave a ghost modal', (
    t,
  ) async {
    await mount(
      t,
      size: const Size(390, 844),
      scale: 1,
      brightness: Brightness.light,
    );
    final button = t.widget<IconButton>(
      find.byWidgetPredicate((w) => w is IconButton && w.tooltip == 'Ещё'),
    );
    final openDeck = button.onPressed!;
    openDeck();
    openDeck();
    await t.pumpAndSettle();
    expect(deck, findsOneWidget);
    Navigator.of(t.element(deck)).pop();
    openDeck();
    await t.pumpAndSettle();
    expect(deck, findsNothing);
    openDeck();
    await t.pumpAndSettle();
    expect(deck, findsOneWidget);
    Navigator.of(t.element(deck)).pop();
    await t.pumpAndSettle();
    await dispose(t);
  });

  testWidgets('a rapid double teacher action pushes one page', (t) async {
    await mount(
      t,
      size: const Size(390, 844),
      scale: 1,
      brightness: Brightness.light,
    );
    final teacher = find.byKey(const ValueKey('open-teacher-schedule'));
    final openTeacher = t.widget<IconButton>(teacher).onPressed!;
    openTeacher();
    openTeacher();
    await t.pumpAndSettle();
    expect(
      find.byType(TeacherSchedulePage, skipOffstage: false),
      findsOneWidget,
    );
    Navigator.of(t.element(find.byType(TeacherSchedulePage))).pop();
    await t.pumpAndSettle();
    expect(find.byType(TeacherSchedulePage, skipOffstage: false), findsNothing);
    await dispose(t);
  });

  testWidgets('a repeated rapid lesson request leaves only one modal route', (
    t,
  ) async {
    await mount(
      t,
      size: const Size(390, 844),
      scale: 1,
      brightness: Brightness.light,
    );
    final action = find.byKey(const ValueKey('pult-action-1'));
    if (action.evaluate().isEmpty) {
      await t.tap(find.byKey(const ValueKey('pult-row-1')));
      await t.pumpAndSettle();
    }
    final openLesson = t.widget<IconButton>(action).onPressed!;
    openLesson();
    openLesson();
    await t.pumpAndSettle();
    expect(find.byType(LessonDetails, skipOffstage: false), findsOneWidget);
    Navigator.of(t.element(find.byType(LessonDetails))).pop();
    await t.pumpAndSettle();
    expect(find.byType(LessonDetails, skipOffstage: false), findsNothing);
    await dispose(t);
  });

  testWidgets(
    'same-frame duplicate row dispatch cannot pop the schedule screen',
    (t) async {
      await mount(
        t,
        size: const Size(390, 844),
        scale: 1,
        brightness: Brightness.light,
      );
      await open(t);
      final row = find.ancestor(
        of: option('Показать неделю'),
        matching: find.byType(InkWell),
      );
      final dispatch = t.widget<InkWell>(row.first).onTap!;
      dispatch();
      dispatch();
      await t.pumpAndSettle();
      expect(deck, findsNothing);
      expect(find.byType(SchedulePage), findsOneWidget);
      expect(store.settings.weekView, isTrue);
      expect(t.takeException(), isNull);
      await dispose(t);
    },
  );

  testWidgets(
    'close then select in the same frame cannot dispatch or remove the underlying page',
    (t) async {
      await mount(
        t,
        size: const Size(390, 844),
        scale: 1,
        brightness: Brightness.light,
      );
      await open(t);
      final close = t
          .widget<IconButton>(
            find.descendant(
              of: deck,
              matching: find.byWidgetPredicate(
                (w) =>
                    w is IconButton &&
                    w.icon is Icon &&
                    (w.icon as Icon).icon == Icons.close_rounded,
              ),
            ),
          )
          .onPressed!;
      final row = find.ancestor(
        of: option('Показать неделю'),
        matching: find.byType(InkWell),
      );
      final dispatch = t.widget<InkWell>(row.first).onTap!;
      close();
      dispatch();
      close();
      await t.pumpAndSettle();
      expect(deck, findsNothing);
      expect(find.byType(SchedulePage), findsOneWidget);
      expect(store.settings.weekView, isFalse);
      expect(t.takeException(), isNull);
      await dispose(t);
    },
  );

  testWidgets(
    'lesson to grade handoff dispatches only once before the next frame',
    (t) async {
      final observer = _RouteAudit();
      await mount(
        t,
        size: const Size(390, 844),
        scale: 1,
        brightness: Brightness.light,
        observers: [observer],
      );
      final action = find.byKey(const ValueKey('pult-action-1'));
      if (action.evaluate().isEmpty) {
        await t.tap(find.byKey(const ValueKey('pult-row-1')));
        await t.pumpAndSettle();
      }
      await t.tap(action);
      await t.pumpAndSettle();
      final footer = find.widgetWithText(
        FilledButton,
        'Добавить отметку по предмету',
      );
      final dispatch = t.widget<FilledButton>(footer).onPressed!;
      final pushed = observer.pushes, popped = observer.pops;
      dispatch();
      dispatch();
      await t.pumpAndSettle();
      expect(observer.pushes - pushed, 1);
      expect(observer.pops - popped, 1);
      expect(find.text('Новая отметка'), findsOneWidget);
      Navigator.of(t.element(find.text('Новая отметка'))).pop();
      await t.pumpAndSettle();
      expect(find.byType(SchedulePage), findsOneWidget);
      expect(t.takeException(), isNull);
      await dispose(t);
    },
  );

  testWidgets('today action condition and modal stale group/date snapshots', (
    t,
  ) async {
    await mount(
      t,
      size: const Size(390, 844),
      scale: 1,
      brightness: Brightness.light,
      future: false,
    );
    await open(t);
    expect(option('Сегодня'), findsNothing);
    controller.jumpTo(tomorrow);
    await t.pumpAndSettle();
    await t.tap(option('Показать неделю'));
    await t.pumpAndSettle();
    expect(store.settings.weekView, isFalse);
    await open(t);
    store.setGroup('6313');
    await t.pumpAndSettle();
    await t.tap(option('Показать неделю'));
    await t.pumpAndSettle();
    expect(store.settings.weekView, isFalse);
    await open(t);
    await t.tap(option('Показать неделю'));
    await t.pumpAndSettle();
    expect(store.settings.weekView, isTrue);
    await open(t);
    expect(option('Показать день'), findsOneWidget);
    await t.tap(option('Показать день'));
    await t.pumpAndSettle();
    expect(store.settings.weekView, isFalse);
    await dispose(t);
  });

  testWidgets(
    'open schedule sheet follows actual OS palette with one live opaque surface and action',
    (t) async {
      final platform = t.binding.platformDispatcher;
      platform.platformBrightnessTestValue = Brightness.light;
      addTearDown(platform.clearPlatformBrightnessTestValue);
      await mount(
        t,
        size: const Size(390, 844),
        scale: 1,
        brightness: Brightness.light,
        systemTheme: true,
      );
      await open(t);
      final originalRoute = ModalRoute.of(t.element(deck));
      final panel = find.byType(BottomSheet);
      final row = find.byKey(const ValueKey('schedule-action-row-0'));
      void checkPaint() {
        expect(ModalRoute.of(t.element(deck)), same(originalRoute));
        final theme = Theme.of(t.element(deck));
        final cs = theme.colorScheme;
        final surface = theme.bottomSheetTheme.modalBackgroundColor!;
        // AppTheme already supplies precisely the formerly explicit role.
        expect(surface, cs.surfaceContainerLow);
        expect(surface.a, 1);
        expect(t.widget<BottomSheet>(panel).backgroundColor, surface);
        expect(
          t
              .widget<PhysicalShape>(
                find
                    .descendant(of: panel, matching: find.byType(PhysicalShape))
                    .first,
              )
              .color,
          surface,
        );
        expect(
          t
              .widget<PhysicalShape>(
                find
                    .descendant(of: row, matching: find.byType(PhysicalShape))
                    .first,
              )
              .color,
          journalGroupRow(cs),
        );
        expect(deck, findsOneWidget);
        expect(option('Показать неделю'), findsOneWidget);
        expect(t.takeException(), isNull);
      }

      checkPaint();
      for (final brightness in [
        Brightness.dark,
        Brightness.light,
        Brightness.dark,
      ]) {
        platform.platformBrightnessTestValue = brightness;
        await t.pump();
        for (var i = 0; i < 16; i++) {
          await t.pump(const Duration(milliseconds: 16));
          checkPaint();
        }
        await t.pumpAndSettle();
        expect(Theme.of(t.element(deck)).brightness, brightness);
        checkPaint();
      }
      await t.ensureVisible(option('Показать неделю'));
      await t.tap(option('Показать неделю').hitTestable());
      await t.pumpAndSettle();
      expect(store.settings.weekView, isTrue);
      expect(deck, findsNothing);
      expect(find.byType(SchedulePage), findsOneWidget);
      await open(t);
      expect(option('Показать день'), findsOneWidget);
      await t.tap(option('Показать день').hitTestable());
      await t.pumpAndSettle();
      expect(store.settings.weekView, isFalse);
      expect(deck, findsNothing);
      await dispose(t);
    },
  );

  testWidgets(
    'bottom sheet is opaque throughout native travel and drag-dismissible',
    (t) async {
      t.view
        ..padding = const FakeViewPadding(top: 32, bottom: 24)
        ..viewPadding = const FakeViewPadding(top: 32, bottom: 24);
      await mount(
        t,
        size: const Size(390, 844),
        scale: 1,
        brightness: Brightness.light,
      );
      await t.tap(find.byTooltip('Ещё').hitTestable());
      await t.pump();
      final panel = find.byType(BottomSheet);
      final route = ModalRoute.of(t.element(deck));
      expect(route, isA<ModalBottomSheetRoute<int>>());
      double top() => t.getTopLeft(panel).dy;
      void checkOpaque() {
        expect(t.widget<BottomSheet>(panel).backgroundColor!.a, 1);
        expect(t.takeException(), isNull);
      }

      final first = find.byKey(const ValueKey('schedule-action-row-0'));
      expect(t.widget<Material>(first).borderRadius, BorderRadius.circular(28));
      final initial = top();
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 16));
        checkOpaque();
      }
      expect(top(), lessThan(initial));
      await t.pumpAndSettle();
      checkOpaque();
      expect(t.widget<Material>(first).borderRadius, BorderRadius.circular(28));
      expect(t.getBottomLeft(panel).dy, closeTo(844, 1));
      expect(t.getBottomLeft(option('Сменить группу')).dy, lessThan(820));
      final handle =
          t.getTopLeft(panel) + Offset(t.getSize(panel).width / 2, 24);
      await t.dragFrom(handle, const Offset(0, 600));
      await t.pumpAndSettle();
      expect(deck, findsNothing);
      expect(store.settings.weekView, isFalse);
      await dispose(t);
    },
  );

  testWidgets('settings-style single column, joined rows and stable contours', (
    t,
  ) async {
    await mount(
      t,
      size: const Size(390, 844),
      scale: 1,
      brightness: Brightness.light,
    );
    Finder row(String label) => find
        .ancestor(
          of: option(label),
          matching: find.byWidgetPredicate(
            (w) =>
                w is Material &&
                w.key is ValueKey<String> &&
                (w.key! as ValueKey<String>).value.startsWith(
                  'schedule-action-row-',
                ),
          ),
        )
        .first;
    BorderRadiusGeometry? contour(String label) =>
        t.widget<Material>(row(label)).borderRadius;
    for (final future in [true, false]) {
      if (!future) {
        controller.jumpTo(studyDay());
        await t.pumpAndSettle();
      }
      await open(t);
      final first = row('Добавить отметку');
      final second = row('Пометка на день');
      final last = row('Звонки на этот день');
      final next = row('Показать неделю');
      final a = t.getRect(first), b = t.getRect(second);
      expect(a.left, closeTo(b.left, .01));
      expect(a.right, closeTo(b.right, .01));
      expect(b.top - a.bottom, closeTo(2, .01));
      expect(a.height, greaterThanOrEqualTo(48));
      expect(
        contour('Добавить отметку'),
        const BorderRadius.vertical(
          top: Radius.circular(28),
          bottom: Radius.circular(8),
        ),
      );
      expect(contour('Пометка на день'), BorderRadius.circular(8));
      expect(
        contour('Звонки на этот день'),
        const BorderRadius.vertical(
          top: Radius.circular(8),
          bottom: Radius.circular(28),
        ),
      );
      expect(
        t.getTopLeft(next).dy - t.getBottomLeft(last).dy,
        greaterThanOrEqualTo(20),
      );
      final badge = find.descendant(
        of: first,
        matching: find.byType(SettingsBadge),
      );
      expect(badge, findsOneWidget);
      expect(t.takeException(), isNull);
      await t.sendKeyEvent(LogicalKeyboardKey.escape);
      await t.pumpAndSettle();
    }
    await dispose(t);
  });

  testWidgets('single-column sheet remains navigable at 200% in RTL', (
    t,
  ) async {
    await mount(
      t,
      size: const Size(390, 844),
      scale: 2,
      brightness: Brightness.dark,
      reduce: true,
      direction: TextDirection.rtl,
    );
    await open(t);
    await t.ensureVisible(option('Сменить группу'));
    await t.pumpAndSettle();
    expect(option('Сменить группу').hitTestable(), findsOneWidget);
    await t.ensureVisible(option('Сегодня'));
    await t.pumpAndSettle();
    await t.tap(option('Сегодня'));
    await t.pumpAndSettle();
    expect(sameDay(controller.selected, studyDay()), isTrue);
    expect(deck, findsNothing);
    expect(t.takeException(), isNull);
    await dispose(t);
  });
}
