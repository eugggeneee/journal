import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/onboarding/start_progress.dart';
import 'package:journal/ui/settings/theme_widgets.dart';
import 'package:material_ui/material_ui.dart';

Future<Uint8List> _pixels(WidgetTester tester, Key key) async =>
    (await tester.runAsync(() async {
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      final image = boundary.toImageSync();
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final font = FontLoader('RobotoFlex')
      ..addFont(rootBundle.load('assets/fonts/RobotoFlex.ttf'));
    await font.load();
  });

  testWidgets('при развороте выбора сохраняется кадр цифры, её веса и круга', (
    t,
  ) async {
    const key = ValueKey('day-frame');
    final day = ValueNotifier(false);
    addTearDown(day.dispose);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        home: Scaffold(
          body: Center(
            child: RepaintBoundary(
              key: key,
              child: SizedBox(
                width: 48,
                child: ValueListenableBuilder<bool>(
                  valueListenable: day,
                  builder: (_, selected, _) => CalendarDayCell(
                    date: DateTime(2026, 12, 24),
                    isStart: selected,
                    isEnd: selected,
                    onTap: () {},
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    day.value = true;
    await t.pump();
    await t.pump(const Duration(milliseconds: 44));
    final midpoint = await _pixels(t, key);
    day.value = false;
    await t.pump();
    expect(await _pixels(t, key), orderedEquals(midpoint));
    await t.pumpAndSettle();
  });

  testWidgets('объявление нового шага не рисует полосу даже при развороте', (
    tester,
  ) async {
    const key = ValueKey('ribbon-frame');
    final step = ValueNotifier(0);
    addTearDown(step.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 289,
              child: ValueListenableBuilder<int>(
                valueListenable: step,
                builder: (_, index, _) => StartStep(
                  index: index,
                  count: 6,
                  child: const SizedBox(height: 56),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    for (final (index, ms) in [(1, 237), (3, 54), (0, 27), (4, 17), (2, 8)]) {
      await tester.pump(Duration(milliseconds: ms));
      final before = await _pixels(tester, key);
      step.value = index;
      await tester
          .pump(); // same vsync instant; rendered pixels must agree exactly
      expect(
        await _pixels(tester, key),
        orderedEquals(before),
        reason: 'step $index',
      );
      expect(find.bySemanticsLabel('Шаг ${index + 1} из 6'), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets(
    'отметка палитры меняет направление без скачка и сразу принимает Reduce Motion',
    (tester) async {
      const key = ValueKey('swatch-frame');
      final selected = ValueNotifier(false);
      final reduce = ValueNotifier(false);
      addTearDown(selected.dispose);
      addTearDown(reduce.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ListenableBuilder(
              listenable: Listenable.merge([selected, reduce]),
              builder: (_, _) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduce.value),
                child: Center(
                  child: RepaintBoundary(
                    key: key,
                    child: SizedBox.square(
                      dimension: 50,
                      child: PaletteSwatch(
                        scheme: Theme.of(context).colorScheme,
                        selected: selected.value,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final rest = await _pixels(tester, key);
      selected.value = true;
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      final on = await _pixels(tester, key);
      expect(on, isNot(orderedEquals(rest)));
      selected.value = false;
      await tester.pump();
      final handoff = await _pixels(tester, key);
      expect(handoff, orderedEquals(on));
      reduce.value = true;
      await tester.pump();
      expect(await _pixels(tester, key), orderedEquals(rest));
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'быстрый выбор даты: одна цифра, немедленная семантика, один hit target',
    (tester) async {
      final day = ValueNotifier(false);
      addTearDown(day.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 48,
                child: ValueListenableBuilder<bool>(
                  valueListenable: day,
                  builder: (_, selected, _) => CalendarDayCell(
                    date: DateTime(2026, 12, 25),
                    onTap: () => day.value = !day.value,
                    isStart: selected,
                    isEnd: selected,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final hit = find.byType(CalendarDayCell);
      final frame = tester.getRect(hit);
      for (var i = 0; i < 4; i++) {
        await tester.tap(hit);
        await tester.pump();
        await tester.pump(Duration(milliseconds: 24 + i * 7));
        expect(find.text('25'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('выбрано')),
          i.isEven ? findsOneWidget : findsNothing,
        );
        expect(tester.getRect(hit), frame);
      }
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'кромка диапазона прилегает к следующему дню в обеих системах письма',
    (t) async {
      const key = ValueKey('range-edge');
      final cs = ColorScheme.fromSeed(seedColor: Colors.indigo);
      final theme = ThemeData(colorScheme: cs, useMaterial3: true);
      for (final rtl in [false, true]) {
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: Center(
                  child: RepaintBoundary(
                    key: key,
                    child: ColoredBox(
                      color: cs.surface,
                      child: SizedBox(
                        width: 64,
                        child: CalendarDayCell(
                          date: DateTime(2026, 12, 21),
                          isStart: true,
                          inBand: true,
                          onTap: () {},
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final bytes = await _pixels(t, key);
        int sample(int x) {
          final k = (26 * 64 + x) * 4;
          return Color.fromARGB(
            bytes[k + 3],
            bytes[k],
            bytes[k + 1],
            bytes[k + 2],
          ).toARGB32();
        }

        expect(sample(rtl ? 2 : 61), cs.primaryContainer.toARGB32());
        expect(sample(rtl ? 61 : 2), cs.surface.toARGB32());
      }
    },
  );
}
