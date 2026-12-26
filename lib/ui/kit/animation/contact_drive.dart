import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

/// Contact is an event, not a boolean sampled once per frame. A tap which
/// starts and ends inside one vsync still transfers momentum to the skin.
class ContactDrive extends AnimationController {
  ContactDrive(TickerProvider vsync)
    : super.unbounded(
        vsync: vsync,
        animationBehavior: AnimationBehavior.preserve,
      );

  void press() => animateWith(_ContactFlight(value, velocity, 1, 0));

  void release({required bool cancelled}) {
    // Account only for the part of the press not already in flight.
    final delivered = value + math.max(0.0, velocity) / 37;
    final missing = cancelled ? 0.0 : (1 - delivered).clamp(0.0, 1.0);
    if (missing == 0 && value == 0 && velocity == 0) {
      resetContact();
      return;
    }
    animateWith(_ContactFlight(value, velocity, 0, missing));
  }

  void resetContact() {
    if (isAnimating || value != 0) value = 0;
  }
}

/// Damped spring plus a short load with zero initial displacement and
/// derivative. Re-grabbing uses the analytic derivative of *both* terms.
class _ContactFlight extends Simulation {
  _ContactFlight(this.x0, this.v0, this.goal, this.load)
    : spring = SpringSimulation(
        SpringDescription.withDampingRatio(
          mass: 1,
          stiffness: goal == 1 ? 1369 : 900,
          ratio: goal == 1 ? .69 : .61,
        ),
        x0,
        goal,
        v0,
        tolerance: const Tolerance(distance: .00035, velocity: .012),
      );

  final SpringSimulation spring;
  final double x0, v0, goal, load;

  // A soft push peaking at 56 ms. The second lobe is the recoil.
  static const _rate = 26.0;
  double _envelope(double u) => load * 2.45 * math.exp(-u);

  @override
  double x(double time) {
    if (time == 0) return x0;
    if (isDone(time)) return goal;
    if (load == 0) return spring.x(time);
    final u = _rate * time;
    return spring.x(time) + _envelope(u) * u * u * (1 - u / 4);
  }

  @override
  double dx(double time) {
    if (time == 0) return v0;
    if (isDone(time)) return 0;
    if (load == 0) return spring.dx(time);
    final u = _rate * time;
    return spring.dx(time) +
        _rate * _envelope(u) * u * (2 - 1.75 * u + .25 * u * u);
  }

  @override
  bool isDone(double time) => (load == 0 || time >= .62) && spring.isDone(time);
}
