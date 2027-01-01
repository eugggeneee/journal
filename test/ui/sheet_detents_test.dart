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
  testWidgets('Короткая шторка не предлагает свернуть панель для увеличения', (
    t,
  ) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Экран'))));
    final height = ValueNotifier(80.0);
    addTearDown(height.dispose);
    showAdaptiveSheet<void>(
      t.element(find.text('Экран')),
      (_) => ValueListenableBuilder<double>(
        valueListenable: height,
        builder: (_, value, _) => SizedBox(height: value),
      ),
    );
    await t.pumpAndSettle();
    final sheet = find.byType(BottomSheet);
    final handle = find.byKey(const ValueKey('journal-sheet-handle'));
    Semantics handleWidget() => t.widget<Semantics>(handle);
    expect(t.getSize(sheet).height, lessThan(418));
    expect(handleWidget().properties.label, 'Развернуть панель');
    expect(handleWidget().properties.onExpand, isNotNull);
    expect(handleWidget().properties.onCollapse, isNull);
    height.value = 780;
    await t.pumpAndSettle();
    expect(handleWidget().properties.label, 'Свернуть панель');
    height.value = 80;
    await t.pumpAndSettle();
    expect(handleWidget().properties.label, 'Развернуть панель');
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(t.getSize(sheet).height, closeTo(418, 1));
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(t.getSize(sheet).height, closeTo(836, 1));
    expect(handleWidget().properties.label, 'Свернуть панель');
  });

  for (final bodyHeight in [370.0, 370.2]) {
    testWidgets(
      'Первое раскрытие шторки не застревает на средней высоте: $bodyHeight',
      (t) async {
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        await t.pumpWidget(
          const MaterialApp(home: Scaffold(body: Text('Экран'))),
        );
        showAdaptiveSheet<void>(
          t.element(find.text('Экран')),
          (_) => SizedBox(height: bodyHeight),
        );
        await t.pumpAndSettle();
        final sheet = find.byType(BottomSheet);
        final handle = find.byKey(const ValueKey('journal-sheet-handle'));
        expect(t.getSize(sheet).height, closeTo(bodyHeight + 48, 1));
        expect(
          t.widget<Semantics>(handle).properties.label,
          'Развернуть панель',
        );
        await t.tap(handle);
        await t.pumpAndSettle();
        expect(t.getSize(sheet).height, closeTo(836, 1));
        expect(t.widget<Semantics>(handle).properties.onCollapse, isNotNull);
      },
    );
  }

  testWidgets('При клавиатуре ручка не предлагает недоступное раскрытие', (
    t,
  ) async {
    t.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: Text('Экран'))));
    showAdaptiveSheet<void>(
      t.element(find.text('Экран')),
      (_) => const TextField(),
    );
    await t.pumpAndSettle();
    final handle = find.byKey(const ValueKey('journal-sheet-handle'));
    Semantics data() => t.widget<Semantics>(handle);
    await t.tap(find.byType(TextField));
    t.view.viewInsets = const FakeViewPadding(bottom: 260);
    await t.pumpAndSettle();
    expect(data().properties.label, 'Скрыть клавиатуру');
    expect(data().properties.onExpand, isNull);
    expect(data().properties.onCollapse, isNull);
    expect(data().properties.expanded, isNull);
    await t.tap(handle);
    await t.pump();
    expect(
      t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus,
      isFalse,
    );
    t.view.resetViewInsets();
    await t.pumpAndSettle();
    expect(data().properties.label, 'Развернуть панель');
    expect(data().properties.onExpand, isNotNull);
  });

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
