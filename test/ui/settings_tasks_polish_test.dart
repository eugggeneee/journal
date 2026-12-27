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
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:journal/ui/settings/theme_widgets.dart';
import 'package:journal/ui/settings/widget_settings.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _capture = Platform.environment['JOURNAL_POLISH_CAPTURES'];
final _image = GlobalKey();

Future<void> _frame(WidgetTester tester, String name) async {
  if (_capture == null) return;
  final boundary =
      _image.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final image = boundary.toImageSync(pixelRatio: 2);
  try {
    await tester.runAsync(() async {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      await File('$_capture/$name.png')
          .writeAsBytes(bytes.buffer.asUint8List());
    });
  } finally {
    image.dispose();
  }
}

Future<void> _mount(
  WidgetTester tester,
  AppStore store,
  Widget screen,
  Brightness brightness, {
  Size size = const Size(393, 852),
  double scale = 1,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _image,
      child: StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: AppTheme.themeFor('default', brightness),
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: navigator!,
          ),
          home: screen,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('6312');
  return store;
}

Future<void> _release(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await store.flushData();
  store.dispose();
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  testWidgets(
    'Счётчик скрытых блоков учитывает общий переключатель расписания',
    (tester) async {
      final store = await _store();
      await _mount(tester, store, const SettingsHomePage(), Brightness.light);
      for (final (ids, expected) in <(List<String>, String)>[
        ([], 'Все блоки показаны'),
        ([kBlockTomorrow], 'Все блоки показаны'),
        ([kBlockWeek], 'Все блоки показаны'),
        ([kBlockWeek, kBlockTomorrow], 'Скрыто блоков: 1'),
        ([kBlockWeek, kBlockTomorrow, kBlockTasks], 'Скрыто блоков: 2'),
      ]) {
        store.setHomeLayout(kHomeBlocks, ids);
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
      }
      await _release(tester, store);
    },
  );
  for (final brightness in Brightness.values) {
    testWidgets(
      'Фильтр заданий: пустая выдача, смена предмета и сброс · $brightness',
      (tester) async {
        final store = await _store();
        store.saveTask(
          Task(
            id: 'a',
            subject: 'Математика',
            text: 'Решить пример',
            due: today(),
            done: true,
          ),
        );
        store.saveTask(
          Task(
            id: 'b',
            subject: 'Физика',
            text: 'Построить график',
            due: today(),
          ),
        );
        await _mount(tester, store, const TasksPage(), brightness);
        Future<void> tap(Finder what) async {
          await tester.ensureVisible(what);
          await tester.tap(what);
          await tester.pumpAndSettle();
        }

        await tap(find.text('Только невыполненные'));
        await tap(find.byTooltip('Фильтр по предмету'));
        await tap(find.widgetWithText(PopupMenuItem<String>, 'Математика'));
        final chip = tester.widget<FilterChip>(find.byType(FilterChip));
        final ink = (chip.label as Text).style!.color!.computeLuminance();
        final fill = chip.selectedColor!.computeLuminance();
        final contrast =
            (ink > fill ? ink + .05 : fill + .05) /
            (ink > fill ? fill + .05 : ink + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
        expect(find.text('Нет совпадений'), findsOneWidget);
        expect(find.text('Сбросить фильтр'), findsOneWidget);
        await _frame(tester, 'tasks-filter-empty-${brightness.name}');
        await tap(find.byTooltip('Фильтр по предмету'));
        await tap(find.widgetWithText(PopupMenuItem<String>, 'Все предметы'));
        expect(find.text('Построить график'), findsOneWidget);
        expect(find.text('Решить пример'), findsNothing);
        await tap(find.text('Сбросить фильтр'));
        expect(find.text('Решить пример'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _release(tester, store);
      },
    );
    testWidgets('Пары: степпер не сжимает заголовок при 200% · $brightness', (
      tester,
    ) async {
      final store = await _store();
      await _mount(
        tester,
        store,
        const BellsPage(),
        brightness,
        size: const Size(320, 740),
        scale: 2,
      );
      final open = find.text('Автозаполнение');
      final scroll = find.byType(Scrollable).first;
      await tester.scrollUntilVisible(
        open.hitTestable(),
        192,
        scrollable: scroll,
        maxScrolls: 100,
      );
      await tester.pumpAndSettle();
      await tester.ensureVisible(open);
      await tester.pumpAndSettle();
      await tester.tap(open.hitTestable());
      await tester.pumpAndSettle();
      final increase = find.byTooltip('Увеличить: Длительность пары');
      await tester.ensureVisible(increase);
      await tester.pumpAndSettle();
      final heading = tester.getRect(find.text('Длительность пары'));
      expect(
        tester.getRect(increase).top,
        greaterThanOrEqualTo(heading.bottom),
      );
      await tester.tap(increase);
      await tester.pumpAndSettle();
      expect(find.text('95 мин'), findsOneWidget);
      await _frame(tester, 'bells-stepper-200-${brightness.name}');
      expect(tester.takeException(), isNull);
      await _release(tester, store);
    });
    testWidgets(
      'Каталог виджетов на планшете сохраняет поля и открывает диалог · $brightness',
      (tester) async {
        final store = await _store();
        await _mount(
          tester,
          store,
          const WidgetSettingsPage(),
          brightness,
          size: const Size(1024, 768),
        );
        final first = find.byKey(const ValueKey('widget-kind-now'));
        final width = tester.getSize(first).width;
        expect(width, greaterThan(320));
        expect(width, lessThan(1024));
        expect(tester.getCenter(first).dx, closeTo(512, 1));
        await _frame(tester, 'widget-tablet-${brightness.name}');
        await tester.tap(first);
        await tester.pumpAndSettle();
        expect(find.byType(Dialog), findsOneWidget);
        expect(find.text('Настройка этого виджета'), findsOneWidget);
        expect(tester.takeException(), isNull);
        await _release(tester, store);
      },
    );
    testWidgets(
      'При крупном шрифте образцы палитры получают две широкие колонки · $brightness',
      (tester) async {
        final store = await _store();
        await _mount(
          tester,
          store,
          const Scaffold(
            body: SafeArea(
              child: SingleChildScrollView(child: ThemeColorGrid()),
            ),
          ),
          brightness,
          size: const Size(320, 740),
          scale: 2,
        );
        final samples = find.byType(PaletteSwatch);
        final first = tester.getCenter(samples.at(0)),
            second = tester.getCenter(samples.at(1)),
            third = tester.getCenter(samples.at(2));
        expect(second.dy, closeTo(first.dy, 1));
        expect(third.dy, greaterThan(first.dy));
        expect(third.dx, closeTo(first.dx, 1));
        expect(tester.takeException(), isNull);
        await _release(tester, store);
      },
    );
  }
  testWidgets(
    'Задания без предмета и выполненных записей не рисуют пустой фильтр',
    (tester) async {
      final store = await _store();
      store.saveTask(
        Task(id: 'abc', text: 'Задание без предмета', due: today()),
      );
      await _mount(tester, store, const TasksPage(), Brightness.light);
      expect(find.byKey(const ValueKey('task-filters-group')), findsNothing);
      expect(find.text('Задание без предмета'), findsOneWidget);
      await _release(tester, store);
    },
  );
}
