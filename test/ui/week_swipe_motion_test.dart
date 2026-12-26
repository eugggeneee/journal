import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/schedule/week_swipe.dart';
import 'package:material_ui/material_ui.dart';

const header = ValueKey('toolbar');
const content = ValueKey('agenda-content');

Widget view(
  ValueChanged<int> shift, {
  bool reduce = false,
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduce),
    child: Directionality(
      textDirection: direction,
      child: WeekSwipe(
        onShift: shift,
        header: const SizedBox(key: header, height: 48),
        agenda: const ColoredBox(key: content, color: Color(0xff453d70)),
      ),
    ),
  ),
);

void main() {
  setUp(() {
    final level = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = level);
  });

  testWidgets(
    'a horizontal pull is direct, bounded, and cancellable; toolbar never moves',
    (t) async {
      final shifts = <int>[];
      await t.pumpWidget(view(shifts.add));
      final body = find.byKey(content);
      final still = t.getRect(body), top = t.getRect(find.byKey(header));
      final g = await t.startGesture(still.center);
      await g.moveBy(const Offset(-26, 0));
      await t.pump();
      await g.moveBy(const Offset(-11, 0));
      await t.pump();
      final dx = t.getRect(body).left - still.left;
      expect(dx, inExclusiveRange(-14, 0));
      // Holding at an arbitrary point schedules no catch-up under the finger.
      await t.pump(const Duration(milliseconds: 100));
      expect(t.getRect(body).left - still.left, closeTo(dx, .001));
      await g.moveBy(const Offset(-250, 0));
      await t.pump();
      expect(t.getRect(body).left - still.left, inInclusiveRange(-14, dx));
      expect(t.getRect(find.byKey(header)), top);
      expect(shifts, isEmpty);
      await g.cancel();
      await t.pumpAndSettle();
      expect(shifts, isEmpty);
      expect(t.getRect(body), still);
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  for (final direction in TextDirection.values) {
    testWidgets(
      'one release commits exactly one week; reduce motion keeps navigation: ${direction.name}',
      (t) async {
        final shifts = <int>[];
        await t.pumpWidget(
          view(shifts.add, reduce: true, direction: direction),
        );
        final body = find.byKey(content);
        final still = t.getRect(body);
        final g = await t.startGesture(still.center);
        await g.moveBy(const Offset(-30, 0));
        await t.pump();
        await g.moveBy(const Offset(-80, 0));
        await t.pump();
        expect(t.getRect(body), still);
        expect(shifts, isEmpty);
        await g.up();
        await t.pumpAndSettle();
        expect(shifts, [direction == TextDirection.ltr ? 1 : -1]);
        expect(t.getRect(body), still);
        expect(t.hasRunningAnimations, isFalse);
      },
    );
  }
}
