import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Разрешает фоновую работу только выбранной вкладке после передачи кадра.
class TabWorkMode extends InheritedWidget {
  const TabWorkMode({super.key, required this.active, required super.child});
  final bool active;

  static bool activeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TabWorkMode>()?.active ?? true;

  @override
  bool updateShouldNotify(TabWorkMode oldWidget) => active != oldWidget.active;
}

/// Горизонтальная передача кадра, как при перелистывании дней расписания.
/// Вкладки остаются смонтированными, но в переходе не получают ввод.
class TabSwitcher extends StatefulWidget {
  const TabSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.enabled = true,
  }) : assert(index >= 0 && index < children.length);

  final int index;
  final List<Widget> children;
  final bool enabled;

  @override
  State<TabSwitcher> createState() => _TabSwitcherState();
}

class _TabSwitcherState extends State<TabSwitcher>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController.unbounded(
    vsync: this,
  )..addStatusListener(_onStatus);
  late final _visited = <int>{widget.index};
  late Map<int, double> _start = {widget.index: 0};
  bool _moving = false;

  bool get _canAnimate =>
      widget.enabled &&
      TickerMode.valuesOf(context).enabled &&
      !context.reduceMotion;

  // Полноэкранные страницы не должны пружинить за наружный край:
  // там нечем заполнить кадр. Внутри непрерывной ленты скорость свободна.
  double get _shift {
    final low = _start.values.reduce((a, b) => a < b ? a : b);
    final high = _start.values.reduce((a, b) => a > b ? a : b);
    return _controller.value.clamp(low, high).toDouble();
  }

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _moving) {
      setState(_settle);
    }
  }

  void _settle() {
    _moving = false;
    _controller.stop();
    _start = {widget.index: 0};
    _controller.value = 0;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_canAnimate) _settle();
  }

  @override
  void didUpdateWidget(TabSwitcher oldWidget) {
    super.didUpdateWidget(oldWidget);
    _visited.removeWhere((i) => i >= widget.children.length);
    _visited.add(widget.index);
    if (!_canAnimate || widget.children.length != oldWidget.children.length) {
      _settle();
      return;
    }
    if (widget.index == oldWidget.index) return;

    // Оставляем координаты видимых страниц в той же системе отсчёта.
    // Это сохраняет не только положение кадра, но и скорость контроллера
    // при смене цели. Новая страница всегда соседняя с видимым краем.
    final previousShift = _shift;
    final offsets = {
      for (final entry in _start.entries)
        if ((entry.value - previousShift).abs() < 1) entry.key: entry.value,
    };
    if (offsets.isEmpty) offsets[oldWidget.index] = previousShift;
    if (!offsets.containsKey(widget.index)) {
      final forward = widget.index > oldWidget.index;
      final edge = offsets.values.reduce(
        (a, b) => forward ? (a > b ? a : b) : (a < b ? a : b),
      );
      offsets[widget.index] = edge + (forward ? 1 : -1);
    }
    final target = offsets[widget.index]!;
    if ((target - previousShift).abs() < .0003) {
      _settle();
      return;
    }
    if (_controller.value != previousShift) {
      // Пружина встретила край ленты. Начинаем с нарисованной позиции,
      // а не со скрытого перелёта за краем.
      _controller.value = previousShift;
    }
    _start = offsets;
    _moving = true;
    final distance = (target - previousShift).abs();
    final duration =
        Motion.dayPage * (0.50 + distance * 0.50).clamp(0.52, 1.50);
    // Input, foreground work and the final full-page frame are one handoff.
    // A tolerance hit or an invisible overshoot cannot wake the new page early.
    _controller.animateWith(
      _PageHandoff(
        start: previousShift,
        target: target,
        velocity: _controller.velocity,
        duration: duration,
      ),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final direction = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [
            for (var i = 0; i < widget.children.length; i++)
              if (_visited.contains(i))
                Offstage(
                  key: ValueKey('tab-$i'),
                  offstage: !_start.containsKey(i),
                  child: TabWorkMode(
                    active: widget.enabled && i == widget.index && !_moving,
                    child: TickerMode(
                      enabled: widget.enabled && i == widget.index,
                      child: ExcludeFocus(
                        excluding: i != widget.index || _moving,
                        child: ExcludeSemantics(
                          excluding: i != widget.index || _moving,
                          child: IgnorePointer(
                            ignoring: i != widget.index || _moving,
                            child: AnimatedBuilder(
                              animation: _moving && _start.containsKey(i)
                                  ? _controller
                                  : kAlwaysDismissedAnimation,
                              builder: (context, child) =>
                                  FractionalTranslation(
                                    translation: Offset(
                                      ((_start[i] ?? 0) - _shift) * direction,
                                      0,
                                    ),
                                    child: child,
                                  ),
                              child: RepaintBoundary(child: widget.children[i]),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
          ],
        ),
      ),
    );
  }
}

/// A full-screen spring has no free space outside the first/last page. Its
/// critically damped trajectory retains the incoming velocity on retarget,
/// with a tiny Hermite correction at the end so position AND velocity land
/// exactly on the frame deadline rather than a variable solver tolerance.
class _PageHandoff extends Simulation {
  _PageHandoff({
    required double start,
    required this.target,
    required double velocity,
    required Duration duration,
  }) : seconds = duration.inMicroseconds / Duration.microsecondsPerSecond,
       _spring = SpringSimulation(
         SpringDescription.withDampingRatio(
           mass: 1,
           stiffness: math
               .pow(
                 6.5 /
                     (duration.inMicroseconds / Duration.microsecondsPerSecond),
                 2,
               )
               .toDouble(),
           ratio: 1,
         ),
         start,
         target,
         velocity,
       );

  final double target, seconds;
  final SpringSimulation _spring;
  late final double _positionCorrection = target - _spring.x(seconds);
  late final double _velocityCorrection = -_spring.dx(seconds);

  @override
  double x(double time) {
    if (time >= seconds) return target;
    final t = time / seconds, t2 = t * t;
    return _spring.x(time) +
        _positionCorrection * (3 * t2 - 2 * t2 * t) +
        _velocityCorrection * seconds * (t2 * t - t2);
  }

  @override
  double dx(double time) {
    if (time >= seconds) return 0;
    final t = time / seconds;
    return _spring.dx(time) +
        _positionCorrection / seconds * (6 * t - 6 * t * t) +
        _velocityCorrection * (3 * t * t - 2 * t);
  }

  @override
  bool isDone(double time) => time >= seconds;
}
