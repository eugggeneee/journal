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
  bool _active = false;
  bool _first = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _active = !context.reduceMotion && TickerMode.valuesOf(context).enabled;
    if (_first && widget.enter) _start();
    _first = false;
    if (!_active && _clock.isAnimating) _clock.value = 1;
  }

  void _start() {
    if (!_active || !widget.enabled || Motion.off || _clock.isAnimating) return;
    _clock.duration = widget.brief || Motion.level == 1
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
      _start();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _SceneClock(clock: _clock, child: widget.child);
}

class _SceneClock extends InheritedWidget {
  const _SceneClock({required this.clock, required super.child});
  final Animation<double> clock;

  @override
  bool updateShouldNotify(_SceneClock oldWidget) => oldWidget.clock != clock;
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

  @override
  Widget build(BuildContext context) {
    final scene = context.dependOnInheritedWidgetOfExactType<_SceneClock>();
    if (scene == null) return child;
    final start = stage.clamp(0, 5) * .065;
    final ornament = role == MotionRole.ornament;
    final badge = role == MotionRole.badge;
    return AnimatedBuilder(
      animation: scene.clock,
      child: child,
      builder: (context, content) {
        final calm = Motion.level != 0;
        final t = calm
            ? scene.clock.value
            : ((scene.clock.value - start) / (1 - start)).clamp(0.0, 1.0);
        final fade = 1 - Motion.effects.transform(t);
        final left = calm
            ? 0.0
            : 1 -
                  (ornament || badge ? Motion.spatial : Motion.decelerate)
                      .transform(t);
        final dy = switch (role) {
          MotionRole.title => 7.0,
          MotionRole.detail => 5.0,
          MotionRole.ornament => 9.0,
          MotionRole.action => 3.0,
          MotionRole.badge || MotionRole.row => 0.0,
        };
        final scale =
            1 -
            left *
                (ornament
                    ? .16
                    : badge
                    ? .10
                    : role == MotionRole.row
                    ? .014
                    : 0);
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
              ..rotateZ(ornament ? direction * left * .14 : 0)
              ..scaleByDouble(scale, scale, 1, 1),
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
