import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('лента дней окрашивает только буквы невыбранных выходных '
        '(${brightness.name})', (tester) async {
      final theme = AppTheme.themeFor(AppPalette.auto, brightness);
      final cs = theme.colorScheme;
      final contrast =
          (cs.error.computeLuminance() + .05) /
          (cs.surface.computeLuminance() + .05);
      expect(contrast < 1 ? 1 / contrast : contrast, greaterThanOrEqualTo(4.5));
      final dates = [
        (DateTime(2026, 11, 21), 'Сб', 'Суббота, 21 ноября', true),
        (DateTime(2026, 11, 22), 'Вс', 'Воскресенье, 22 ноября', true),
        (DateTime(2026, 11, 23), 'Пн', 'Понедельник, 23 ноября', false),
      ];
      DateTime? tapped;

      Future<void> showStrip(DateTime selected) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: theme,
            home: Scaffold(
              body: Row(
                children: [
                  for (final (date, _, _, _) in dates)
                    SizedBox(
                      width: 48,
                      height: 76,
                      child: CalendarDate(
                        date: date,
                        selected: date == selected,
                        onTap: () => tapped = date,
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
      }

      Color? colorOf(String text) =>
          tester.widget<Text>(find.text(text)).style!.color;

      for (final (selected, _, _, _) in dates) {
        await showStrip(selected);
        for (final (date, shortName, fullName, weekend) in dates) {
          expect(
            colorOf(shortName),
            date == selected
                ? cs.onPrimary
                : weekend
                ? cs.error
                : cs.onSurfaceVariant,
          );
          final cell = find.byWidgetPredicate(
            (widget) => widget is CalendarDate && widget.date == date,
          );
          final surface = find.descendant(
            of: cell,
            matching: find.byKey(
              ValueKey(
                date == selected ? 'date-active-face' : 'date-rest-face',
              ),
            ),
          );
          final box =
              tester.widget<DecoratedBox>(surface).decoration as BoxDecoration;
          expect(box.color, date == selected ? cs.primary : null);
          if (date == selected) {
            expect(box.borderRadius, BorderRadius.circular(48));
          }
          expect(
            colorOf('${date.day}'),
            date == selected ? cs.onPrimary : cs.onSurface,
          );
          // Today may include an extra “Сегодня” prefix.
          final day = find.bySemanticsLabel(RegExp(fullName));
          expect(day, findsOneWidget);
          await tester.tap(day);
          expect(tapped, date);
        }
      }
    });
  }
}
