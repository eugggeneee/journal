import 'package:material_ui/material_ui.dart';

import 'physical_motion.dart';

/// Штрих следует от короткого плеча галочки к длинному и стирается при отмене.
/// Смысл выбранного состояния озвучивает родительский элемент управления.
class SelectionMark extends StatelessWidget {
  const SelectionMark({
    super.key,
    required this.selected,
    required this.color,
    this.size = 20,
  }) : _progress = null;

  /// Reuses a parent's actual animation sample; no second ticker or timeline.
  const SelectionMark.progress({
    super.key,
    required double fraction,
    required this.color,
    this.size = 20,
  }) : _progress = fraction,
       selected = fraction >= .5;

  final double? _progress;
  final bool selected;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    Widget paint(double fraction) => CustomPaint(
      size: Size.square(size),
      painter: _CheckStroke(fraction.clamp(0, 1), color),
    );
    if (_progress case final fraction?) return paint(fraction);
    final target = selected ? 1.0 : 0.0;
    return MotionValue(
      target: target,
      domain: MotionDomain.effects,
      speed: MotionSpeed.fast,
      builder: (context, fraction, _) => paint(fraction),
    );
  }
}

class _CheckStroke extends CustomPainter {
  const _CheckStroke(this.fraction, this.color);
  final double fraction;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (fraction <= 0 || size.isEmpty) return;
    final start = Offset(size.width * .17, size.height * .52);
    final corner = Offset(size.width * .40, size.height * .75);
    final end = Offset(size.width * .83, size.height * .29);
    final first = (corner - start).distance;
    final second = (end - corner).distance;
    final drawn = (first + second) * fraction;
    final path = Path()..moveTo(start.dx, start.dy);
    if (drawn < first) {
      final tip = Offset.lerp(start, corner, drawn / first)!;
      path.lineTo(tip.dx, tip.dy);
    } else {
      final tip = Offset.lerp(corner, end, (drawn - first) / second)!;
      path
        ..lineTo(corner.dx, corner.dy)
        ..lineTo(tip.dx, tip.dy);
    }
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = size.shortestSide * .115,
    );
  }

  @override
  bool shouldRepaint(_CheckStroke old) =>
      fraction != old.fraction || color != old.color;
}
