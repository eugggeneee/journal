import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Contact is an event, not a boolean sampled once per frame. A tap which
/// starts and ends inside one vsync still transfers momentum to the skin.
class ContactDrive extends AnimationController {
  ContactDrive(TickerProvider vsync)
    : super.unbounded(
        vsync: vsync,
        animationBehavior: AnimationBehavior.preserve,
      );

  // One ticker samples all three modes. The mass at the far shoulder
  // follows the finger later, so it can keep travelling after lift-off.
  _Mode? _core, _bias;
  double _strike = 0;
  double get _seconds => (lastElapsedDuration?.inMicroseconds ?? 0) / 1e6;
  double _sample(_Mode? mode) => mode == null
      ? 0
      : isAnimating
      ? mode.x(_seconds)
      : mode.goal;
  double _speed(_Mode? mode) => isAnimating ? mode?.dx(_seconds) ?? 0 : 0;
  double get core => _sample(_core);
  double get bias => _sample(_bias);
  double get shear => value - core;

  void press({double strike = 0}) {
    _strike = strike.clamp(-1.0, 1.0);
    _fly(1, 0);
  }

  void _fly(double goal, double pulse) {
    final body = _Mode(core, _speed(_core), goal, pulse, heavy: true);
    final axis = _Mode(bias, _speed(_bias), goal * _strike, pulse * _strike);
    final skin = _Mode(value, velocity, goal, pulse);
    _core = body;
    _bias = axis;
    animateWith(_ContactFlight(skin, body, axis));
  }

  void release({required bool cancelled}) {
    // Account only for the part of the press not already in flight.
    final delivered = value + math.max(0.0, velocity) / Motion.contact.omega;
    final missing = cancelled ? 0.0 : (1 - delivered).clamp(0.0, 1.0);
    if (missing == 0 &&
        value == 0 &&
        velocity == 0 &&
        core == 0 &&
        bias == 0 &&
        _speed(_core) == 0 &&
        _speed(_bias) == 0) {
      resetContact();
      return;
    }
    _fly(0, missing);
  }

  /// Обе координаты совпадают при первом показе или выключении анимации.
  void resetContact({bool selected = false}) {
    _strike = 0;
    _bias = null;
    _core = selected ? _Mode(1, 0, 1, 0, heavy: true) : null;
    final target = selected ? 1.0 : 0.0;
    if (isAnimating || value != target) value = target;
  }
}

/// Damped spring plus a short load with zero initial displacement and
/// derivative. Re-grabbing uses the analytic derivative of *both* terms.
class _ContactFlight extends Simulation {
  _ContactFlight(this.skin, this.core, this.axis);
  final _Mode skin, core, axis;
  @override
  double x(double time) => skin.x(time);
  @override
  double dx(double time) => skin.dx(time);
  @override
  bool isDone(double time) =>
      skin.isDone(time) && core.isDone(time) && axis.isDone(time);
}

class _Mode extends Simulation {
  _Mode(this.x0, this.v0, this.goal, this.load, {this.heavy = false})
    : spring = SpringSimulation(
        (heavy
                ? Motion.shoulder
                : goal != 0
                ? Motion.contact
                : Motion.recoil)
            .description,
        x0,
        goal,
        v0,
        tolerance: const Tolerance(distance: .00035, velocity: .012),
      );

  final SpringSimulation spring;
  final double x0, v0, goal, load;

  // A soft push peaking at 56 ms. The second lobe is the recoil.
  final bool heavy;
  double get _rate => heavy ? 17 : 26;
  // Bring the transient pressure and its derivative exactly to zero
  // before the shared ticker stops. The free spring keeps its own tail.
  double _end(double t) => ((t - .40) / .20).clamp(0.0, 1.0);
  double _window(double t) {
    final s = _end(t);
    return 1 - s * s * (3 - 2 * s);
  }

  double _slope(double t) {
    final s = _end(t);
    return -30 * s * (1 - s);
  }

  double _envelope(double u) => load * 2.45 * math.exp(-u);

  @override
  double x(double time) {
    if (time == 0) return x0;
    if (isDone(time)) return goal;
    if (load == 0) return spring.x(time);
    final u = _rate * time;
    return spring.x(time) + _window(time) * _envelope(u) * u * u * (1 - u / 4);
  }

  @override
  double dx(double time) {
    if (time == 0) return v0;
    if (isDone(time)) return 0;
    if (load == 0) return spring.dx(time);
    final u = _rate * time;
    return spring.dx(time) +
        _envelope(u) *
            u *
            (_window(time) * _rate * (2 - 1.75 * u + .25 * u * u) +
                _slope(time) * u * (1 - u / 4));
  }

  @override
  bool isDone(double time) => (load == 0 || time >= .60) && spring.isDone(time);
}
