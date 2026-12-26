import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Одна шкала времени для всех частей карточки. Меняем только отрисовку.
/// При быстрой смене данных предыдущий текст и его действия не остаются в дереве.
class MotionScene extends StatefulWidget {
  const MotionScene({
    super.key,
    required this.revision,
    required this.child,
    this.enter = true,
    this.enabled = true,
    this.brief = false,
  });

  final Object? revision;
  final Widget child;
  final bool enter, enabled, brief;

  @override
  State<MotionScene> createState() => _MotionSceneState();
}

class _MotionSceneState extends State<MotionScene>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1);
  bool get _active =>
      !context.reduceMotion && TickerMode.valuesOf(context).enabled;
  bool _first = true;
  bool _pulse = false;
  bool _calm = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_first && widget.enter) _start(pulse: false);
    _first = false;
    if ((!_active || Motion.off) && _clock.isAnimating) _clock.value = 1;
  }

  void _start({required bool pulse}) {
    // Coalesce updates while a scene is landing. The incoming content and its
    // semantics are already live; never rewind a visible parent or its rows.
    if (!_active || !widget.enabled || Motion.off || _clock.isAnimating) return;
    _pulse = pulse;
    _calm = Motion.level == 1;
    _clock.duration = pulse || widget.brief || _calm
        ? Motion.short
        : Motion.long;
    _clock.forward(from: 0);
  }

  @override
  void didUpdateWidget(MotionScene oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled || Motion.off) {
      if (_clock.isAnimating) _clock.value = 1;
    } else if (oldWidget.revision != widget.revision) {
      _start(pulse: true);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _SceneClock(
    clock: _clock,
    pulse: _pulse,
    calm: _calm,
    child: widget.child,
  );
}

class _SceneClock extends InheritedWidget {
  const _SceneClock({
    required this.clock,
    required this.pulse,
    required this.calm,
    required super.child,
  });
  final bool pulse, calm;
  final Animation<double> clock;

  @override
  bool updateShouldNotify(_SceneClock oldWidget) =>
      oldWidget.clock != clock ||
      oldWidget.calm != calm ||
      oldWidget.pulse != pulse;
}

enum MotionRole { title, detail, action, ornament, row, badge }

class MotionPart extends StatelessWidget {
  const MotionPart({
    super.key,
    required this.child,
    this.stage = 0,
    this.role = MotionRole.detail,
    this.reverse = false,
  });

  final Widget child;
  final int stage;
  final MotionRole role;
  final bool reverse;

  // Свободный отклик декора. Оболочка (1-t)² гасит и смещение,
  // и скорость точно на последнем кадре общей сцены.
  static double _spring(double t) {
    final rest = 1 - t;
    return rest *
        rest *
        math.exp(-3.4 * t) *
        (math.cos(8 * t) + .675 * math.sin(8 * t));
  }

  @override
  Widget build(BuildContext context) {
    final scene = context.dependOnInheritedWidgetOfExactType<_SceneClock>();
    if (scene == null) return child;
    final start = stage.clamp(0, 5) * .078;
    final ornament = role == MotionRole.ornament;
    final badge = role == MotionRole.badge;
    return AnimatedBuilder(
      animation: scene.clock,
      child: child,
      builder: (context, content) {
        final calm = scene.calm;
        final t = calm || scene.pulse
            ? scene.clock.value
            : ((scene.clock.value - start) / (1 - start)).clamp(0.0, 1.0);
        // A data refresh is not a second entrance. A single asymmetrical breath
        // starts and ends at rest, peaks at 1/3 and leaves reading text anchored.
        final rest = 1 - t;
        final breath = 45.5625 * t * t * rest * rest * rest * rest;
        final fade = scene.pulse
            ? breath * .16
            : 1 - Motion.effects.transform(t);
        final left = calm
            ? 0.0
            : scene.pulse
            ? breath * (ornament || badge ? .54 : .13)
            : ornament || badge
            ? _spring(t)
            : 1 - Motion.decelerate.transform(t);
        final dy = switch (role) {
          MotionRole.title => scene.pulse ? 0.0 : 4.0,
          MotionRole.detail => scene.pulse ? 0.0 : 3.0,
          MotionRole.ornament => 14.0,
          MotionRole.action => scene.pulse ? 0.0 : 3.0,
          MotionRole.badge || MotionRole.row => 0.0,
        };
        final scale =
            1 -
            left *
                (ornament
                    ? .11
                    : badge
                    ? .08
                    : 0);
        final stretch = ornament || badge ? left * (1 - left) : 0.0;
        final direction = reverse ? -1.0 : 1.0;
        return Opacity(
          opacity:
              1 -
              fade *
                  (calm
                      ? .16
                      : ornament
                      ? .65
                      : .36),
          child: Transform(
            alignment: role == MotionRole.row
                ? AlignmentDirectional.centerStart
                : Alignment.center,
            transformHitTests: false,
            transform: Matrix4.identity()
              ..translateByDouble(0, dy * left * direction, 0, 1)
              ..rotateZ(ornament ? direction * left * .24 : 0)
              ..scaleByDouble(
                scale + .42 * stretch,
                scale - .33 * stretch,
                1,
                1,
              ),
            child: content,
          ),
        );
      },
    );
  }
}

/// Локальный отклик без повторного появления при прокрутке.
class MotionChange extends StatelessWidget {
  const MotionChange({
    super.key,
    required this.value,
    required this.child,
    this.role = MotionRole.badge,
  });
  final Object? value;
  final Widget child;
  final MotionRole role;

  @override
  Widget build(BuildContext context) => MotionScene(
    revision: value,
    brief: true,
    enter: false,
    child: MotionPart(role: role, child: child),
  );
}
