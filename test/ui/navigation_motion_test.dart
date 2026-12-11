import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<List<int>> _centerPixel(WidgetTester tester, GlobalKey key) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = await boundary.toImage(pixelRatio: 1);
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    final position = (image.width * (image.height ~/ 2) + image.width ~/ 2) * 4;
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
    ..tourDone = true
    ..motion = mode;
  await tester.pumpWidget(JournalApp(store: store, repo: _Repo(store)));
  await tester.pumpAndSettle();
  return store;
}

Finder _shownTab(int i) => find.byKey(ValueKey('tab-$i')).hitTestable();

void main() {
  tearDown(() => Motion.level = 0);

  testWidgets('стык и прерванный переход не просвечивают фоном', (
    tester,
  ) async {
    final paint = GlobalKey();
    var index = 0;
    late StateSetter update;
    await tester.pumpWidget(
      MaterialApp(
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
                          ColoredBox(color: Colors.black),
                          ColoredBox(color: Colors.white),
                          ColoredBox(color: Color(0xff707070)),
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
    update(() => index = 1);
    await tester.pump();
    await tester.pump(Motion.page * .35);
    final before = await tester.runAsync(() => _centerPixel(tester, paint));
    expect(before, isNotNull);
    expect(before![0], inInclusiveRange(1, 254));
    expect(before.take(3), everyElement(before[0]));
    expect(before.last, 255);

    update(() => index = 2);
    await tester.pump();
    final switched = await tester.runAsync(() => _centerPixel(tester, paint));
    expect(switched, before);
    await tester.pump(Motion.page * .40);
    update(() => index = 0);
    await tester.pumpAndSettle();
    final end = await tester.runAsync(() => _centerPixel(tester, paint));
    expect(end, [0, 0, 0, 255]);
  });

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
      expect(tester.hasRunningAnimations, isFalse);
      tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await tester.pump();
      expect(_shownTab(2), findsOneWidget);
      expect(_shownTab(0), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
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
      expect(_shownTab(1), findsOneWidget);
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
