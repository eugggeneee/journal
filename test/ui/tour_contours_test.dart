import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/tour/tour_anchor.dart';
import 'package:journal/ui/tour/tour_steps.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  Future<TourContour> contour(
    WidgetTester tester,
    TourTarget target,
    Widget child,
  ) async {
    final anchors = TourAnchors();
    final canvas = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TourScope(
            anchors: anchors,
            active: true,
            child: SizedBox.expand(
              key: canvas,
              child: Align(
                alignment: Alignment.topLeft,
                child: TourAnchor(target: target, child: child),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final box = canvas.currentContext!.findRenderObject()! as RenderBox;
    return anchors.contourFor(target, box)!;
  }

  testWidgets('рамка дня повторяет асимметричное скругление поверхности', (
    tester,
  ) async {
    const radius = BorderRadius.only(
      bottomLeft: Radius.circular(48),
      bottomRight: Radius.circular(20),
    );
    final result = await contour(
      tester,
      TourTarget.dayCard,
      const ClipRRect(
        borderRadius: radius,
        child: SizedBox(width: 240, height: 100),
      ),
    );
    final expected = radius.toRRect(const Rect.fromLTWH(0, 0, 240, 100));
    for (var y = 1; y < 100; y += 3) {
      for (var x = 1; x < 240; x += 3) {
        final point = Offset(x + .3, y + .3);
        expect(result.path.contains(point), expected.contains(point));
      }
    }
  });

  testWidgets('у плиток действий отдельные контуры, стыки остаются видны', (
    tester,
  ) async {
    final result = await contour(
      tester,
      TourTarget.quickActions,
      SizedBox(
        width: 304,
        height: 64,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < 3; i++) ...[
              if (i > 0) const SizedBox(width: 2),
              Expanded(
                child: GroupTile(
                  index: i,
                  count: 3,
                  color: const Color(0xffccd4f6),
                  onTap: () {},
                  child: const SizedBox.shrink(),
                ),
              ),
            ],
          ],
        ),
      ),
    );
    expect(result.path.computeMetrics().length, 3);
    expect(result.path.contains(const Offset(101, 32)), isFalse);
    expect(result.path.contains(const Offset(203, 32)), isFalse);
    expect(result.path.contains(const Offset(5, 5)), isFalse);
    expect(result.path.contains(const Offset(50, 32)), isTrue);
  });

  testWidgets('рамки календаря следуют высоте выбранного и обычного дня', (
    tester,
  ) async {
    final result = await contour(
      tester,
      TourTarget.dayStrip,
      SizedBox(
        width: 150,
        height: 76,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 1; i < 4; i++)
              Expanded(
                child: CalendarDate(
                  date: DateTime(2026, 11, i),
                  selected: i == 2,
                  onTap: () {},
                ),
              ),
          ],
        ),
      ),
    );
    expect(result.path.computeMetrics().length, 3);
    expect(result.path.contains(const Offset(25, 4)), isFalse);
    expect(result.path.contains(const Offset(75, 4)), isTrue);
    expect(result.path.contains(const Offset(125, 4)), isFalse);
    expect(result.path.contains(const Offset(50, 38)), isFalse);
  });
}
