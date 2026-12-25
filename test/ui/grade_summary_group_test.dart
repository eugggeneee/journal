import 'package:flutter_test/flutter_test.dart';
import 'package:journal/logic/stats.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'summary and chart read as one group in both themes and at 200%',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final brightness in Brightness.values) {
        final data = GradeStats.of([]);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('default', brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: ListView(children: [GradesHero(stats: data)]),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final group = find.byKey(const ValueKey('grades-summary-group'));
        final hero = find.byKey(const ValueKey('grades-summary-hero'));
        expect(group, findsOneWidget);
        expect(
          tester.widget<SegmentCard>(hero).borderRadius,
          const BorderRadius.vertical(
            top: Radius.circular(40),
            bottom: Radius.circular(8),
          ),
        );
        final chart = find.descendant(
          of: group,
          matching: find.byWidgetPredicate(
            (w) =>
                w is Material &&
                w.borderRadius ==
                    const BorderRadius.vertical(
                      top: Radius.circular(8),
                      bottom: Radius.circular(28),
                    ),
          ),
        );
        expect(chart, findsOneWidget);
        expect(
          tester.getTopLeft(chart).dy - tester.getBottomLeft(hero).dy,
          JournalLayout.groupGap,
        );
        expect(find.text('Распределение отметок'), findsOneWidget);
        for (var grade = 1; grade <= 10; grade++) {
          expect(
            find.bySemanticsLabel(RegExp('Отметка $grade,')),
            findsOneWidget,
          );
        }
        expect(tester.takeException(), isNull);
      }
    },
  );
}
