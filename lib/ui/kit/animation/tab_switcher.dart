import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderTransform;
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

/// A title follows the *painted page*, not the last tab the user tapped.
/// Only this small subtree samples the navigator's existing clock. There is
/// no second spring to chase the page or replay when accessibility changes.
class NavigationTitleHandoff extends StatelessWidget {
  const NavigationTitleHandoff({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final source = context.dependOnInheritedWidgetOfExactType<_TitleTravel>();
    final direction = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return AnimatedBuilder(
      animation: source?.clock ?? kAlwaysCompleteAnimation,
      child: child,
      builder: (context, title) {
        final x = source?.distance() ?? 0;
        // A small outward lag in the ink, not in the page bounds or toolbar
        // controls. The quartic lens has zero slope at both ends and hands
        // its exact painted derivative through any interrupted tab flight.
        final r = x.abs().clamp(0.0, 1.0);
        final bend = r * (1 - r);
        return _TitleOffset(
          dx: direction * x.sign * 128 * bend * bend,
          child: title,
        );
      },
    );
  }
}

// A fitted title can already use the entire toolbar at large text sizes.
// Clamp to its measured spare width; don't shift text behind the back button
// or actions, and don't introduce a layout pass on every animation sample.
class _TitleOffset extends SingleChildRenderObjectWidget {
  const _TitleOffset({required this.dx, super.child});
  final double dx;

  @override
  RenderTransform createRenderObject(BuildContext context) =>
      _RenderTitleOffset(dx);

  @override
  void updateRenderObject(
    BuildContext context,
    covariant _RenderTitleOffset renderObject,
  ) {
    renderObject.dx = dx;
  }
}

class _RenderTitleOffset extends RenderTransform {
  _RenderTitleOffset(this._dx)
    : super(transform: Matrix4.identity(), transformHitTests: false);
  double _dx;
  double _room = 0;
  double _painted = 0;

  set dx(double value) {
    _dx = value;
    _sync();
  }

  @override
  void performLayout() {
    super.performLayout();
    _room = (constraints.maxWidth - size.width).clamp(0.0, 8.0);
    _sync();
  }

  void _sync() {
    final x = _dx.clamp(-_room, _room);
    if (x != _painted) {
      _painted = x;
      transform = Matrix4.translationValues(x, 0, 0);
    }
  }
}

/// Provides only the native route's primary progress. Back gestures still
/// own every pixel of the route itself and drive the title directly.
class JournalRouteTitleTravel extends StatelessWidget {
  const JournalRouteTitleTravel({
    super.key,
    required this.animation,
    required this.child,
  });
  final Animation<double> animation;
  final Widget child;

  static Animation<double> routeOf(BuildContext context) {
    final travel = context.dependOnInheritedWidgetOfExactType<_TitleTravel>();
    return travel?.route == true ? travel!.clock : kAlwaysCompleteAnimation;
  }

  @override
  Widget build(BuildContext context) =>
      _TitleTravel(clock: animation, start: 1, route: true, child: child);
}

class _TitleTravel extends InheritedWidget {
  const _TitleTravel({
    required this.clock,
    required this.start,
    this.flight,
    this.route = false,
    required super.child,
  });
  final Animation<double> clock;
  final double start;
  final _TabFlight? flight;
  final bool route;

  double distance() =>
      route ? 1 - clock.value : start - (flight?.position(clock.value) ?? 0);

  @override
  bool updateShouldNotify(_TitleTravel old) =>
      old.clock != clock ||
      old.start != start ||
      old.flight != flight ||
      old.route != route;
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
  late final AnimationController _controller = AnimationController(vsync: this)
    ..addStatusListener(_onStatus);
  late final _visited = <int>{widget.index};
  late Map<int, double> _start = {widget.index: 0};
  _TabFlight? _flight;
  bool _moving = false;

  bool get _canAnimate =>
      widget.enabled &&
      TickerMode.valuesOf(context).enabled &&
      !context.reduceMotion &&
      !MediaQuery.accessibleNavigationOf(context);

  double get _shift => _flight?.position(_controller.value) ?? 0;

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed && _moving) {
      setState(_settle);
    }
  }

  void _settle() {
    _controller.stop();
    _moving = false;
    _flight = null;
    _start = {widget.index: 0};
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

    // На новом тапе сохранить геометрию уже видимых страниц. Если цель ещё
    // не видна, поместить её сразу рядом с видимым краем без показа других
    // разделов. При возврате к уже видимой вкладке она разворачивается
    // со своей текущей позиции.
    final previousShift = _shift;
    final velocity = _flight?.velocity(_controller.value) ?? 0.0;
    final offsets = {
      for (final entry in _start.entries)
        if ((entry.value - previousShift).abs() < 1)
          entry.key: entry.value - previousShift,
    };
    if (offsets.isEmpty) offsets[oldWidget.index] = 0;
    if (!offsets.containsKey(widget.index)) {
      final forward = widget.index > oldWidget.index;
      final edge = offsets.values.reduce(
        (a, b) => forward ? (a > b ? a : b) : (a < b ? a : b),
      );
      offsets[widget.index] = edge + (forward ? 1 : -1);
    }
    final travel = offsets[widget.index]!;
    if (travel == 0) {
      _settle();
      return;
    }
    _start = offsets;
    _moving = true;
    // A reversal can cover just a few pixels. A third, new destination
    // can be almost two widths away. Keep either from crawling or jumping.
    final duration =
        Motion.dayPage * (0.50 + travel.abs() * 0.50).clamp(0.52, 1.50);
    _flight = _TabFlight(
      travel,
      velocity,
      duration,
      expressive: _flight?.expressive ?? (MotionPolicy.levelOf(context) == 0),
      min: offsets.values.reduce(math.min),
      max: offsets.values.reduce(math.max),
    );
    _controller.duration = duration;
    _controller.forward(from: 0);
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
                              child: _TitleTravel(
                                clock:
                                    _flight?.expressive == true &&
                                        _start.containsKey(i)
                                    ? _controller
                                    : kAlwaysCompleteAnimation,
                                start: _flight?.expressive == true
                                    ? _start[i] ?? 0
                                    : 0,
                                flight:
                                    _flight?.expressive == true &&
                                        _start.containsKey(i)
                                    ? _flight
                                    : null,
                                child: RepaintBoundary(
                                  child: widget.children[i],
                                ),
                              ),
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

/// Передача между смежными полотнами. Широкая поверхность оседает без
/// перелёта: только значок выбора отзывается упруго. При новом тапе путь
/// начинается с фактических положения и скорости предыдущего кадра.
class _TabFlight {
  _TabFlight(
    this.target,
    this.initialVelocity,
    Duration duration, {
    required this.expressive,
    required double min,
    required double max,
  }) : seconds = duration.inMicroseconds / Duration.microsecondsPerSecond,
       // Прошлому импульсу отводим не более 45 мс свободного хода. Предел
       // совпадает с краем реально смонтированных соседних полотен.
       coast = math
           .min(initialVelocity.abs() * .045, initialVelocity < 0 ? -min : max)
           .clamp(0.0, double.infinity)
           .toDouble();

  final bool expressive;
  final double target;
  final double initialVelocity;
  final double seconds;
  final double coast;

  double _decay(double t) =>
      math.exp(-initialVelocity.abs() * seconds * t / coast);

  // Остаток пути критически затухающей пружины (1 + x) exp(-x).
  // Замена времени доводит её до покоя за один переход без обрыва
  // остаточной скорости. Вместе с позицией считаем производную по t.
  (double, double) _response(double t) {
    final q = 1 - t;
    final x = 4.2 * t / q;
    final decay = math.exp(-x);
    return ((1 + x) * decay, 4.2 * x * decay / (q * q));
  }

  // Точка на свободном пути всегда внутри полосы. Её выпуклая комбинация
  // с целью не может оголить фон даже при трёх быстрых встречных выборах.
  double position(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return target;
    final remaining = _response(t).$1;
    final free = coast == 0
        ? 0.0
        : initialVelocity.sign * coast * (1 - _decay(t));
    return target * (1 - remaining) + free * remaining;
  }

  double velocity(double t) {
    if (t >= 1 || seconds == 0) return 0;
    if (t <= 0) return initialVelocity;
    final (remaining, speed) = _response(t);
    final decay = coast == 0 ? 0.0 : _decay(t);
    final free = initialVelocity.sign * coast * (1 - decay);
    return speed * (target - free) / seconds +
        remaining * initialVelocity * decay;
  }
}
