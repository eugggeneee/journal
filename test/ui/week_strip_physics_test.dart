import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/schedule/week_swipe.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    final old = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = old);
  });
  for (final hz in [60, 120]) {
    testWidgets(
      'week strip travels on a spring, clamps release and settles at $hz Hz',
      (t) async {
        final controller = PageController(initialPage: 3);
        addTearDown(controller.dispose);
        final changes = <int>[];
        final tick = Duration(microseconds: (1000000 / hz).round());
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 350,
                  height: 76,
                  child: PageView.builder(
                    controller: controller,
                    pageSnapping: false,
                    physics: const WeekStripPhysics(),
                    onPageChanged: changes.add,
                    itemCount: 8,
                    itemBuilder: (_, page) => WeekStripCells(
                      controller: controller,
                      week: page,
                      compact: false,
                      cells: [
                        for (var i = 0; i < 7; i++)
                          Center(
                            child: Text('$page:$i', key: ValueKey('$page-$i')),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final first = find.byKey(const ValueKey('3-0'));
        final original = t.getRect(first);
        final gesture = await t.startGesture(
          t.getCenter(find.byType(PageView)),
        );
        for (var i = 0; i < 6; i++) {
          await gesture.moveBy(const Offset(-45, 0));
          await t.pump(tick);
        }
        final lifted = controller.page!;
        expect(lifted, inExclusiveRange(3, 4));
        final moved = t.getRect(first);
        expect(moved.size, original.size);
        await gesture.up();
        var maximum = lifted;
        for (var i = 0; i < hz; i++) {
          await t.pump(tick);
          maximum = maximum > controller.page! ? maximum : controller.page!;
          expect(controller.page!, lessThan(4.5));
        }
        await t.pumpAndSettle();
        expect(controller.page, closeTo(4, .0001));
        expect(maximum, greaterThan(4.005), reason: 'visible spring rebound');
        expect(changes, [4]);
        expect(t.hasRunningAnimations, isFalse);

        // Reverse a fast release without remounting the page or changing the
        // direction of a pending selection when the pointer takes ownership.
        final g = await t.startGesture(t.getCenter(find.byType(PageView)));
        for (var i = 0; i < 6; i++) {
          await g.moveBy(const Offset(45, 0));
          await t.pump(tick);
        }
        await g.up();
        await t.pump(tick * 3);
        final sample = controller.page!;
        final reverse = await t.startGesture(
          t.getCenter(find.byType(PageView)),
        );
        await t.pump();
        expect(controller.page, closeTo(sample, .001));
        for (var i = 0; i < 6; i++) {
          await reverse.moveBy(const Offset(-45, 0));
          await t.pump(tick);
        }
        await reverse.up();
        await t.pumpAndSettle();
        expect(controller.page!.round(), 4);
        expect(t.takeException(), isNull);
        expect(t.hasRunningAnimations, isFalse);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
