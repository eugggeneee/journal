import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/sheets/select_sheet.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final captureDir = Platform.environment['JOURNAL_SHARED_CAPTURES'];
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

  for (final reverse in [false, true]) {
    testWidgets('Затухание скрытой части списка: reverse=$reverse', (
      tester,
    ) async {
      final viewportKey = GlobalKey();
      final controller = ScrollController();
      addTearDown(controller.dispose);

      Future<void> mount(double height) async {
        await tester.pumpWidget(
          Directionality(
            textDirection: TextDirection.ltr,
            child: Align(
              child: RepaintBoundary(
                key: viewportKey,
                child: SizedBox(
                  width: 40,
                  height: 80,
                  child: EdgeFade(
                    child: SingleChildScrollView(
                      controller: controller,
                      reverse: reverse,
                      child: SizedBox(
                        height: height,
                        child: const ColoredBox(color: Color(0xFF00CC00)),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Future<void> edges({required bool top, required bool bottom}) async {
        await tester.pumpAndSettle();
        final boundary =
            viewportKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final pixels = await tester.runAsync(() async {
          final image = boundary.toImageSync(pixelRatio: 1);
          try {
            return (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
          } finally {
            image.dispose();
          }
        });
        int alpha(int y) => pixels!.getUint8((y * 40 + 20) * 4 + 3);
        expect(alpha(40), 255);
        expect(alpha(0), top ? lessThan(50) : equals(255));
        expect(alpha(79), bottom ? lessThan(50) : equals(255));
      }

      await mount(80);
      await edges(top: false, bottom: false);
      await mount(240);
      await edges(top: reverse, bottom: !reverse);
      controller.jumpTo(72);
      await edges(top: true, bottom: true);
      controller.jumpTo(controller.position.maxScrollExtent);
      await edges(top: !reverse, bottom: reverse);
      await mount(80);
      await edges(top: false, bottom: false);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('Длинный заголовок сохраняет слово и крупный шрифт', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: navigator!,
        ),
        home: const Scaffold(
          body: SheetScaffold(
            title: 'Автозаполнение',
            subtitle: 'Звонки',
            leading: Icon(Icons.auto_fix_high_rounded),
            children: [Text('Пара')],
          ),
        ),
      ),
    );
    final label = find.text('Автозаполнение');
    final p = tester.renderObject<RenderParagraph>(label);
    final boxes = p.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 14),
    );
    expect(boxes.map((box) => box.top).toSet(), hasLength(1));
    expect(p.textScaler.scale(16), 32);
    expect(find.text('Звонки'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Поиск сохраняет поле, результат и действия над клавиатурой', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    var choice = -1;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: navigator!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSelectSheet<int>(
                context,
                title: 'Отметки для прогноза',
                subtitle: 'Выберите предмет, чтобы рассчитать средний балл',
                options: [
                  for (var i = 0; i < 10; i++)
                    MenuOption(i, 'Предмет $i', section: i < 5 ? 'А' : 'Б'),
                ],
                onSelected: (value) => choice = value,
              ),
              child: const Text('Выбрать'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Выбрать'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(TextField));
    tester.view.viewInsets = const FakeViewPadding(bottom: 250);
    await tester.enterText(find.byType(TextField), 'Предмет 7');
    await tester.pumpAndSettle();
    final tile = tester.widget<OptionTile>(find.byType(OptionTile));
    expect((tile.first, tile.last), (true, true));
    expect(tester.getRect(find.byType(EdgeFade)).height, greaterThan(40));
    expect(tester.getRect(find.byType(TextField)).bottom, lessThan(318));
    expect(tester.takeException(), isNull);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(choice, 7);
  });

  for (final (name, brightness, size, scale) in [
    ('light', Brightness.light, const Size(393, 852), 1.0),
    ('dark', Brightness.dark, const Size(393, 852), 1.0),
    ('narrow-200', Brightness.light, const Size(320, 640), 2.0),
    ('tablet', Brightness.dark, const Size(1180, 820), 1.0),
  ]) {
    testWidgets('Настройки → Пропуски: меню, выбор и возврат, $name', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final viewport = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: viewport,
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
              home: const AbsenceSettingsPage(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final trigger = find.text('Часов по умолчанию');
      await tester.ensureVisible(trigger);
      await tester.tap(trigger);
      await tester.pumpAndSettle();
      final tiles = find.byType(OptionTile);
      expect(tiles, findsNWidgets(2));
      final row0 = tester.widget<OptionTile>(tiles.at(0));
      final row1 = tester.widget<OptionTile>(tiles.at(1));
      expect(
        (row0.first, row0.last, row1.first, row1.last),
        (true, false, false, true),
      );
      expect(tester.takeException(), isNull);
      for (final tile in tiles.evaluate()) {
        final size = tile.size!;
        expect(size.height, greaterThanOrEqualTo(48));
      }
      if (captureDir != null) {
        final boundary =
            viewport.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        await tester.runAsync(() async {
          final image = boundary.toImageSync(pixelRatio: 2);
          try {
            final data = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await File('$captureDir/menu-$name.png')
                .writeAsBytes(data.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }
      await tester.tap(
        find.descendant(of: tiles.at(1), matching: find.text('1 час')),
      );
      await tester.pumpAndSettle();
      expect(store.settings.absenceHours, 1);
      expect(tiles, findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await store.flushData();
      store.dispose();
    });
  }
}
