import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bells.dart';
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

Future<void> _reveal(WidgetTester tester, Finder target, {double delta = 120}) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(target, delta,
        scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first);
    await tester.pumpAndSettle();
  }
  await Scrollable.ensureVisible(tester.element(target), alignment: .45);
  await tester.pumpAndSettle();
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('Форма среднего виджета · $platform', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      try {
        await _mount(tester);
        await tester.tap(find.text('Виджеты'));
        await tester.pumpAndSettle();
        final sample = find.byKey(const ValueKey('widget-native-preview'));
        final apple = platform == TargetPlatform.iOS;
        expect(tester.getSize(sample).aspectRatio, closeTo(apple ? 358 / 169 : 370 / 212, .001));
        final clip = find.descendant(of: sample, matching: find.byType(apple ? ClipRSuperellipse : ClipRRect));
        final radius = apple ? tester.widget<ClipRSuperellipse>(clip).borderRadius
            : tester.widget<ClipRRect>(clip).borderRadius;
        expect(radius, BorderRadius.circular(apple ? 27 : 42));
        await _reveal(tester, find.text('Иллюстрации'));
        await tester.tap(find.text('Иллюстрации'));
        await tester.pumpAndSettle();
        await tester.drag(find.byType(CustomScrollView).last, const Offset(0, 900));
        await tester.pumpAndSettle();
        final bounds = tester.getRect(sample);
        for (final title in ['до обеда', 'Пара № 2 · 11:50', 'Математика · 214', '12:20 · Физика']) {
          final text = find.descendant(of: sample, matching: find.text(title));
          final rect = tester.getRect(text);
          expect(bounds.contains(rect.topLeft) && bounds.contains(rect.bottomRight), isTrue);
        }
        await _reveal(tester, find.text('Экран блокировки'));
        await tester.pumpAndSettle();
        expect(find.text('Главный экран'), findsOneWidget);
        expect(find.text('Экран блокировки'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets('Виджеты при 200% · $brightness', (tester) async {
      final store = await _mount(tester, size: const Size(320, 740),
          brightness: brightness, textScale: 2);
      Future<void> tap(String title) async {
        final target = find.text(title);
        await _reveal(tester, target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      await tap('Виджеты');
      expect(store.widgetTheme, isEmpty);
      expect(store.widgetPrivate, isFalse);
      final original = store.settings.themeColor;
      final red = find.byTooltip('Красная');
      await _reveal(tester, red);
      await tester.tap(red);
      await tester.pumpAndSettle();
      expect(store.widgetTheme, 'red');
      expect(store.settings.themeColor, original);
      await tap('Цвет виджетов');
      await tap('Как в Journal');
      await tap('Готово');
      expect(store.settings.themeColor, original);
      expect(store.widgetTheme, isEmpty);
      await tap('Иллюстрации');
      expect(store.widgetArt, isFalse);
      await tap('Больше контента');
      expect(store.widgetMore, isTrue);
      expect(find.text('Иллюстрации'), findsNothing);
      await tap('Больше контента');
      expect(store.widgetMore, isFalse);
      expect(store.widgetArt, isFalse);
      await tap('Кабинеты');
      expect(store.widgetRooms, isFalse);
      await tap('Личные данные');
      expect(store.widgetPrivate, isTrue);
      await tap('Время в расписании');
      await tap('Текущая пара');
      await tap('Только цифры');
      expect(store.widgetTimes, isFalse);
      expect(store.widgetHighlight, isFalse);
      expect(store.widgetDigitsOnly, isTrue);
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
