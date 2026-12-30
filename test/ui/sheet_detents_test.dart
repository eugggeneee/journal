import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(
  WidgetTester t,
  ScrollController scroll, {
  bool reduced = false,
}) async {
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = const Size(390, 844);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: FilledButton(
              onPressed: () => showAdaptiveSheet<void>(
                context,
                (_) => ListView.builder(
                  controller: scroll,
                  itemCount: 200,
                  itemExtent: 60,
                  itemBuilder: (_, i) => Text('Занятие $i'),
                ),
              ),
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    ),
  );
  await t.tap(find.text('Открыть'));
  await t.pumpAndSettle();
}

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'Один жест передаёт остаток от шторки списку и обратно, reduce=$reduced',
      (t) async {
        final scroll = ScrollController();
        addTearDown(scroll.dispose);
        await _open(t, scroll, reduced: reduced);
        final panel = find.byType(BottomSheet);
        double height() => t.getSize(panel).height;
        final large = height();
        expect(large, greaterThan(785));
        await t.dragFrom(
          t.getRect(panel).topCenter + const Offset(0, 24),
          const Offset(0, 365),
        );
        await t.pumpAndSettle();
        final medium = height();
        expect(medium, closeTo(422, 15));
        expect(scroll.offset, 0);
        final gesture = await t.startGesture(const Offset(160, 770));
        await gesture.moveBy(const Offset(0, -30));
        await t.pump();
        await gesture.moveBy(const Offset(0, -120));
        await t.pump();
        expect(height(), greaterThan(medium + 110));
        expect(scroll.offset, 0);
        final left = large - height();
        await gesture.moveBy(Offset(0, -left - 80));
        await t.pump();
        expect(height(), closeTo(large, .1));
        expect(scroll.offset, closeTo(80, .1));
        await gesture.moveBy(const Offset(0, 40));
        await t.pump();
        expect(height(), closeTo(large, .1));
        expect(scroll.offset, closeTo(40, .1));
        await gesture.moveBy(const Offset(0, 165));
        await t.pump();
        expect(scroll.offset, 0);
        expect(height(), closeTo(large - 125, .1));
        await gesture.up();
        await t.pumpAndSettle();
        expect(height(), closeTo(large, .1));
        expect(find.text('Занятие 199'), findsNothing);
        expect(t.takeException(), isNull);
        await t.binding.handlePopRoute();
        await t.pumpAndSettle();
        expect(panel, findsNothing);
        expect(scroll.hasClients, isFalse);
      },
    );
  }
}
