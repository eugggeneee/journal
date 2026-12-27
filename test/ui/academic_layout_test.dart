import 'dart:ui' show SemanticsAction;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/stats.dart';
import 'package:journal/ui/absences/absence_heatmap.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (width, scale, split) in [
    (402.0, 1.0, false),
    (320.0, 2.0, true),
  ]) {
    testWidgets(
      'Деления гистограммы и часы в календаре · ${width}dp / ${scale}×',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 874);
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        final now = today();
        final previous = DateTime(now.year, now.month - 1);
        final first = DateTime(previous.year, previous.month, 1);
        final second = DateTime(previous.year, previous.month, 2);
        store.absences = [
          Absence(
            id: 'a',
            subject: 'Алгебра',
            date: first,
            lesson: 1,
            hours: 2,
          ),
          for (final (lesson, hours) in [(1, 2), (2, 2), (3, 1)])
            Absence(
              id: 'b-$lesson',
              subject: 'История',
              date: second,
              lesson: lesson,
              hours: hours,
            ),
        ];
        final grades = [
          for (var i = 1; i <= 10; i++)
            Grade(id: 'g$i', subject: 'Алгебра', date: now, value: i),
        ];
        for (final brightness in Brightness.values) {
          Future<void> start(Widget screen) async {
            await tester.pumpWidget(
              MaterialApp(
                key: UniqueKey(),
                theme: AppTheme.themeFor('default', brightness),
                builder: (context, navigator) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: navigator!,
                ),
                home: Scaffold(
                  body: SingleChildScrollView(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: screen,
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
          }

          await start(GradesHero(stats: GradeStats.of(grades)));
          final chart = find.bySemanticsLabel('Распределение отметок');
          final five = tester.getCenter(
            find.descendant(of: chart, matching: find.text('5')),
          );
          final six = tester.getCenter(
            find.descendant(of: chart, matching: find.text('6')),
          );
          if (split) {
            expect(six.dy, greaterThan(five.dy));
            expect(six.dx, lessThan(five.dx));
          } else {
            expect(six.dy, closeTo(five.dy, .5));
            expect(six.dx, greaterThan(five.dx));
          }
          for (var n = 1; n <= 10; n++) {
            expect(
              find.bySemanticsLabel('Отметка $n, 1 отметка'),
              findsOneWidget,
            );
          }
          await start(AbsenceHeatmap(store: store, initialMonth: previous));
          final hours = find.text('5 ч');
          expect(hours, findsOneWidget);
          final assigned = find.bySemanticsLabel(
            '2-е число, 5 часов пропущено',
          );
          expect(
            find.descendant(of: assigned, matching: hours),
            findsOneWidget,
          );
          expect(tester.getSize(assigned).height, greaterThanOrEqualTo(48));
          final dayAction = tester.getSemantics(assigned);
          expect(
            dayAction.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          await tester.tap(assigned);
          await tester.pumpAndSettle();
          expect(find.text('История'), findsOneWidget);
          expect(find.text('5 часов пропущено'), findsOneWidget);
          Navigator.of(tester.element(find.text('История'))).pop();
          await tester.pumpAndSettle();
          final jump = find.byWidgetPredicate(
            (w) =>
                w is Semantics &&
                (w.properties.label?.contains('Вернуться к текущему месяцу') ??
                    false),
          );
          final month = tester.getSemantics(jump);
          expect(
            month.getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
          expect(
            month.getSemanticsData().value,
            '7 часов · 2 дня с пропусками',
          );
          month.owner!.performAction(month.id, SemanticsAction.tap);
          await tester.pumpAndSettle();
          expect(find.text(monthYear(now)), findsOneWidget);
          expect(find.byTooltip('Следующий месяц'), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
      },
    );
  }
}
