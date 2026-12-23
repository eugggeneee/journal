import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

// Guard against stale native fixtures when the real Flutter DayBar changes.
// CI compares the actual layout, not a second hand-port of its width formula.
void main() {
  testWidgets(
    'native widget rail goldens still match the mounted Flutter DayBar',
    (t) async {
      const bells = BellProfile(
        lunchAfter: 2,
        slots: {
          1: BellSlot(start: 500, end: 595, breakStart: 545, breakEnd: 555),
          2: BellSlot(start: 615, end: 710),
          3: BellSlot(start: 740, end: 835),
          4: BellSlot(start: 850, end: 945),
          5: BellSlot(start: 955, end: 1020),
          6: BellSlot(start: 1030, end: 1090),
          7: BellSlot(start: 1100, end: 1160),
        },
      );
      final source = jsonDecode(
        File('test/fixtures/widgets/v2/day-rail-geometry.json')
            .readAsStringSync(),
      ) as Map;
      final theme = AppTheme.themeFor('default', Brightness.dark);
      for (final record in source['cases'] as List) {
        final slots = [
          for (final n in record['slots'] as List)
            LessonSlot(
              number: n as int,
              entries: const [
                LessonEntry(subject: 'Учебный предмет', room: '', teacher: ''),
              ],
            ),
        ];
        await t.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: (record['width'] as num).toDouble(),
                  child: DayBar(
                    key: ValueKey(record['id']),
                    slots: slots,
                    profile: bells,
                    minute: record['minute'],
                    fg: theme.colorScheme.onPrimaryContainer,
                    bg: theme.colorScheme.primaryContainer,
                    compact: true,
                    onOpen: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final track = find.byKey(const ValueKey('home-timeline-track'));
        final parts = record['parts'] as List;
        if (parts.isEmpty) {
          expect(track, findsNothing, reason: record['id']);
          continue;
        }
        final l = t.getRect(track).left;
        final children = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              RegExp(r'^home-day-(?:node|pause)-')
                  .hasMatch((w.key as ValueKey<String>).value),
        );
        expect(children, findsNWidgets(parts.length), reason: record['id']);
        for (final p in parts) {
          final node = find.byKey(ValueKey('home-day-${p[0]}'));
          final rect = t.getRect(node);
          expect(
            rect.left - l,
            closeTo(p[1] as num, .001),
            reason: record['id'],
          );
          expect(rect.width, closeTo(p[2] as num, .001), reason: record['id']);
          final semantic = t.widget<Semantics>(
            find.descendant(of: node, matching: find.byType(Semantics)).first,
          );
          expect(semantic.properties.selected, p[3], reason: record['id']);
        }
      }
    },
  );
}
