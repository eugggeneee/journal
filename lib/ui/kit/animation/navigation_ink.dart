import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'physical_motion.dart';

/// One moving capsule. The two measured centres already include the system
/// insets, font metrics and writing direction of the real NavigationBar.
class NavigationInk extends StatefulWidget {
  const NavigationInk({
    super.key,
    required this.index,
    required this.count,
    required this.enabled,
    required this.bar,
  });
  final int index, count;
  final bool enabled;
  final Widget Function(Key first, Key last, bool moving) bar;

  @override
  State<NavigationInk> createState() => _NavigationInkState();
}

class _NavigationInkState extends State<NavigationInk> {
  final _first = GlobalKey(), _last = GlobalKey(), _surface = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final active = widget.enabled && MotionPolicy.levelOf(context) == 0;
    final target = widget.index.toDouble();
    final count = widget.count;
    final paint =
        NavigationBarTheme.of(context).indicatorColor ??
        Theme.of(context).colorScheme.secondaryContainer;
    final restingBar = widget.bar(_first, _last, false);
    return MotionValue(
      target: target,
      enabled: active,
      speed: MotionSpeed.fast,
      bounds: (0, count - 1.0),
      child: widget.bar(_first, _last, true),
      builder: (context, tip, bar) => MotionValue(
        target: target,
        enabled: active,
        speed: MotionSpeed.slow,
        bounds: (0, count - 1.0),
        child: bar,
        builder: (_, tail, bar) {
          final moving = active && (tip != target || tail != target);
          return CustomPaint(
            key: _surface,
            painter: moving
                ? _Ribbon(_first, _last, _surface, count, tip, tail, paint)
                : null,
            child: moving ? bar : restingBar,
          );
        },
      ),
    );
  }
}

class _Ribbon extends CustomPainter {
  const _Ribbon(
    this.first,
    this.last,
    this.surface,
    this.count,
    this.tip,
    this.tail,
    this.color,
  );
  final GlobalKey first, last, surface;
  final int count;
  final double tip, tail;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final ancestor = surface.currentContext?.findRenderObject();
    Offset center(GlobalKey key) {
      final box = key.currentContext!.findRenderObject()! as RenderBox;
      return box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: ancestor,
      );
    }

    final start = center(first), end = center(last);
    final pitch = (end.dx - start.dx) / (count - 1);
    final x = start.dx + pitch * (.46 * tip + .54 * tail);
    final y = start.dy;
    final pull = (tip - tail) * pitch;
    final span = math.sqrt(1 + pull * pull) - 1;
    final stretch = span / (span + 50);
    final half = 30 + 46 * stretch;
    final h = 16 - 2.8 * stretch;
    final waist = h - 16 * stretch;
    final l = x - half + h, r = x + half - h;
    final c = x - 5 * pull / (50 + span);
    // Opposite shoulders are tangent to the circular ends. The narrow
    // neck opens on departure and disappears as the trailing edge arrives.
    final path = Path()
      ..moveTo(l, y - h)
      ..cubicTo(
        l + (c - l) * .44,
        y - h,
        c - (c - l) * .52,
        y - waist,
        c,
        y - waist,
      )
      ..cubicTo(
        c + (r - c) * .52,
        y - waist,
        r - (r - c) * .44,
        y - h,
        r,
        y - h,
      )
      ..arcToPoint(Offset(r, y + h), radius: Radius.circular(h))
      ..cubicTo(
        r - (r - c) * .44,
        y + h,
        c + (r - c) * .52,
        y + waist,
        c,
        y + waist,
      )
      ..cubicTo(
        c - (c - l) * .52,
        y + waist,
        l + (c - l) * .44,
        y + h,
        l,
        y + h,
      )
      ..arcToPoint(Offset(l, y - h), radius: Radius.circular(h))
      ..close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Ribbon old) =>
      tip != old.tip ||
      tail != old.tail ||
      count != old.count ||
      color != old.color;
}
