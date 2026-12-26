import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';

/// Two normalized channels, occupancy and relative hours, share one finite
/// clock. A settled date (including every untouched day) needs no ticker.
class HeatCellMotion extends StatefulWidget {
  const HeatCellMotion({
    super.key,
    required this.target,
    required this.builder,
    required this.child,
  });
  final Offset target;
  final ValueWidgetBuilder<Offset> builder;
  final Widget child;
  @override
  State<HeatCellMotion> createState() => _HeatCellMotionState();
}

class _HeatCellMotionState extends State<HeatCellMotion>
    with SingleTickerProviderStateMixin {
  AnimationController? _clock;
  late Offset _from = widget.target, _to = widget.target;
  Offset _velocity = Offset.zero;
  Duration _span = Duration.zero;

  // Fade, radius and height share the same visible sample on interruptions.
  // A soft-limited tangent carries the incoming velocity without pushing ink
  // outside [0,1]. Both the tangent and the base curve end with zero speed.
  (double, double) _axis(double a, double b, double v, double t, double secs) {
    final rest = 1 - t;
    final blend = 1 - rest * rest * rest * (1 + 3 * t);
    final blendRate = 12 * t * rest * rest / secs;
    // When the new target is still ahead, do not overshoot its intensity.
    // On reversal, retain momentum only towards the available canvas edge.
    final runway = (b - a) * v > 0 ? (b - a).abs() : (v > 0 ? 1 - a : a);
    final limit = math.min(.16, runway);
    final u = secs * t * rest * rest;
    final denom = limit > 0 ? 1 + v.abs() * u / limit : 1.0;
    final tail = limit > 0 ? v * u / denom : 0.0;
    final tailRate = limit > 0 ? v * rest * (1 - 3 * t) / (denom * denom) : 0.0;
    return (
      a + tail + (b - a - tail) * blend,
      tailRate * (1 - blend) + (b - a - tail) * blendRate,
    );
  }

  (Offset, Offset) _sample() {
    final t = _clock?.value ?? 1;
    if (t >= 1 || _span == Duration.zero) return (_to, Offset.zero);
    final secs = _span.inMicroseconds / Duration.microsecondsPerSecond;
    final x = _axis(_from.dx, _to.dx, _velocity.dx, t, secs);
    final y = _axis(_from.dy, _to.dy, _velocity.dy, t, secs);
    return (Offset(x.$1, y.$1), Offset(x.$2, y.$2));
  }

  void _sync() {
    final span = context.motion(Motion.short);
    final visible = TickerMode.valuesOf(context).enabled;
    final target = widget.target;
    if (!visible || span == Duration.zero) {
      _clock?.stop();
      _span = Duration.zero;
      _from = _to = target;
      _velocity = Offset.zero;
      return;
    }
    if (target == _to && (_clock?.isAnimating != true || span == _span)) return;
    final (point, speed) = _sample();
    _from = point;
    _velocity = speed;
    _to = target;
    if (point == target && speed == Offset.zero) {
      _clock?.stop();
      _span = Duration.zero;
      return;
    }
    _span = span;
    final clock = _clock ??= AnimationController(
      vsync: this,
      animationBehavior: AnimationBehavior.preserve,
    );
    clock.duration = span;
    clock.forward(from: 0);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(HeatCellMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  Widget build(BuildContext context) {
    // Keep the visual/semantics subtree mounted when its first edit allocates
    // the ticker. Untouched dates share an inert, listener-free animation.
    return AnimatedBuilder(
      animation: _clock ?? const AlwaysStoppedAnimation<double>(1),
      child: widget.child,
      builder: (context, child) => widget.builder(context, _sample().$1, child),
    );
  }

  @override
  void dispose() {
    _clock?.dispose();
    super.dispose();
  }
}
