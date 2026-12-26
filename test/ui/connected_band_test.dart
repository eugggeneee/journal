import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final hz in [60, 120]) {
    for (final direction in TextDirection.values) {
      testWidgets('Стыки, отмена и повторный ввод: $hz Гц, $direction', (
        t,
      ) async {
        t.view.physicalSize = const Size(320, 740);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        final step = Duration(microseconds: (1000000 / hz).round());
        final actions = <int>[];
        Widget host({int mode = 0, int selected = 0, double width = 300}) =>
            MaterialApp(
              home: Material(
                child: Directionality(
                  textDirection: direction,
                  child: MotionPolicy(
                    level: mode,
                    child: Center(
                      child: SizedBox(
                        width: width,
                        child: ExpressiveSwitch<int>(
                          segments: [
                            for (var i = 0; i < 3; i++)
                              ButtonSegment(value: i, label: Text('$i')),
                          ],
                          segmentKeys: {
                            for (var i = 0; i < 3; i++)
                              i: ValueKey('segment-$i'),
                          },
                          value: selected,
                          onChanged: actions.add,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
        Finder cell(int i) => find.byKey(ValueKey('segment-$i'));
        Rect surface(int i) => t.getRect(
          find.descendant(of: cell(i), matching: find.byType(Container)).first,
        );
        List<Rect> paint() =>
            [for (var i = 0; i < 3; i++) surface(i)]
              ..sort((a, b) => a.left.compareTo(b.left));
        List<Rect> layout() => [
          for (var i = 0; i < 3; i++) ...[
            t.getRect(cell(i)),
            t.getRect(find.text('$i')),
          ],
        ];
        await t.pumpWidget(host());
        await t.pumpAndSettle();
        final rest = paint(), slots = layout();
        void check() {
          final p = paint();
          expect(p.first.left, rest.first.left);
          expect(p.last.right, rest.last.right);
          for (var i = 1; i < 3; i++) {
            expect(p[i].left - p[i - 1].right, closeTo(2, .001));
          }
          expect(layout(), slots);
        }

        final middle = await t.startGesture(t.getCenter(cell(1)));
        await t.pump();
        for (var i = 0; i < hz ~/ 10; i++) {
          await t.pump(step);
          check();
        }
        final held = paint();
        expect(held[1].width, greaterThan(rest[1].width + 10));
        await middle.cancel();
        await t.pump();
        expect(paint(), held);
        await t.pump(step);
        final before = paint();
        final next = await t.startGesture(t.getCenter(cell(2)));
        await t.pump();
        expect(paint(), before);
        await t.pump(step * 3);
        check();
        await next.up();
        expect(actions, [2]);
        final lift = paint();
        await t.pumpWidget(host(selected: 2));
        expect(paint(), lift);
        await t.pump(step * 3);
        check();
        await t.pumpWidget(host(mode: 2, selected: 2));
        expect(paint(), rest);
        await t.pumpWidget(host(selected: 2));
        await t.pumpAndSettle();
        expect(paint(), rest);
        final drag = await t.startGesture(t.getCenter(cell(0)));
        await t.pump();
        await t.pump(step * 3);
        await drag.moveBy(const Offset(0, 60));
        await t.pumpWidget(host(selected: 2, width: 276));
        await drag.cancel();
        await t.pumpAndSettle();
        expect(surface(1).width, closeTo((276 - 4) / 3, .001));
        expect(actions, [2]);
        expect(t.hasRunningAnimations, isFalse);
      });
    }
  }
}
