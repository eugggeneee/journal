import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// A single physical coordinate, in tab pitches. Page and label samples
/// are read from this same clock. Only the two endpoints get selected ink.
class TabJourney extends StatefulWidget {
  const TabJourney({
    super.key,
    required this.index,
    required this.enabled,
    required this.child,
  });

  final int index;
  final bool enabled;
  final Widget child;

  static TabDrive? maybeOf(BuildContext context) =>
      context.findAncestorStateOfType<_JourneyState>()?.drive;

  @override
  State<TabJourney> createState() => _JourneyState();
}

class _JourneyState extends State<TabJourney>
    with SingleTickerProviderStateMixin {
  late final drive = TabDrive(this, widget.index);

  void _sync() {
    drive.select(
      widget.index,
      animate:
          widget.enabled &&
          !context.reduceMotion &&
          !MediaQuery.accessibleNavigationOf(context) &&
          TickerMode.valuesOf(context).enabled,
      calm: MotionPolicy.levelOf(context) != 0,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(TabJourney oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  @override
  void dispose() {
    drive.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

class TabDrive extends AnimationController {
  TabDrive(TickerProvider vsync, int initial)
    : target = initial,
      _start = initial.toDouble(),
      _weights = {initial: 1},
      super.unbounded(vsync: vsync, value: initial.toDouble()) {
    addListener(_sample);
    addListener(_publish);
  }

  int target;
  double _start;
  Map<int, double> _weights;
  double previousSeconds = 0, previousPhase = 1;
  double _phase = 1;
  double get phase => _phase;
  SpringDescription spring = Motion.navigation;
  double get seconds =>
      (lastElapsedDuration?.inMicroseconds ?? 0) /
      Duration.microsecondsPerSecond;

  double selection(int index) {
    final a = _weights[index] ?? 0;
    return a + ((index == target ? 1 : 0) - a) * phase;
  }

  // Only affected destinations rebuild. In particular, flying over a
  // skipped tab neither promotes its icon nor updates its label theme.
  final _channels = <int, ValueNotifier<double>>{};
  ValueListenable<double> channel(int index) =>
      _channels.putIfAbsent(index, () => ValueNotifier(selection(index)));
  void _publish() {
    for (final MapEntry(key: index, value: channel) in _channels.entries) {
      channel.value = selection(index);
    }
  }

  @override
  void dispose() {
    for (final channel in _channels.values) {
      channel.dispose();
    }
    super.dispose();
  }

  late SpringSimulation _handoff;
  void _sample() {
    // The returning tail belongs only to the capsule. A normalized
    // spring avoids division by a nearly zero distance on mid-flight taps.
    _phase = isAnimating ? _handoff.x(seconds).clamp(_phase, 1.0) : 1;
  }

  void select(int index, {required bool animate, required bool calm}) {
    if (!animate) {
      target = index;
      _phase = 1;
      if (isAnimating || value != index) value = index.toDouble();
      return;
    }
    if (target == index) return;
    previousSeconds = seconds;
    previousPhase = phase;
    final speed = velocity;
    _weights = {
      for (final i in {..._weights.keys, target})
        if (selection(i) > 0) i: selection(i),
    };
    _start = value;
    target = index;
    if ((_start - target).abs() < .0001 && speed.abs() < .001) {
      value = target.toDouble();
      return;
    }
    spring = calm ? Motion.navigationCalm : Motion.navigation;
    final remaining = target - _start;
    final normalizedSpeed = remaining.abs() < .05
        ? 0.0
        : (speed / remaining).clamp(-4.0, 4.0);
    _handoff = SpringSimulation(spring, 0, 1, normalizedSpeed);
    _phase = 0;
    animateWith(
      SpringSimulation(
        spring,
        _start,
        target.toDouble(),
        speed,
        snapToEnd: true,
        tolerance: const Tolerance(distance: .0005, velocity: .015),
      ),
    );
  }
}
