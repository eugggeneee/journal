import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// The two channels in Material's motion scheme: geometry can make a small
/// return past its destination; opacity, color and quantities must not.
enum MotionDomain { spatial, effects }

enum MotionSpeed { fast, standard, slow }

typedef MotionSampleBuilder = Widget Function(
  BuildContext context,
  double value,
  double velocity,
  Widget? child,
);

/// A scalar driven by spring physics rather than a restarted easing curve.
/// [target] and velocity use the caller's own units (e.g. dp, dp/s). Changes
/// to geometry carry instantaneous velocity, including when reversed. Effects
/// never leave the interval between the visible sample and the new target.
///
/// A freshly mounted element rests at [target] unless [initialValue] is set.
/// Hidden elements and reduced motion settle immediately and never catch up.
class MotionValue extends StatefulWidget {
  const MotionValue({
    super.key,
    required this.target,
    required ValueWidgetBuilder<double> builder,
    this.initialValue,
    this.initialVelocity = 0,
    this.bounds,
    this.speed = MotionSpeed.standard,
    this.domain = MotionDomain.spatial,
    this.enabled = true,
    this.child,
  }) : _builder = builder,
       _sample = null;

  const MotionValue.sampled({
    super.key,
    required this.target,
    required MotionSampleBuilder builder,
    this.initialValue,
    this.initialVelocity = 0,
    this.bounds,
    this.speed = MotionSpeed.standard,
    this.domain = MotionDomain.spatial,
    this.enabled = true,
    this.child,
  }) : _builder = null,
       _sample = builder;

  final double target;
  final double? initialValue;

  /// Velocity in target units/second for a deliberate drag-to-spring handoff.
  /// Sampled only on an explicit entrance or when [enabled] changes from false
  /// to true; ordinary retargets always use the live rendered velocity.
  final double initialVelocity;

  /// Hard layout range (for example `(0.0, 1.0)` for a home-card fold).
  /// Uses a non-oscillating spatial spring and keeps the velocity of a reversal
  /// whenever its future turning point fits. No clamped, invisible overshoot.
  final (double, double)? bounds;
  final MotionSpeed speed;
  final MotionDomain domain;
  final bool enabled;
  final Widget? child;
  final ValueWidgetBuilder<double>? _builder;
  final MotionSampleBuilder? _sample;

  @override
  State<MotionValue> createState() => _MotionValueState();
}

// The closed form reconstructs start as end + (start - end). On
// reversal that subtraction can cost one ulp, enough for a different
// contour key. The event frame must reuse the exact rendered sample.
class _AnchoredSpring extends SpringSimulation {
  _AnchoredSpring(
    SpringDescription spring,
    this.origin,
    double end,
    this.speed, {
    required super.snapToEnd,
    required super.tolerance,
  }) : super(spring, origin, end, speed);
  final double origin, speed;

  @override
  double x(double time) => time == 0 ? origin : super.x(time);

  @override
  double dx(double time) => time == 0 ? speed : super.dx(time);
}

class _MotionValueState extends State<MotionValue>
    with SingleTickerProviderStateMixin {
  late final _position = AnimationController.unbounded(
    vsync: this,
    value: widget.initialValue ?? widget.target,
    animationBehavior: AnimationBehavior.preserve,
  );
  (double, MotionSpeed, MotionDomain, int, (double, double)?)? _flight;
  bool _fresh = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync(release: _fresh && widget.initialValue != null);
    _fresh = false;
  }

  @override
  void didUpdateWidget(MotionValue oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync(release: !oldWidget.enabled && widget.enabled);
  }

  void _sync({required bool release}) {
    final target = widget.target;
    final bounds = widget.bounds;
    assert(
      bounds == null ||
          (bounds.$1.isFinite &&
              bounds.$2.isFinite &&
              target >= bounds.$1 &&
              target <= bounds.$2),
    );
    assert(
      target.isFinite &&
          widget.initialVelocity.isFinite &&
          (widget.initialValue?.isFinite ?? true),
    );
    final animate =
        widget.enabled &&
        !context.reduceMotion &&
        TickerMode.valuesOf(context).enabled;
    if (!animate) {
      _flight = null;
      if (_position.isAnimating || _position.value != target)
        _position.value = target;
      return;
    }
    final level = MotionPolicy.levelOf(context);
    final next = (target, widget.speed, widget.domain, level, bounds);
    if (_flight == next) return;
    _flight = next;
    final raw = _position.value;
    final now = bounds == null ? raw : raw.clamp(bounds.$1, bounds.$2);
    final distance = target - now;
    var velocity = release
        ? widget.initialVelocity
        : raw == now
        ? _position.velocity
        : 0.0;
    if (distance == 0 && velocity == 0) {
      // A→B→A before the first vsync: cancel the *old* flight even though
      // its currently rendered value is already exactly the new destination.
      if (_position.isAnimating || raw != target) _position.value = target;
      return;
    }

    final calm = level == 1;
    final effect = widget.domain == MotionDomain.effects;
    final bounded = effect || calm || bounds != null;
    // Free geometry gets one restrained, visible return (about 4% for a
    // small control, 2% for an ordinary shape, 1.3% for a large surface).
    // Increase elasticity without extending its landing at 60/120 Hz.
    // Effects, hard layout bounds and Calm keep their aperiodic profiles.
    final (frequency, damping) = switch ((widget.speed, bounded, calm)) {
      (MotionSpeed.fast, _, true) => (72.0, 1.0),
      (MotionSpeed.standard, _, true) => (58.0, 1.0),
      (MotionSpeed.slow, _, true) => (49.0, 1.0),
      (MotionSpeed.fast, true, _) => (54.0, 1.0),
      (MotionSpeed.standard, true, _) => (35.0, 1.0),
      (MotionSpeed.slow, true, _) => (27.0, 1.0),
      (MotionSpeed.fast, false, _) => (42.0, .71),
      (MotionSpeed.standard, false, _) => (30.0, .78),
      (MotionSpeed.slow, false, _) => (24.0, .81),
    };
    if (release) {
      // A late pointer packet at tiny remaining distance must not fling the
      // surface far beyond its resting place. Internal handoffs are not capped.
      final limit = 2 * frequency * distance.abs();
      velocity = velocity.clamp(-limit, limit);
      if (distance == 0) {
        if (_position.isAnimating || _position.value != target)
          _position.value = target;
        return;
      }
    }
    if (bounds != null && !effect) {
      velocity = _safeVelocity(now, target, velocity, frequency, bounds);
    } else if (bounded) {
      if (distance == 0) {
        _position.value = target;
        return;
      }
      // A critically damped spring is monotone precisely when its directed
      // initial speed lies between zero and omega * remaining distance.
      // Preserve permissible momentum rather than clipping the output later.
      final direction = distance.sign;
      velocity =
          direction *
          (velocity * direction).clamp(0.0, frequency * distance.abs());
    }
    final travel = math.max(distance.abs(), velocity.abs() / frequency);
    _position.animateWith(
      _AnchoredSpring(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: frequency * frequency,
          ratio: damping,
        ),
        now,
        target,
        velocity,
        snapToEnd: true,
        tolerance: Tolerance(
          distance: math.max(1e-9, .00035 * travel),
          velocity: math.max(1e-9, .012 * travel),
        ),
      ),
    );
  }

  // A critically damped unit-mass spring has at most one turning point.
  // In distance units q=v/ω, d=goal−start, its extremum is exactly
  // goal + (q−d)·exp(−q/(q−d)). Check it once at retarget, never per frame.
  // Only an unsafe incoming speed needs projection; a legal reversal keeps C¹.
  static double _safeVelocity(
    double start,
    double goal,
    double v,
    double omega,
    (double, double) range,
  ) {
    if (v == 0) return 0;
    final (lo, hi) = range;
    if ((start == lo && v < 0) || (start == hi && v > 0)) return 0;
    final d = goal - start;
    if (goal == hi && v > 0) return math.min(v, omega * d);
    if (goal == lo && v < 0) return math.max(v, omega * d);
    bool fits(double speed) {
      final q = speed / omega, b = q - d;
      if (b == 0 || q.sign != b.sign) return true;
      final extremum = goal + b * math.exp(-q / b);
      return extremum >= lo && extremum <= hi;
    }

    if (fits(v)) return v;
    var safe = 0.0, unsafe = v;
    for (var i = 0; i < 24; i++) {
      final mid = (safe + unsafe) * .5;
      if (fits(mid)) {
        safe = mid;
      } else {
        unsafe = mid;
      }
    }
    return safe;
  }

  @override
  void dispose() {
    _position.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _position,
    child: widget.child,
    builder: (context, child) =>
        widget._sample?.call(
          context,
          _position.value,
          _position.velocity,
          child,
        ) ??
        widget._builder!(context, _position.value, child),
  );
}
