import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/overlay_motion.dart';
import 'package:journal/ui/kit/components/busy_indicator.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    final old = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = old);
  });

  for (final size in [const Size(390, 844), const Size(1024, 800)]) {
    testWidgets('overlay spring is bounded and keeps focused draft: $size', (
      tester,
    ) async {
      tester.view
        ..physicalSize = size
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final focus = FocusNode();
      addTearDown(focus.dispose);
      final draft = TextEditingController();
      addTearDown(draft.dispose);
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('auto', Brightness.light),
          home: Scaffold(
            body: Builder(
              builder: (context) => FilledButton(
                onPressed: () async {
                  result = await showAdaptiveSheet<String>(
                    context,
                    (context) => SheetScaffold(
                      title: 'Проверка',
                      leading: const Icon(Icons.edit_rounded),
                      children: [
                        TextField(focusNode: focus, controller: draft),
                      ],
                      footer: FilledButton(
                        onPressed: () => Navigator.pop(context, draft.text),
                        child: const Text('Готово'),
                      ),
                    ),
                  );
                },
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pump();
      final fields = find.byType(TextField);
      final route = ModalRoute.of(tester.element(fields))!;
      final sheet = find.byType(SheetScaffold);
      var lastTop = double.infinity;
      for (var frame = 0; frame < 32; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        final progress = route.animation!.value;
        expect(progress, inInclusiveRange(0.0, 1.0));
        final rect = tester.getRect(sheet);
        expect(rect.top.isFinite && rect.bottom.isFinite, isTrue);
        if (size.width < 700) {
          expect(rect.top, lessThanOrEqualTo(lastTop + .01));
          lastTop = rect.top;
        }
        expect(tester.takeException(), isNull);
      }
      expect(route.animation!.isCompleted, isTrue);
      await tester.tap(fields);
      await tester.enterText(fields, 'Черновик без потери фокуса');
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      expect(focus.hasFocus, isTrue);
      expect(draft.text, 'Черновик без потери фокуса');
      expect(find.text('Готово').hitTestable(), findsOneWidget);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(result, 'Черновик без потери фокуса');
      expect(sheet, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final reduced in [false, true]) {
    testWidgets('opaque anchored popup / 320dp / 200% / reduced=$reduced', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(320, 640)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      const longTitle =
          'Прикладные информационные технологии и организация '
          'учебно-исследовательской деятельности';
      String? selected;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('auto', Brightness.dark),
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: reduced,
            ),
            child: navigator!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => PopupMenuButton<String>(
                popUpAnimationStyle: OverlayMotion.popup(context),
                clipBehavior: Clip.antiAlias,
                onSelected: (value) => selected = value,
                itemBuilder: (_) => const [
                  PopupMenuItem(
                    value: 'long',
                    child: JournalMenuRow(
                      label: longTitle,
                      reserveCheck: true,
                      selected: true,
                    ),
                  ),
                  PopupMenuItem(
                    value: 'other',
                    child: JournalMenuRow(label: 'Другой предмет'),
                  ),
                ],
                child: const Text('Фильтр'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Фильтр'));
      await tester.pump();
      final label = find.text(longTitle);
      final route = ModalRoute.of(tester.element(label))!;
      expect(
        route.transitionDuration,
        reduced ? Duration.zero : Motion.ms(250),
      );
      for (var frame = 0; frame < 20; frame++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(route.animation!.value, inInclusiveRange(0.0, 1.0));
        expect(tester.takeException(), isNull);
      }
      final rect = tester.getRect(label);
      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(320));
      expect(label.hitTestable(), findsOneWidget);
      await tester.tap(label);
      await tester.pumpAndSettle();
      expect(selected, 'long');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('selection retargeting retains stable calendar cells', (
    tester,
  ) async {
    final selected = ValueNotifier(false);
    addTearDown(selected.dispose);
    final date = DateTime(2026, 12, 25);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 48,
            child: ValueListenableBuilder<bool>(
              valueListenable: selected,
              builder: (_, value, _) => CalendarDayCell(
                date: date,
                isToday: true,
                isStart: value,
                isEnd: value,
                onTap: () => selected.value = !selected.value,
              ),
            ),
          ),
        ),
      ),
    );
    final cell = find.byType(CalendarDayCell);
    final original = tester.getRect(cell);
    for (var i = 0; i < 9; i++) {
      await tester.tap(find.text('25'));
      await tester.pump(const Duration(milliseconds: 35));
      expect(tester.getRect(cell), original);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpAndSettle();
    expect(selected.value, isTrue);
    await tester.tap(find.text('25'));
    await tester.pumpAndSettle();
    final marker = tester
        .widgetList<DecoratedBox>(
          find.descendant(of: cell, matching: find.byType(DecoratedBox)),
        )
        .map((box) => box.decoration)
        .whereType<BoxDecoration>();
    expect(
      marker.any((box) => box.shape == BoxShape.circle && box.border != null),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('busy indicator never runs a spinner with reduced motion', (
    tester,
  ) async {
    final reduced = ValueNotifier(true);
    addTearDown(reduced.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<bool>(
          valueListenable: reduced,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: value),
            child: const Scaffold(
              body: JournalBusyIndicator(label: 'Восстановление журнала'),
            ),
          ),
        ),
      ),
    );
    expect(find.byIcon(Icons.hourglass_top_rounded), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.bySemanticsLabel('Восстановление журнала'), findsOneWidget);
    await tester.pumpAndSettle();
    reduced.value = false;
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byIcon(Icons.hourglass_top_rounded), findsNothing);
    reduced.value = true;
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });
}
