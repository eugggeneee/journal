import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/logic/widget_catalog_v2.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/settings/settings_button.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _mount(
  WidgetTester tester, {
  Size size = const Size(393, 852),
  Brightness brightness = Brightness.light,
  double textScale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final motion = Motion.level;
  Motion.level = 2;
  addTearDown(() => Motion.level = motion);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('6312');
  final repo = ScheduleRepo(
    store,
    service: ScheduleService(
      client: MockClient(
        (req) async => throw http.ClientException('test offline', req.url),
      ),
    ),
  );
  await tester.pumpWidget(
    StoreScope(
      store: store,
      repo: repo,
      child: ListenableBuilder(
        listenable: store,
        builder: (context, child) => MaterialApp(
          theme: AppTheme.themeFor(
            store.settings.themeColor,
            switch (store.settings.themeMode) {
              1 => Brightness.light,
              2 => Brightness.dark,
              _ => brightness,
            },
          ),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: const Scaffold(body: Center(child: SettingsButton())),
        ),
      ),
    ),
  );
  await tester.tap(find.byTooltip('Настройки'));
  await tester.pumpAndSettle();
  return store;
}

Future<void> _reveal(
  WidgetTester tester,
  Finder target, {
  double delta = 120,
}) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      delta,
      scrollable: find
          .byWidgetPredicate(
            (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
          )
          .first,
    );
    await tester.pumpAndSettle();
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: .45);
  await tester.pumpAndSettle();
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('Семь видов и инструкции системы · $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        final store = await _mount(tester);
        await tester.tap(find.text('Виджеты'));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('widget-native-preview')),
          findsNothing,
        );
        final help = find.text('Как добавить и настроить');
        await _reveal(tester, help);
        await tester.tap(help);
        await tester.pumpAndSettle();
        final apple = platform == TargetPlatform.iOS;
        expect(
          find.descendant(
            of: find.byType(SheetScaffold),
            matching: find.textContaining(
              apple ? '«Добавить виджет»' : 'рабочем столе',
            ),
          ),
          findsOneWidget,
        );
        expect(
          find.textContaining(apple ? '«Изменить виджет»' : 'меню лаунчера'),
          findsOneWidget,
        );
        await tester.tap(find.byTooltip('Закрыть'));
        await tester.pumpAndSettle();
        for (final kind in JournalWidgetKind.values) {
          final row = find.byKey(ValueKey('widget-kind-${kind.name}'));
          await _reveal(tester, row);
          await tester.tap(row);
          await tester.pumpAndSettle();
          expect(find.text('По нажатию'), findsOneWidget);
          expect(find.text('Настройка этого виджета'), findsOneWidget);
          expect(find.text(kind.title), findsWidgets);
          await tester.tap(find.byTooltip('Закрыть'));
          await tester.pumpAndSettle();
        }
        expect(store.widgetV2Rooms && store.widgetV2Personal, isTrue);
        expect(tester.takeException(), isNull);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('Ограничения виджетов и крупный шрифт · $brightness', (
      tester,
    ) async {
      final store = await _mount(
        tester,
        size: const Size(320, 740),
        brightness: brightness,
        textScale: 2,
      );
      final original = store.settings.themeColor;
      await _reveal(tester, find.text('Виджеты'));
      await tester.tap(find.text('Виджеты'));
      await tester.pumpAndSettle();
      expect(find.text('Цвет виджетов'), findsNothing);
      final disclosure = find.text('Личные данные на главном экране');
      final rooms = find.text('Номера кабинетов');
      for (final row in [disclosure, rooms]) {
        await _reveal(tester, row);
        await tester.tap(row);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      expect(store.widgetV2Rooms || store.widgetV2Personal, isFalse);
      final lockHint = find.textContaining('здесь всегда скрыты');
      await _reveal(tester, lockHint);
      expect(lockHint, findsOneWidget);
      await _reveal(tester, disclosure);
      await tester.tap(disclosure);
      await tester.pumpAndSettle();
      expect(store.widgetV2Personal, isTrue);
      expect(store.widgetV2Rooms, isFalse);
      expect(store.settings.themeColor, original);
    });
  }

  testWidgets(
    'цвет и режим выбираются в оформлении, каталог сохраняет все прежние палитры',
    (tester) async {
      final store = await _mount(tester);
      await tester.tap(find.text('Оформление'));
      await tester.pumpAndSettle();
      expect(find.text('Математика'), findsOneWidget);
      await tester.tap(find.byTooltip('Красная'));
      await tester.pumpAndSettle();
      expect(store.settings.themeColor, 'red');
      await tester.tap(find.text('Тёмная'));
      await tester.pumpAndSettle();
      expect(store.settings.themeMode, 2);
      await tester.tap(find.text('Цвет темы'));
      await tester.pumpAndSettle();
      const last = 'Серо-синяя';
      await tester.ensureVisible(find.text(last));
      await tester.tap(find.text(last));
      await tester.pumpAndSettle();
      expect(store.settings.themeColor, AppPalette.choices.last.id);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(find.text('Оформление'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'в профиле звонков доступны шаблоны, редактирование и переключение вида дня',
    (tester) async {
      final store = await _mount(tester);
      await _reveal(tester, find.text('Звонки'));
      await tester.tap(find.text('Звонки'));
      await tester.pumpAndSettle();
      final preset = kBellPresets.firstWhere((p) => p.key == kBellWeek);
      await tester.tap(find.text(preset.title));
      await tester.pumpAndSettle();
      expect(store.settings.bell(kBellWeek).sameAs(preset.profile), isTrue);
      final firstRow = find.byKey(const ValueKey('pair-$kBellWeek-1'));
      await tester.ensureVisible(firstRow);
      // The visible viewport is shortened while the Undo snackbar is present.
      // Flush the actual Scrollable jump before hit-testing the row.
      await tester.pumpAndSettle();
      expect(firstRow.hitTestable(), findsOneWidget);
      await tester.tap(firstRow);
      await tester.pumpAndSettle();
      expect(find.text('Начало'), findsOneWidget);
      expect(find.text('Конец'), findsOneWidget);
      final hasBreak = store.settings.bell(kBellWeek)[1]!.hasBreak;
      await tester.tap(find.text('Перерыв внутри пары'));
      await tester.pumpAndSettle();
      expect(store.settings.bell(kBellWeek)[1]!.hasBreak, !hasBreak);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      tester.state<ScrollableState>(find.byType(Scrollable)).position.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Суббота'));
      await tester.pumpAndSettle();
      expect(find.text('Суббота без обеда'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('без сети номер группы можно сохранить вручную', (tester) async {
    final store = await _mount(tester);
    await tester.tap(find.text('Группа 6312'));
    await tester.pumpAndSettle();
    expect(find.text('Нет сети'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '4321');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Использовать группу 4321'));
    await tester.pumpAndSettle();
    expect(store.settings.group, '4321');
    expect(find.text('Группа 4321'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'на узком экране с текстом 200% перестановка и видимость блоков доступны',
    (tester) async {
      final store = await _mount(
        tester,
        size: const Size(320, 740),
        brightness: Brightness.dark,
        textScale: 2,
      );
      store.setHomeLayout([
        kBlockMetrics,
        kBlockTasks,
        kBlockTomorrow,
        kBlockRecent,
        kBlockWeek,
      ], const []);
      await tester.pumpAndSettle();
      await _reveal(tester, find.text('Главная'));
      await tester.tap(find.text('Главная'));
      await tester.pumpAndSettle();
      final row = find.byKey(const ValueKey('layout-$kBlockTomorrow'));
      final switchFinder = find.descendant(
        of: row,
        matching: find.byType(Switch),
      );
      await _reveal(tester, switchFinder);
      await tester.tap(switchFinder);
      await tester.pumpAndSettle();
      expect(store.settings.homeHidden, contains(kBlockTomorrow));
      Finder arrow(String label) => find.descendant(
        of: find.byKey(const ValueKey('layout-$kBlockTasks')),
        matching: find.byWidgetPredicate(
          (widget) => widget is IconButton && widget.tooltip == label,
        ),
      );
      final up = arrow('Выше');
      final down = arrow('Ниже');
      // This row is in the previous section. At 200% it may already be
      // unmounted, so discover it by scrolling back toward the top.
      await _reveal(tester, up, delta: -120);
      expect(tester.widget<IconButton>(up).onPressed, isNull);
      await _reveal(tester, down);
      expect(tester.widget<IconButton>(down).onPressed, isNotNull);
      await tester.tap(down);
      await tester.pumpAndSettle();
      expect(store.settings.homeOrder, [
        kBlockMetrics,
        kBlockRecent,
        kBlockTomorrow,
        kBlockTasks,
        kBlockWeek,
      ]);
      expect(store.settings.homeHidden, contains(kBlockTomorrow));
      await _reveal(tester, down);
      expect(tester.widget<IconButton>(down).onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );
}
