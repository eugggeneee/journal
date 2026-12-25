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
import 'package:journal/ui/schedule/schedule_page.dart';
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

class _Repo extends ScheduleRepo {
  _Repo(super.store);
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
    TextDirection direction = TextDirection.ltr,
  }) async {
    t.view
      ..physicalSize = size
      ..devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      RepaintBoundary(
        key: boundary,
        child: MaterialApp(
          theme: AppTheme.themeFor('auto', brightness),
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
