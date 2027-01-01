import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/onboarding/onboarding.dart';
import 'package:journal/ui/kit/components/feedback.dart';
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _GroupFixture extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async =>
      (groups: [for (var i = 101; i < 150; i++) '$i'], offline: false);
}

Future<AppStore> _mount(
  WidgetTester tester, {
  required Size size,
  required FakeViewPadding safe,
  required String group,
  double textScale = 2,
  bool reduceMotion = true,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.settings
    ..group = group
    ..haptics = false;
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.viewPadding = safe;
  tester.view.padding = safe;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('auto', Brightness.light),
      builder: (context, child) => StoreScope(
        store: store,
        repo: ScheduleRepo(store, service: _GroupFixture()),
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: reduceMotion,
            textScaler: TextScaler.linear(textScale),
          ),
          child: child!,
        ),
      ),
      home: const OnboardingFlow(),
    ),
  );
  if (reduceMotion) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 500));
  }
  return store;
}

const _pickKey = ValueKey('start-group-picker');
const _bellsKey = ValueKey('start-bell-times');

void _visibleActions(
  WidgetTester tester, {
  required Size size,
  required FakeViewPadding safe,
}) {
  final footer = find.byKey(const ValueKey('onboarding-primary'));
  final footerTop = tester.getTopLeft(footer).dy;
  final verticalScroll = find
      .byWidgetPredicate(
        (w) =>
            w is Scrollable &&
            (w.axisDirection == AxisDirection.down ||
                w.axisDirection == AxisDirection.up),
      )
      .hitTestable();
  expect(verticalScroll, findsNothing);
  for (final key in [_pickKey, _bellsKey]) {
    final action = find.byKey(key);
    expect(action.hitTestable(), findsOneWidget);
    final box = tester.getRect(action);
    expect(box.top, greaterThanOrEqualTo(safe.top));
    expect(box.bottom, lessThan(footerTop));
    expect(box.left, greaterThanOrEqualTo(safe.left));
    expect(box.right, lessThanOrEqualTo(size.width - safe.right));
    expect(box.height, greaterThanOrEqualTo(48));
  }
  expect(tester.takeException(), isNull);
}

void main() {
  for (final group in ['', '6312']) {
    testWidgets(
      'Два нажатия до кадра открывают только один маршрут для "$group"',
      (t) async {
        final store = await _mount(
          t,
          size: const Size(402, 874),
          safe: const FakeViewPadding(),
          group: group,
          textScale: 1,
        );
        addTearDown(store.dispose);
        final primary = find.byKey(const ValueKey('onboarding-primary'));
        for (var page = 0; group.isEmpty && page < 4; page++) {
          await t.tap(primary);
          await t.pumpAndSettle();
        }
        final action = find.byType(
          group.isEmpty ? BottomSheet : BellsPage,
          skipOffstage: false,
        );
        final center = t.getCenter(primary.hitTestable());
        await t.tapAt(center);
        await t.tapAt(center);
        await t.pumpAndSettle();
        expect(action, findsOneWidget);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(action, findsNothing);
        expect(primary.hitTestable(), findsOneWidget);
      },
    );
  }

  testWidgets('Назад до середины первого перехода возвращает приветствие', (
    t,
  ) async {
    final store = await _mount(
      t,
      size: const Size(393, 852),
      safe: const FakeViewPadding(top: 30, bottom: 20),
      group: '',
      reduceMotion: false,
      textScale: 1,
    );
    final primary = find.byKey(const ValueKey('onboarding-primary'));
    final before = t.getRect(primary);
    await t.tap(primary);
    await t.pump();
    await t.pump(const Duration(milliseconds: 45));
    final page = t.widget<PageView>(find.byType(PageView)).controller!;
    expect(page.page, inExclusiveRange(0, .5));
    final during = t.getRect(primary);
    expect(during.width, inExclusiveRange(before.width - 68, before.width));
    expect(during.right, closeTo(before.right, .01));
    await t.binding.handlePopRoute();
    await t.pump();
    expect(t.getRect(primary).width, closeTo(during.width, .01));
    await t.pumpAndSettle();
    expect(page.page, 0);
    expect(t.getRect(primary), before);
    expect(find.bySemanticsLabel('Шаг 1 из 6'), findsOneWidget);
    expect(t.hasRunningAnimations, isFalse);
    await t.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets(
    'Связка сохраняет наружный контур, две области ввода и зазор 4 dp',
    (t) async {
      final store = await _mount(
        t,
        size: const Size(320, 568),
        safe: const FakeViewPadding(top: 24, bottom: 20),
        group: '',
        textScale: 2,
      );
      final primary = find.byKey(const ValueKey('onboarding-primary'));
      expect(t.getSize(primary), const Size(288, 56));
      expect(find.byTooltip('Назад'), findsNothing);
      await t.tap(primary);
      await t.pumpAndSettle();
      final back = find.byTooltip('Назад');
      final a = t.getRect(back), b = t.getRect(primary);
      expect(a.size, const Size.square(56));
      expect(b.height, 56);
      expect(b.left - a.right, 4);
      expect(b.top, a.top);
      final style = t.widget<FilledButton>(primary).style!;
      final shape = style.shape!.resolve({})! as RoundedRectangleBorder;
      final corners = shape.borderRadius.resolve(TextDirection.ltr);
      expect(corners.topLeft.x, 8);
      expect(corners.topRight.x, 28);
      await t.tapAt(Offset(a.right + 2, a.center.dy));
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Шаг 2 из 6'), findsOneWidget);
      await t.tap(back);
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Шаг 1 из 6'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );

  for (final (size, scale) in [
    (const Size(393, 852), 1.0),
    (const Size(320, 568), 2.0),
  ]) {
    testWidgets('Сообщение о звонках выше кнопки продолжения · $size', (
      tester,
    ) async {
      final store = await _mount(
        tester,
        size: size,
        group: '101',
        safe: const FakeViewPadding(top: 44, bottom: 34),
        textScale: scale,
      );
      store.settings.confirmedBells.addAll([kBellWeek, kBellSat, kBellShort]);
      store.setThemeMode(2);
      await tester.pumpAndSettle();
      final next = find.byKey(const ValueKey('onboarding-primary'));
      var undone = false;
      showUndo(
        ScaffoldMessenger.of(tester.element(next)),
        'Суббота без обеда применено',
        () => undone = true,
      );
      await tester.pumpAndSettle();
      expect(
        tester.getBottomLeft(find.byType(SnackBar)).dy,
        lessThanOrEqualTo(tester.getTopLeft(next).dy),
      );
      expect(next.hitTestable(), findsOneWidget);
      expect(
        tester.getBottomLeft(find.byKey(_bellsKey)).dy,
        lessThanOrEqualTo(tester.getTopLeft(find.byType(SnackBar)).dy),
      );
      await tester.tap(find.text('Отменить'));
      await tester.pumpAndSettle();
      expect(undone, isTrue);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('быстрое повторное нажатие не пролистывает два шага', (
    tester,
  ) async {
    await _mount(
      tester,
      size: const Size(393, 852),
      safe: const FakeViewPadding(top: 30, bottom: 20),
      group: '',
      reduceMotion: false,
      textScale: 1,
    );
    final next = find.widgetWithText(FilledButton, 'Продолжить');
    final controller = tester
        .widget<PageView>(find.byType(PageView))
        .controller!;
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 260));
    expect(controller.page, inExclusiveRange(.5, 1));
    await tester.tap(next);
    await tester.pump(const Duration(milliseconds: 300));
    expect(controller.page, 1);
    await tester.tap(next);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.page, 2);
    expect(tester.takeException(), isNull);
  });

  for (final (size, safe) in [
    (const Size(320, 480), const FakeViewPadding(top: 36, bottom: 34)),
    (
      const Size(480, 320),
      const FakeViewPadding(top: 18, left: 32, right: 32, bottom: 24),
    ),
    (const Size(360, 640), const FakeViewPadding(top: 32, bottom: 34)),
    (const Size(320, 510), const FakeViewPadding(top: 34, bottom: 24)),
    (
      const Size(568, 320),
      const FakeViewPadding(top: 12, left: 24, right: 24, bottom: 22),
    ),
  ]) {
    testWidgets('до выбора группы обе кнопки видны, 200%: $size', (
      tester,
    ) async {
      await _mount(tester, size: size, safe: safe, group: '');
      final next = find.widgetWithText(FilledButton, 'Продолжить');
      for (var page = 0; page < 4; page++) {
        await tester.tap(next);
        await tester.pumpAndSettle();
      }
      _visibleActions(tester, size: size, safe: safe);
      expect(
        find.widgetWithText(FilledButton, 'Выбрать группу').hitTestable(),
        findsOneWidget,
      );
    });
    testWidgets('оба действия без прокрутки, 200%: $size', (tester) async {
      await _mount(tester, size: size, safe: safe, group: '101');
      _visibleActions(tester, size: size, safe: safe);
      await tester.tap(find.byKey(_bellsKey));
      await tester.pumpAndSettle();
      expect(find.byType(BellsPage), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('первый запуск, выбор группы с клавиатурой, две видимые кнопки', (
    tester,
  ) async {
    const size = Size(320, 610);
    const safe = FakeViewPadding(top: 34, bottom: 24);
    final store = await _mount(tester, size: size, safe: safe, group: '');
    final next = find.widgetWithText(FilledButton, 'Продолжить');
    for (var page = 0; page < 4; page++) {
      await tester.tap(next);
      await tester.pumpAndSettle();
    }
    _visibleActions(tester, size: size, safe: safe);
    await tester.tap(find.byKey(_bellsKey));
    await tester.pumpAndSettle();
    expect(find.byType(BellsPage), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Выбрать группу'));
    await tester.pumpAndSettle();
    final search = find.byType(TextField);
    expect(search.hitTestable(), findsOneWidget);
    await tester.tap(search);
    tester.view.viewInsets = const FakeViewPadding(bottom: 258);
    tester.view.padding = const FakeViewPadding(top: 34);
    await tester.enterText(search, '999');
    await tester.pumpAndSettle();
    final use = find.widgetWithText(FilledButton, 'Использовать группу 999');
    expect(search.hitTestable(), findsOneWidget);
    expect(use.hitTestable(), findsOneWidget);
    expect(tester.getRect(use).bottom, lessThanOrEqualTo(size.height - 258));
    expect(tester.takeException(), isNull);
    await tester.tap(use);
    tester.view.resetViewInsets();
    tester.view.padding = safe;
    await tester.pumpAndSettle();
    expect(store.settings.group, '999');
    _visibleActions(tester, size: size, safe: safe);
    expect(
      find.widgetWithText(FilledButton, 'Настроить звонки').hitTestable(),
      findsOneWidget,
    );
  });
}
