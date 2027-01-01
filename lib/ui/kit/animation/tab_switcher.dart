import 'package:flutter/physics.dart';

import 'package:flutter/rendering.dart' show RenderTransform;
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'tab_journey.dart';

/// Разрешает фоновую работу только текущей вкладке с момента выбора.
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
      _TitleTravel(clock: animation, route: true, child: child);
}

class _TitleTravel extends InheritedWidget {
  const _TitleTravel({
    required this.clock,
    this.offset,
    this.route = false,
    required super.child,
  });
  final Animation<double> clock;
  final double Function()? offset;
  final bool route;
  double distance() => route ? 1 - clock.value : (offset?.call() ?? 0) / 15;
  @override
  bool updateShouldNotify(_TitleTravel old) =>
      old.clock != clock || old.offset != offset || old.route != route;
}

/// Each page retains its own state, focus scope and scroll positions.
/// Only visible pages sample the shell's single navigation spring.
class TabSwitcher extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final pages = _Panes(index: index, enabled: enabled, children: children);
    return TabJourney.maybeOf(context) != null
        ? pages
        : TabJourney(index: index, enabled: enabled, child: pages);
  }
}

class _Panes extends StatefulWidget {
  const _Panes({
    required this.index,
    required this.enabled,
    required this.children,
  });
  final int index;
  final bool enabled;
  final List<Widget> children;
  @override
  State<_Panes> createState() => _PanesState();
}

class _Pane {
  _Pane(this.travel, this.alpha, this.entering, this.cut);
  final SpringSimulation travel;
  final double alpha;
  final bool entering;
  final double cut;

  double opacity(double phase) {
    // The two text layers never share a painted frame. On interruption
    // the remaining exit distance scales with the ink still on screen.
    if (!entering && phase >= cut) return 0;
    final p = entering
        ? ((phase - cut) / (.92 - cut)).clamp(0.0, 1.0)
        : phase / cut;
    final eased = entering ? 1 - (1 - p) * (1 - p) : p * p;
    return alpha + ((entering ? 1 : 0) - alpha) * eased;
  }
}

class _PanesState extends State<_Panes> {
  late final _visited = <int>{widget.index};
  late final TabDrive _drive;
  Map<int, _Pane> _panes = {};

  @override
  void initState() {
    super.initState();
    _drive = TabJourney.maybeOf(context)!..addListener(_finish);
  }

  void _finish() {
    if (_drive.phase == 1 && _panes.isNotEmpty) {
      setState(() => _panes = {});
    }
  }

  @override
  void dispose() {
    _drive.removeListener(_finish);
    super.dispose();
  }

  @override
  void didUpdateWidget(_Panes oldWidget) {
    super.didUpdateWidget(oldWidget);
    _visited.removeWhere((i) => i >= widget.children.length);
    _visited.add(widget.index);
    if (!_drive.isAnimating ||
        widget.children.length != oldWidget.children.length) {
      _panes = {};
      return;
    }
    if (widget.index == oldWidget.index) return;
    final direction = (widget.index - oldWidget.index).sign;
    final next = <int, _Pane>{};
    double ink(int index) =>
        _panes[index]?.opacity(_drive.previousPhase) ??
        (index == oldWidget.index ? 1.0 : 0.0);
    final indices = {..._panes.keys, oldWidget.index, widget.index};
    // Let the outgoing page carry the first third of the displacement.
    // Its ink should still dominate at the first 12% of the travel.
    final cut =
        .32 *
        indices
            .where((i) => i != widget.index)
            .fold<double>(0, (amount, i) => amount + ink(i));
    for (final i in indices) {
      final old = _panes[i];
      final entering = i == widget.index;
      final alpha = ink(i);
      if (!entering && alpha == 0) continue;
      final start =
          old?.travel.x(_drive.previousSeconds) ??
          (entering ? 15.0 * direction : 0.0);
      final speed = old?.travel.dx(_drive.previousSeconds) ?? 0;
      next[i] = _Pane(
        SpringSimulation(
          _drive.spring,
          start,
          entering ? 0 : -10.0 * direction,
          speed,
        ),
        alpha,
        entering,
        cut,
      );
    }
    _panes = next;
  }

  @override
  Widget build(BuildContext context) {
    final sign = Directionality.of(context) == TextDirection.ltr ? 1 : -1;
    return ColoredBox(
      color: Theme.of(context).scaffoldBackgroundColor,
      child: ClipRect(
        child: Stack(
          fit: StackFit.expand,
          children: [for (final i in _visited) _page(i, sign)],
        ),
      ),
    );
  }

  Widget _page(int i, int sign) {
    final selected = i == widget.index;
    final pane = _panes[i];
    double dx() => pane?.travel.x(_drive.seconds) ?? 0;
    final clock = pane == null ? kAlwaysCompleteAnimation : _drive;
    return Offstage(
      key: ValueKey('tab-$i'),
      offstage: !selected && pane == null,
      child: TabWorkMode(
        active: widget.enabled && selected,
        child: TickerMode(
          enabled: widget.enabled && selected,
          child: ExcludeFocus(
            excluding: !selected,
            child: ExcludeSemantics(
              excluding: !selected,
              child: IgnorePointer(
                ignoring: !selected,
                child: AnimatedBuilder(
                  animation: clock,
                  builder: (context, child) => Transform.translate(
                    offset: Offset(dx() * sign, 0),
                    transformHitTests: false,
                    child: Opacity(
                      alwaysIncludeSemantics: selected,
                      opacity: pane?.opacity(_drive.phase) ?? 1,
                      child: child,
                    ),
                  ),
                  child: _TitleTravel(
                    clock: clock,
                    offset:
                        pane == null || _drive.spring == Motion.navigationCalm
                        ? null
                        : dx,
                    child: RepaintBoundary(child: widget.children[i]),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
