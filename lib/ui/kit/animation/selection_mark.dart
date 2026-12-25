import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Штрих следует от короткого плеча галочки к длинному и стирается при отмене.
/// Смысл выбранного состояния озвучивает родительский элемент управления.
class SelectionMark extends StatefulWidget {
  const SelectionMark({
    super.key,
    required this.selected,
    required this.color,
    this.size = 20,
  });

  final bool selected;
  final Color color;
  final double size;

  @override
  State<SelectionMark> createState() => _SelectionMarkState();
}

class _SelectionMarkState extends State<SelectionMark>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController.unbounded(
    vsync: this,
    value: widget.selected ? 1 : 0,
  );

  void _sync() => Motion.springTo(
    _progress,
    widget.selected ? 1 : 0,
    spatial: false,
    speed: MotionSpeed.normal,
    enabled: !context.reduceMotion && TickerMode.valuesOf(context).enabled,
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(SelectionMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.selected != oldWidget.selected) _sync();
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _progress,
    builder: (_, _) => CustomPaint(
      size: Size.square(widget.size),
      painter: _CheckStroke(_progress.value.clamp(0, 1), widget.color),
    ),
  );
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
