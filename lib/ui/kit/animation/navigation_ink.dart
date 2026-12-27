import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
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
      speed: MotionSpeed.standard,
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
          // Ownership is continuous too. A new destination cannot punch a
          // hole in the ribbon where a previous tap is still settling.
          Widget gate(int i, List<double> owners) {
            if (i < count - 1) {
              return MotionValue(
                target: i == widget.index ? 1 : 0,
                enabled: active,
                bounds: (0, 1),
                speed: MotionSpeed.standard,
                builder: (_, value, _) => gate(i + 1, [...owners, value]),
              );
            }
            return CustomPaint(
              key: _surface,
              painter: moving
                  ? _Ribbon(
                      _first,
                      _last,
                      _surface,
                      count,
                      tip,
                      tail,
                      paint,
                      owners,
                    )
                  : null,
              child: moving ? bar : restingBar,
            );
          }

          return gate(1, const []);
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
    this.owners,
  );
  final GlobalKey first, last, surface;
  final int count;
  final double tip, tail;
  final Color color;
  final List<double> owners;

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
    double smooth(double v) {
      final t = v.clamp(0.0, 1.0);
      return t * t * (3 - 2 * t);
    }

    // Treat the ribbon as a section of varying thickness. The spine
    // rises into the empty strip above an unrelated glyph, then inflates
    // at its destination. No clipping mask or dependence on tap distance.
    final spanToIdle = (pitch.abs() - 43).clamp(8.0, 30.0);
    final lift = math.min(17.0, y - 4);
    final path = Path();
    final lower = <Offset>[];
    final samples = (2 * half).ceil();
    for (var i = 0; i <= samples; i++) {
      // Cosine spacing keeps the round ends smooth at low speed.
      final dx = -half * math.cos(math.pi * i / samples);
      final px = x + dx;
      final cap = math.max(0.0, dx.abs() - (half - h));
      final fullness = smooth((px - c) / (px < c ? l - c : r - c));
      final height =
          math.sqrt(math.max(0, h * h - cap * cap)) *
          (fullness + (1 - fullness) * waist / h);
      var bypass = 0.0;
      for (var j = 0; j < owners.length; j++) {
        final d = (px - start.dx - pitch * (j + 1)).abs();
        final near = 1 - smooth((d - 13) / spanToIdle);
        bypass = math.max(bypass, near * (1 - smooth(owners[j] * 2.15)));
      }
      final spine = y - lift * bypass;
      final radius = height * (1 - .78 * bypass);
      if (i == 0) {
        path.moveTo(px, spine - radius);
      } else {
        path.lineTo(px, spine - radius);
      }
      lower.add(Offset(px, spine + radius));
    }
    for (final pt in lower.reversed) {
      path.lineTo(pt.dx, pt.dy);
    }
    path.close();
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(_Ribbon old) =>
      tip != old.tip ||
      tail != old.tail ||
      count != old.count ||
      !listEquals(owners, old.owners) ||
      color != old.color;
}
