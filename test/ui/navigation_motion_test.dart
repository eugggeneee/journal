import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart'
    show LogicalKeyboardKey, MethodCall, StandardMethodCodec, PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<List<int>> _middlePixel(GlobalKey key, {int x = 60}) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final position = (image.width * (image.height ~/ 2) + x) * 4;
    return [for (var i = 0; i < 4; i++) data.getUint8(position + i)];
  } finally {
    image.dispose();
  }
}

class _Repo extends ScheduleRepo {
  _Repo(super.store);

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async =>
      const DayState(DayStatus.dayOff);

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

Future<AppStore> _mountApp(WidgetTester tester, {int mode = 0}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(393, 852);
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.settings
    ..group = '6312'
    ..onboarded = true
    ..motion = mode;
  await tester.pumpWidget(JournalApp(store: store, repo: _Repo(store)));
  await tester.pumpAndSettle();
  return store;
}

// Frameless empty tabs can have a blank centre. Verify the switcher's
// actual work/input state rather than hit-testing an arbitrary screen pixel.
Finder _shownTab(int i) => find.ancestor(
  of: find.byWidgetPredicate((w) => w is TabWorkMode && w.active),
  matching: find.byKey(ValueKey('tab-$i')),
);

void main() {
  tearDown(() => Motion.level = 0);

  testWidgets(
    'Ошибка App Group, повторная синхронизация, отзыв доступа в Journal',
    (tester) async {
      final sent = <Map<String, dynamic>>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      var ready = false;
      messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
        if (call.method != 'sync') return null;
        sent.add(jsonDecode((call.arguments as Map)['home'] as String));
        if (!ready) throw PlatformException(code: 'group');
        return true;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
      );
      final store = await _mountApp(tester, mode: 2);
      Future<void> flush() async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
        await tester.pumpAndSettle();
      }

      await flush();
      expect(WidgetSync.failure, 'group');
      expect(WidgetSync.available.value, false);
      ready = true;
      StoreScope.retryWidgetsOf(tester.element(find.byType(TabSwitcher)))!();
      await flush();
      expect(WidgetSync.available.value, true);
      expect(WidgetSync.failure, isNull);
      final count = sent.length;
      store.setThemeColor('red');
      store.setThemeMode(2);
      await flush();
      // Per-instance native appearance is independent from the Journal theme.
      expect(sent.length, count);
      store.setWidgetDisclosure(personal: false);
      await flush();
      expect(sent.last['personalAllowed'], false);
      expect(sent.last.containsKey('personal'), false);
      store.settings.group = '';
      store.setWidgetDisclosure(rooms: false);
      await flush();
      expect(
        (sent.last['days'] as Map).values.every(
          (d) => d['status'] == 'noGroup',
        ),
        true,
      );
    },
  );

  testWidgets('возвращение в Journal восстанавливает связь с виджетом', (
    tester,
  ) async {
    final messenger = tester.binding.defaultBinaryMessenger;
    var connected = true;
    final sent = <Map>[];
    messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
      if (call.method != 'sync') return null;
      sent.add(call.arguments as Map);
      if (!connected) throw PlatformException(code: 'group');
      return true;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
    );
    await _mountApp(tester, mode: 2);
    await tester.pump(const Duration(milliseconds: 220));
    await tester.pumpAndSettle();
    expect(WidgetSync.available.value, true);
    final before = sent.length;
    connected = false;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 220));
    expect(sent.length, greaterThan(before));
    expect(WidgetSync.available.value, false);
    expect(WidgetSync.failure, 'group');
    connected = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(WidgetSync.available.value, true);
    expect(WidgetSync.failure, isNull);
    expect(sent.last.containsKey('forceReload'), false);
  });

  test('Кривые движения без скачков на экранах 60 и 120 Гц', () {
    for (final hz in [60, 120]) {
      for (final curve in [
        Motion.dayPageCurve,
        Motion.standard,
        Motion.decelerate,
        Motion.sheet,
        Motion.effects,
      ]) {
        final count = (hz * .3).round();
        var previous = 0.0;
        for (var n = 1; n <= count; n++) {
          final next = curve.transform(n / count);
          expect(
            next - previous,
            inInclusiveRange(0, .145 * 60 / hz),
            reason: '$hz $curve, кадр $n',
          );
          previous = next;
        }
        expect(previous, 1);
      }
    }
  });

  testWidgets(
    'короткий переход не показывает промежуточные вкладки и не прыгает',
    (tester) async {
      final paint = GlobalKey();
      var index = 0;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(scaffoldBackgroundColor: const Color(0xff00ff00)),
          home: Scaffold(
            body: Center(
              child: RepaintBoundary(
                key: paint,
                child: SizedBox(
                  width: 120,
                  height: 120,
                  child: ColoredBox(
                    color: Colors.lime,
                    child: StatefulBuilder(
                      builder: (context, setState) {
                        update = setState;
                        return TabSwitcher(
                          index: index,
                          children: const [
                            ColoredBox(
                              key: ValueKey('red'),
                              color: Color(0xffff0000),
                            ),
                            ColoredBox(
                              key: ValueKey('blue'),
                              color: Color(0xff0000ff),
                            ),
                            ColoredBox(
                              key: ValueKey('amber'),
                              color: Color(0xffc08000),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final frameX = tester.getTopLeft(find.byKey(const ValueKey('red'))).dx;
      final blue = find.byKey(const ValueKey('blue'));
      final amber = find.byKey(const ValueKey('amber'));
      update(() => index = 2);
      await tester.pump();
      await tester.pump(Motion.dayPage * .1);
      final amberX = tester.getTopLeft(amber).dx;
      expect(amberX - frameX, closeTo(13.13, .01));
      expect(blue, findsNothing);
      final left = await tester.runAsync(() => _middlePixel(paint, x: 8));
      final right = await tester.runAsync(() => _middlePixel(paint, x: 112));
      expect(left, right);
      expect(left![0], greaterThan(210));
      expect(left[2], 0);
      expect(_shownTab(2), findsOneWidget);

      // Новый выбор из середины движения сохраняет обе позиции и может
      // сменить направление без промежуточного кадра с другой вкладкой.
      update(() => index = 1);
      await tester.pump();
      expect(amber, findsNothing); // Still transparent at the interruption.
      expect(await tester.runAsync(() => _middlePixel(paint, x: 8)), left);
      expect(await tester.runAsync(() => _middlePixel(paint, x: 112)), right);
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => _middlePixel(paint)), [
        0,
        0,
        255,
        255,
      ]);
      expect(_shownTab(1), findsOneWidget);
      expect(_shownTab(0), findsNothing);
    },
  );

  testWidgets(
    'RTL зеркально меняет направление, спокойный режим сокращает время',
    (tester) async {
      Motion.level = 1;
      var index = 0;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: StatefulBuilder(
              builder: (context, setState) {
                update = setState;
                return TabSwitcher(
                  index: index,
                  children: const [
                    ColoredBox(key: ValueKey('first'), color: Colors.red),
                    ColoredBox(key: ValueKey('second'), color: Colors.blue),
                  ],
                );
              },
            ),
          ),
        ),
      );
      final first = find.byKey(const ValueKey('first'));
      final second = find.byKey(const ValueKey('second'));
      final origin = tester.getTopLeft(first).dx;
      update(() => index = 1);
      await tester.pump();
      await tester.pump(Motion.dayPage * .1);
      expect(tester.getTopLeft(first).dx, greaterThan(origin));
      expect(tester.getTopLeft(second).dx, lessThan(origin));
      expect(Motion.dayPage, const Duration(milliseconds: 280));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(second).dx, origin);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('вкладки сохраняют прокрутку и ввод, скрытая не получает фокус', (
    tester,
  ) async {
    final scroll = ScrollController();
    final focus = FocusNode();
    final text = TextEditingController();
    addTearDown(scroll.dispose);
    addTearDown(focus.dispose);
    addTearDown(text.dispose);
    var index = 0;
    late StateSetter update;
    final pages = [
      Column(
        children: [
          TextField(focusNode: focus, controller: text),
          Expanded(
            child: ListView(
              controller: scroll,
              children: const [SizedBox(height: 900, child: Text('Список'))],
            ),
          ),
        ],
      ),
      const Center(child: Text('Вторая')),
      const Center(child: Text('Третья')),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) {
              update = setState;
              return TabSwitcher(index: index, children: pages);
            },
          ),
        ),
      ),
    );
    scroll.jumpTo(80);
    await tester.enterText(find.byType(TextField), 'Черновик');
    expect(focus.hasFocus, isTrue);
    update(() => index = 2);
    await tester.pump();
    await tester.pump(Motion.short * .3);
    expect(focus.hasFocus, isFalse);
    expect(focus.canRequestFocus, isFalse);
    update(() => index = 1);
    await tester.pump();
    update(() => index = 0);
    await tester.pumpAndSettle();
    expect(scroll.offset, 80);
    expect(text.text, 'Черновик');
    expect(find.text('Черновик').hitTestable(), findsOneWidget);
    expect(focus.canRequestFocus, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'Фокус вкладки сохраняется при включении Reduce Motion и возврате',
    (tester) async {
      final store = await _mountApp(tester);
      final slot = find.byType(NavigationDestination).at(2);
      final glyph = find
          .descendant(of: slot, matching: find.byType(Icon))
          .first;
      final node = Focus.of(tester.element(glyph));
      node.requestFocus();
      await tester.pump();
      expect(node.hasPrimaryFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 62));
      expect(_shownTab(2), findsOneWidget);
      store.setMotion(2);
      await tester.pump();
      expect(_shownTab(2), findsOneWidget);
      expect(node.hasPrimaryFocus, isTrue);
      store.setMotion(0);
      await tester.pump();
      expect(Focus.of(tester.element(glyph)), same(node));
      expect(node.hasPrimaryFocus, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(_shownTab(0), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'нижняя навигация неподвижна, отключённое движение действует сразу',
    (tester) async {
      final store = await _mountApp(tester);
      final bar = find.byType(NavigationBar);
      final initial = tester.getRect(bar);
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'Расписание'),
      );
      await tester.pump();
      await tester.pump(Motion.dayPage * .1);
      expect(tester.getRect(bar), initial);
      expect(_shownTab(1), findsOneWidget);
      await tester.pumpAndSettle();
      expect(_shownTab(1), findsOneWidget);
      expect(tester.getRect(bar), initial);

      store.setMotion(2);
      await tester.pump();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Пропуски'));
      await tester.pump();
      expect(_shownTab(3), findsOneWidget);
      expect(_shownTab(1), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Пропуск').hitTestable(),
        findsOneWidget,
      );
      expect(tester.getRect(bar), initial);
      final arrival = tester.getRect(_shownTab(3));
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getRect(_shownTab(3)), arrival);
      expect(tester.getRect(bar), initial);
    },
  );

  testWidgets('на 320 dp подписи навигации не переносятся при 200%', (
    tester,
  ) async {
    await _mountApp(tester);
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    final scheduleLabel = find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Расписание'),
    );
    final rect = tester.getRect(scheduleLabel);
    final paragraph = tester.renderObject<RenderParagraph>(scheduleLabel);
    final boxes = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 10),
    );
    expect(boxes, isNotEmpty);
    expect(boxes.map((box) => box.top).toSet().length, 1);
    expect(boxes.last.right, lessThanOrEqualTo(rect.width + .5));
    await tester.tap(find.widgetWithText(NavigationDestination, 'Расписание'));
    await tester.pumpAndSettle();
    expect(_shownTab(1), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('из настроек назад в выбранную вкладку, затем на главную', (
    tester,
  ) async {
    await _mountApp(tester);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Отметки'));
    await tester.pumpAndSettle();
    expect(_shownTab(2), findsOneWidget);
    await tester.tap(find.byTooltip('Настройки').hitTestable());
    await tester.pump();
    await tester.pump(Motion.page * .3);
    expect(find.byType(SettingsHomePage), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SettingsHomePage), findsNothing);
    expect(_shownTab(2), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(_shownTab(0), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'переход оседает при системном уменьшении и не оживает повторно',
    (tester) async {
      await _mountApp(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Отметки'));
      await tester.pump();
      await tester.pump(Motion.page * .2);
      expect(
        tester.widget<Offstage>(find.byKey(const ValueKey('tab-0'))).offstage,
        isFalse,
      );
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      expect(_shownTab(2), findsOneWidget);
      expect(_shownTab(0), findsNothing);
      final title = find.descendant(
        of: _shownTab(2),
        matching: find.text('Отметки'),
      );
      expect(title, findsOneWidget);
      final arrived = tester.getRect(title);
      // Focus transfer can enqueue one deferred LayoutBuilder rebuild in the
      // now-active tab. No clock time advances, and neither the page nor its
      // title may shift while that layout-only callback is drained.
      await tester.pump();
      expect(_shownTab(2), findsOneWidget);
      expect(_shownTab(0), findsNothing);
      expect(tester.getRect(title), arrived);
      expect(tester.hasRunningAnimations, isFalse);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      expect(_shownTab(2), findsOneWidget);
      expect(_shownTab(0), findsNothing);
      expect(tester.getRect(title), arrived);
      await tester.pump();
      expect(tester.getRect(title), arrived);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('native button policy changes without an idle palette tween', (
    tester,
  ) async {
    final store = await _mountApp(tester);
    BuildContext activeContext() => tester.element(find.byType(TabSwitcher));
    final original = Theme.of(activeContext());
    void check(Duration duration) {
      final c = activeContext();
      expect(FilledButtonTheme.of(c).style!.animationDuration, duration);
      expect(OutlinedButtonTheme.of(c).style!.animationDuration, duration);
      expect(TextButtonTheme.of(c).style!.animationDuration, duration);
      expect(IconButtonTheme.of(c).style!.animationDuration, duration);
      expect(Theme.of(c).colorScheme, original.colorScheme);
    }

    check(const Duration(milliseconds: 180));
    store.setMotion(1);
    await tester.pump();
    await tester.pump();
    check(const Duration(milliseconds: 125));
    expect(tester.hasRunningAnimations, isFalse);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    check(Duration.zero);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    await tester.pump();
    check(const Duration(milliseconds: 125));
    expect(tester.hasRunningAnimations, isFalse);
    store.setMotion(0);
    await tester.pump();
    await tester.pump();
    check(const Duration(milliseconds: 180));
    expect(tester.hasRunningAnimations, isFalse);

    // A real palette change still animates; the new local policy inherits each
    // sampled color frame rather than pinning a previous or final palette.
    store.setThemeMode(original.brightness == Brightness.light ? 2 : 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 80));
    final during = Theme.of(activeContext()).colorScheme.surface;
    await tester.pumpAndSettle();
    final settled = Theme.of(activeContext()).colorScheme.surface;
    expect(during, isNot(original.colorScheme.surface));
    expect(during, isNot(settled));
    expect(settled, isNot(original.colorScheme.surface));
    expect(
      FilledButtonTheme.of(activeContext()).style!.animationDuration,
      const Duration(milliseconds: 180),
    );
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
    'системное iOS Reduce Motion отключает движение независимо от disableAnimations',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _mountApp(tester);
      await tester.tap(find.widgetWithText(NavigationDestination, 'Отметки'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 30));
      expect(_shownTab(2), findsOneWidget);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(reduceMotion: true);
      addTearDown(
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      await tester.pump();
      expect(_shownTab(2), findsOneWidget);
      expect(_shownTab(0), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('iOS: свайп назад управляет маршрутом и может быть отменён', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await _mountApp(tester);
    await tester.tap(find.byTooltip('Настройки').hitTestable());
    await tester.pumpAndSettle();
    final route = find.byType(SettingsHomePage);
    final gesture = await tester.startGesture(const Offset(2, 380));
    await gesture.moveBy(const Offset(102, 0));
    await tester.pump();
    await gesture.moveBy(const Offset(24, 0));
    await tester.pump(const Duration(milliseconds: 80));
    expect(tester.getTopLeft(route).dx, greaterThan(20));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(route, findsOneWidget);
    expect(tester.getTopLeft(route).dx, 0);
    await tester.dragFrom(const Offset(2, 380), const Offset(310, 0));
    await tester.pumpAndSettle();
    expect(route, findsNothing);
  });

  testWidgets(
    'Android: системный predictive back отменяет и завершает возврат',
    (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      await _mountApp(tester);
      await tester.tap(find.byTooltip('Настройки').hitTestable());
      await tester.pumpAndSettle();
      final finder = find.byType(SettingsHomePage);
      final route = ModalRoute.of(tester.element(finder))!;
      Future<void> signal(String name, [double? progress]) async {
        final args = progress == null
            ? null
            : {
                'touchOffset': [5.0 + 300 * progress, 450.0],
                'progress': progress,
                'swipeEdge': 0,
              };
        await tester.binding.defaultBinaryMessenger.handlePlatformMessage(
          'flutter/backgesture',
          const StandardMethodCodec().encodeMethodCall(MethodCall(name, args)),
          (_) {},
        );
      }

      await signal('startBackGesture', 0);
      await signal('updateBackGestureProgress', .45);
      await tester.pump();
      expect(route.animation!.value, closeTo(.55, .01));
      await signal('cancelBackGesture');
      await tester.pumpAndSettle();
      expect(route.animation!.value, 1);
      expect(finder, findsOneWidget);
      await signal('startBackGesture', 0);
      await signal('updateBackGestureProgress', .75);
      await tester.pump();
      await signal('commitBackGesture');
      await tester.pumpAndSettle();
      expect(finder, findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('открытая страница не возвращается к середине движения', (
    tester,
  ) async {
    await _mountApp(tester);
    await tester.tap(find.byTooltip('Настройки').hitTestable());
    await tester.pump();
    await tester.pump(Motion.page * .05);
    final settings = find.byType(SettingsHomePage);
    expect(tester.getTopLeft(settings).dx, greaterThan(0));
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pump();
    expect(tester.getTopLeft(settings).dx, 0);
    tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
    await tester.pump();
    expect(tester.getTopLeft(settings).dx, 0);
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(settings, findsNothing);
    expect(_shownTab(0), findsOneWidget);
  });

  testWidgets(
    'уход в фон останавливает переход, возвращается выбранная вкладка',
    (tester) async {
      await _mountApp(tester);
      await tester.tap(
        find.widgetWithText(NavigationDestination, 'Расписание'),
      );
      await tester.pump();
      await tester.pump(Motion.page * .15);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      await tester.pump();
      final context = tester.element(find.byType(TabSwitcher));
      expect(MediaQuery.disableAnimationsOf(context), isTrue);
      expect(
        tester.widget<Offstage>(find.byKey(const ValueKey('tab-1'))).offstage,
        isFalse,
      );
      expect(
        tester
            .widget<Offstage>(
              find.byKey(const ValueKey('tab-0'), skipOffstage: false),
            )
            .offstage,
        isTrue,
      );
      expect(
        _shownTab(1),
        findsNothing,
      ); // Drawn, but no live work in background.
      expect(_shownTab(0), findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(MediaQuery.disableAnimationsOf(context), isFalse);
      expect(_shownTab(1), findsOneWidget);
      expect(_shownTab(0), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );
}
