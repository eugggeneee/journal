import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:material_ui/material_ui.dart';

Widget _shell(Widget child, {bool reduced = false}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
      child: Scaffold(body: Center(child: child)),
    ),
  ),
);

void main() {
  setUp(() => Motion.level = 0);
  tearDown(() => Motion.level = 0);

  testWidgets('сниженное движение выключает локальный каскад без таймеров', (
    tester,
  ) async {
    await tester.pumpWidget(
      _shell(const Appear(index: 4, child: Text('Уже видно')), reduced: true),
    );
    expect(find.text('Уже видно'), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'смена состояния не оставляет старую кнопку в фокусе и семантике',
    (tester) async {
      final semantics = tester.ensureSemantics();
      var presses = 0;
      Widget stateFor(int i) => _shell(
        Smooth(
          child: SizedBox(
            key: ValueKey(i),
            width: 192,
            height: 96 + i % 3 * 9,
            child: Align(
              alignment: Alignment.topCenter,
              child: FilledButton(
                onPressed: () => presses++,
                child: Text('Действие $i'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(stateFor(0));
      await tester.pumpAndSettle();
      for (var i = 1; i <= 9; i++) {
        await tester.pumpWidget(stateFor(i));
        await tester.pump(const Duration(milliseconds: 12));
        expect(find.bySemanticsLabel('Действие ${i - 1}'), findsNothing);
      }
      expect(find.text('Действие 9'), findsOneWidget);
      await tester.tap(find.text('Действие 9'));
      expect(presses, 1);
      await tester.pumpAndSettle();
      expect(find.text('Действие 8'), findsNothing);
      semantics.dispose();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('локальные надписи не накладываются даже в середине перехода', (
    tester,
  ) async {
    Widget render(String title) =>
        _shell(Swap(child: Text(title, key: ValueKey(title))));
    double alpha(String title) => tester
        .widget<FadeTransition>(
          find
              .ancestor(
                of: find.byKey(ValueKey(title)),
                matching: find.byType(FadeTransition),
              )
              .first,
        )
        .opacity
        .value;
    await tester.pumpWidget(render('Сентябрь'));
    await tester.pumpWidget(render('Октябрь'));
    for (final (delta, shown, hidden) in [
      (30, 'Сентябрь', 'Октябрь'),
      (80, 'Октябрь', 'Сентябрь'),
    ]) {
      await tester.pump(Duration(milliseconds: delta));
      expect(alpha(shown), greaterThan(0));
      expect(alpha(hidden), 0);
    }
    await tester.pumpAndSettle();
    expect(find.text('Сентябрь'), findsNothing);
    expect(alpha('Октябрь'), 1);
  });

  testWidgets(
    'микроотклик не сужает область нажатия и отпускается при отмене',
    (tester) async {
      var taps = 0;
      final area = find.byKey(const ValueKey('tap-area'));
      await tester.pumpWidget(
        _shell(
          PressScale(
            scale: .86,
            child: GestureDetector(
              key: const ValueKey('tap-area'),
              behavior: HitTestBehavior.opaque,
              onTap: () => taps++,
              child: const SizedBox(width: 120, height: 52),
            ),
          ),
        ),
      );
      final second = tester.getCenter(area);
      final edge = tester.getTopLeft(area) + const Offset(1, 1);
      final firstFinger = await tester.startGesture(edge, pointer: 3);
      await tester.pump();
      await tester.pump(Motion.press);
      final transform = find
          .descendant(
            of: find.byType(PressScale),
            matching: find.byType(Transform),
          )
          .first;
      expect(
        tester.widget<Transform>(transform).transform.getMaxScaleOnAxis(),
        1,
      );
      expect(
        tester.widget<Transform>(transform).transform.storage.first,
        closeTo(.86, .01),
      );
      expect(tester.widget<Transform>(transform).transformHitTests, isFalse);
      final secondFinger = await tester.startGesture(second, pointer: 4);
      await secondFinger.up();
      await tester.pump();
      expect(
        tester.widget<Transform>(transform).transform.storage.first,
        closeTo(.86, .01),
      );
      await firstFinger.cancel();
      await tester.pumpAndSettle();
      expect(
        tester.widget<Transform>(transform).transform.storage.first,
        closeTo(1, .001),
      );
      await tester.tapAt(edge);
      expect(taps, greaterThanOrEqualTo(1));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('счётчик сразу озвучивает итог, хотя цифра плавно меняется', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    Widget counter(double n) =>
        _shell(AnimatedNumber(value: n, format: (x) => x.toStringAsFixed(1)));
    await tester.pumpWidget(counter(1));
    await tester.pumpWidget(counter(9));
    expect(find.bySemanticsLabel('9.0'), findsOneWidget);
    expect(find.text('1.0'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('1.0'), findsNothing);
    expect(find.bySemanticsLabel('9.0'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('9.0'), findsOneWidget);
    semantics.dispose();
  });
}
