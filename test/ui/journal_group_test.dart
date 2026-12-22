import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/ui/kit/components/record_list.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test(
    'цвета карточек и отдельных панелей читаются во всех темах, включая OLED',
    () {
      double contrast(Color a, Color b) {
        final light = [a.computeLuminance(), b.computeLuminance()]..sort();
        return (light.last + .05) / (light.first + .05);
      }

      for (final p in AppPalette.choices) {
        for (final (brightness, oled) in [
          (Brightness.light, false),
          (Brightness.dark, false),
          (Brightness.dark, true),
        ]) {
          final cs = AppTheme.schemeFor(p.id, brightness, oled: oled);
          final shell = journalGroupShell(cs), row = journalGroupRow(cs);
          expect(shell, isNot(row), reason: '${p.id}/$brightness/$oled');
          for (final bg in [row, shell]) {
            expect(contrast(bg, cs.onSurface), greaterThanOrEqualTo(4.5));
            expect(
              contrast(bg, cs.onSurfaceVariant),
              greaterThanOrEqualTo(4.5),
            );
          }
          if (oled) expect(cs.surface, Colors.black);
        }
      }
    },
  );

  testWidgets(
    '200%: подпись получает всю ширину, действие не перехватывает строку',
    (tester) async {
      var rows = 0, actions = 0;
      const leading = ValueKey('leading'), action = ValueKey('action');
      Widget page(double scale) => MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(textScaler: TextScaler.linear(scale)),
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 280,
                child: JournalRow(
                  leading: const SizedBox(key: leading, width: 44, height: 44),
                  title: 'Оформление',
                  trailing: IconButton(
                    key: action,
                    icon: const Icon(Icons.info_outline),
                    onPressed: () => actions++,
                  ),
                  onTap: () => rows++,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpWidget(page(1));
      final left = tester.getTopLeft(find.byKey(leading)).dx;
      expect(tester.getTopLeft(find.text('Оформление')).dx, left + 44 + 12);
      await tester.pumpWidget(page(2));
      final title = tester.getRect(find.text('Оформление'));
      expect(title.left, left);
      expect(
        title.top,
        greaterThan(tester.getBottomLeft(find.byKey(leading)).dy),
      );
      await tester.tap(find.byKey(action));
      expect([actions, rows], [1, 0]);
      await tester.tap(find.text('Оформление'));
      expect([actions, rows], [1, 1]);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('поля, ровно один шов, отдельные действия и клавиатура', (
    tester,
  ) async {
    final semanticHandle = tester.ensureSemantics();

    final buttonFocus = FocusNode();
    addTearDown(buttonFocus.dispose);
    var taps = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: JournalGroup(
            header: const Text('Параметры'),
            children: [
              SegmentCard(
                index: 0,
                count: 2,
                appear: false,
                child: SizedBox(
                  height: 56,
                  child: TextButton(
                    focusNode: buttonFocus,
                    onPressed: () => taps++,
                    child: const Text('Применить'),
                  ),
                ),
              ),
              const SegmentCard(
                index: 1,
                count: 2,
                appear: false,
                child: SizedBox(height: 60, child: Text('Второй ряд')),
              ),
            ],
            footer: const Text('Пояснение'),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Параметры'), findsOneWidget);
    final outer = tester.getRect(find.byType(JournalGroup));
    final top = tester.getRect(find.byType(SegmentCard).first);
    final bottom = tester.getRect(find.byType(SegmentCard).last);
    expect(top.left, outer.left);
    expect(top.right, outer.right);
    final innerMaterials = find
        .descendant(
          of: find.byType(JournalGroup),
          matching: find.byType(Material),
        )
        .evaluate()
        .toSet();
    final headerMaterials = find
        .ancestor(
          of: find.byType(JournalGroupHeading),
          matching: find.byType(Material),
        )
        .evaluate()
        .toSet();
    expect(
      innerMaterials.intersection(headerMaterials),
      isEmpty,
      reason: 'нет второй заливки за заголовком и карточками',
    );
    expect(bottom.top - top.bottom, JournalLayout.groupGap);
    expect(tester.getRect(find.text('Параметры')).bottom, lessThan(top.top));
    expect(
      tester.getRect(find.text('Пояснение')).top,
      greaterThan(bottom.bottom),
    );
    await tester.tap(find.text('Применить'));
    buttonFocus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(taps, 2);
    semanticHandle.dispose();
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'готовые контролы не получают второй карточки, а соседние ряды замыкаются',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: JournalGroup(
              children: [
                Text('Верхний'),
                JournalGroupContent(
                  child: SizedBox(height: 32, child: Text('Сетка')),
                ),
                Text('Нижний'),
              ],
            ),
          ),
        ),
      );
      final rows = tester.widgetList<JournalGroupRow>(
        find.byType(JournalGroupRow),
      );
      expect(rows.length, 2);
      expect(rows.every((r) => r.first && r.last), isTrue);
      expect(
        find.ancestor(
          of: find.text('Сетка'),
          matching: find.byType(JournalGroupRow),
        ),
        findsNothing,
      );
    },
  );

  testWidgets(
    'много разделов остаются одним lazy-делегатом, сохраняющим ключи',
    (tester) async {
      final built = <int>{};
      final numbers = List.generate(1200, (i) => i);
      final rows = RecordRows(numbers, (i) => 'item-$i');
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CustomScrollView(
              slivers: [
                RecordSliver<int>(
                  rows: rows,
                  groupOf: (i) => i ~/ 3,
                  isGroupHeader: (i) => i % 3 == 0,
                  itemBuilder: (_, __, value, key) {
                    built.add(value);
                    return SizedBox(
                      key: key,
                      height: 48,
                      child: Text('Запись $value'),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
      expect(built.length, lessThan(35));
      expect(find.byType(SliverList), findsOneWidget);
      final top = tester.getRect(find.byKey(const ValueKey('item-2')));
      final nextHeading = tester.getRect(find.byKey(const ValueKey('item-3')));
      expect(top.left, JournalLayout.inset, reason: 'один отступ от страницы');
      expect(find.byType(DecoratedSliver), findsNothing);
      expect(
        nextHeading.top - top.bottom,
        greaterThanOrEqualTo(JournalLayout.groupSeparation),
      );
      expect(find.byKey(const ValueKey('item-1199')), findsNothing);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('item-45')),
        350,
      );
      expect(
        find.byKey(const ValueKey('item-45')).hitTestable(),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('item-1199')), findsNothing);
      expect(built.length, lessThan(85));
      expect(tester.takeException(), isNull);
    },
  );
}
