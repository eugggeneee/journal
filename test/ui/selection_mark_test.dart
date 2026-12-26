import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/physical_motion.dart';
import 'package:journal/ui/kit/animation/selection_mark.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets(
    'галочка родительской фазы повторяет оба исходных конца штриха и не заводит отдельный контроллер',
    (tester) async {
      Widget show(Widget mark) => Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(data: const MediaQueryData(), child: mark),
      );
      CustomPainter stroke() =>
          tester.widget<CustomPaint>(find.byType(CustomPaint)).painter!;
      await tester.pumpWidget(
        show(const SelectionMark(selected: false, color: Colors.black)),
      );
      final empty = stroke();
      await tester.pumpWidget(
        show(const SelectionMark(selected: true, color: Colors.black)),
      );
      await tester.pumpAndSettle();
      final full = stroke();
      expect(full.shouldRepaint(empty), isTrue);
      for (final (fraction, expected) in [
        (-.02, empty),
        (0.0, empty),
        (1.0, full),
        (1.02, full),
      ]) {
        await tester.pumpWidget(
          show(SelectionMark.progress(fraction: fraction, color: Colors.black)),
        );
        expect(stroke().shouldRepaint(expected), isFalse);
        expect(find.byType(MotionValue), findsNothing);
        expect(tester.hasRunningAnimations, isFalse);
      }
      await tester.pumpWidget(
        show(const SelectionMark.progress(fraction: .35, color: Colors.black)),
      );
      expect(stroke().shouldRepaint(empty), isTrue);
      expect(stroke().shouldRepaint(full), isTrue);
    },
  );
}
