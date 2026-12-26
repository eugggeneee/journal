import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => Motion.level = 0);

  testWidgets(
    'Swap captures its profile until rest, and Off removes the flight',
    (tester) async {
      Widget host(int level, String revision) {
        Motion.level = level;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: MotionPolicy(
            level: level,
            child: MediaQuery(
              data: const MediaQueryData(),
              child: Center(
                child: Swap(
                  child: SizedBox(
                    key: ValueKey(revision),
                    width: 140,
                    height: 50,
                    child: Text(revision),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      double offset(String text) => tester
          .widget<SlideTransition>(
            find
                .ancestor(
                  of: find.text(text),
                  matching: find.byType(SlideTransition),
                )
                .first,
          )
          .position
          .value
          .dy;

      await tester.pumpWidget(host(0, 'A'));
      await tester.pumpWidget(host(0, 'B'));
      await tester.pump(const Duration(milliseconds: 100));
      final incoming = offset('B');
      expect(incoming, inExclusiveRange(0, .1));
      await tester.pumpWidget(host(1, 'B'));
      expect(offset('B'), incoming);
      await tester.pumpAndSettle();
      expect(offset('B'), 0);
      await tester.pumpWidget(host(1, 'C'));
      await tester.pump(const Duration(milliseconds: 80));
      expect(offset('C'), 0);
      await tester.pumpWidget(host(0, 'C'));
      expect(offset('C'), 0);
      await tester.pumpAndSettle();
      await tester.pumpWidget(host(0, 'D'));
      await tester.pump(const Duration(milliseconds: 100));
      expect(offset('D'), inExclusiveRange(0, .1));
      await tester.pumpWidget(host(2, 'D'));
      expect(find.text('C'), findsNothing);
      expect(find.byType(SlideTransition), findsNothing);
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(host(0, 'D'));
      expect(offset('D'), 0);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );
}
