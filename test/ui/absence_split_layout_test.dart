import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/stats.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => Motion.level = 0);
  tearDown(() => Motion.level = 0);

  for (final (direction, brightness) in [
    (TextDirection.ltr, Brightness.light),
    (TextDirection.rtl, Brightness.dark),
  ]) {
    testWidgets(
      'reason shares retain a precise seam and mirror the reading direction $direction',
      (tester) async {
        tester.view.physicalSize = const Size(393, 852);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        Widget screen(int unex, int ex, {bool reduced = false}) {
          final records = <Absence>[
            for (var i = 0; i < unex; i++)
              Absence(
                id: 'u$i',
                subject: 'Алгебра',
                date: today(),
                lesson: i + 1,
                hours: 1,
              ),
            for (var i = 0; i < ex; i++)
              Absence(
                id: 'e$i',
                subject: 'История',
                date: today(),
                lesson: unex + i + 1,
                hours: 1,
                excused: true,
              ),
          ];
          return MaterialApp(
            theme: AppTheme.themeFor('default', brightness),
            builder: (context, navigator) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: Directionality(
                textDirection: direction,
                child: navigator!,
              ),
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: AbsencesHero(stats: AbsenceStats.of(records)),
              ),
            ),
          );
        }

        final outer = find.byKey(const ValueKey('absence-split-contour'));
        final unex = find.byKey(const ValueKey('absence-split-unexcused'));
        final ex = find.byKey(const ValueKey('absence-split-excused'));
        for (final (u, e) in [(2, 2), (4, 0), (0, 4), (0, 0)]) {
          await tester.pumpWidget(screen(u, e, reduced: true));
          await tester.pumpAndSettle();
          final bounds = tester.getRect(outer);
          if (u + e == 0) {
            expect(unex, findsNothing);
            expect(ex, findsNothing);
          } else {
            final first = tester.getRect(unex), second = tester.getRect(ex);
            final gap = direction == TextDirection.ltr
                ? second.left - first.right
                : first.left - second.right;
            expect(gap, closeTo(u > 0 && e > 0 ? 3 : 0, .001));
            expect(
              first.width + gap,
              closeTo(bounds.width * u / (u + e), .001),
            );
            expect(second.width, closeTo(bounds.width * e / (u + e), .001));
            expect(
              direction == TextDirection.ltr ? first.left : first.right,
              closeTo(
                direction == TextDirection.ltr ? bounds.left : bounds.right,
                .001,
              ),
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }
}
