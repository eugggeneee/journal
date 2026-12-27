import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';

/// The agenda is not a carousel: adjacent weeks must never render stale
/// lessons or prefetch in response to a half gesture. A short physical tug
/// confirms the horizontal axis; the toolbar and vertical scroll stay put.
class WeekSwipe extends StatefulWidget {
  const WeekSwipe({
    super.key,
    required this.onShift,
    required this.header,
    required this.agenda,
  });

  final ValueChanged<int> onShift;
  final Widget header, agenda;

  @override
  State<WeekSwipe> createState() => _WeekSwipeState();
}

class _WeekSwipeState extends State<WeekSwipe> {
  final _follow = ValueNotifier<(bool, double)>((false, 0));
  double _distance = 0, _origin = 0, _drawn = 0, _liftVelocity = 0;

  bool _cancelled = false;
  int _gesture = 0;

  bool get _enabled =>
      !context.reduceMotion &&
      !MediaQuery.accessibleNavigationOf(context) &&
      MotionPolicy.levelOf(context) == 0 &&
      TickerMode.valuesOf(context).enabled;

  bool? _wasEnabled;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = _enabled;
    if (_wasEnabled != null && _wasEnabled != enabled) {
      // A held pointer has an old visual pose even when MotionValue snaps.
      // Rebase in finger space so restoring motion cannot replay that bend.
      // Keep total gesture distance for the eventual navigation decision.
      _origin = -_distance;
      _drawn = _liftVelocity = 0;
      _follow.value = (_follow.value.$1, 0);
    }
    _wasEnabled = enabled;
  }

  @override
  void dispose() {
    _follow.dispose();
    super.dispose();
  }

  // At the touch origin the derivative is 1. The lifted 22dp edge follows
  // the finger continuously; no second fake page or catch-up animation.
  static const _elasticExtent = 22.0;
  double _tether(double dx) =>
      dx.sign * _elasticExtent * (1 - math.exp(-dx.abs() / _elasticExtent));

  void _down(DragStartDetails _) {
    _cancelled = false;
    _gesture++;
    _distance = 0;
    final previous = _drawn.clamp(
      -_elasticExtent + .00001,
      _elasticExtent - .00001,
    );
    _origin =
        -previous.sign *
        _elasticExtent *
        math.log(1 - previous.abs() / _elasticExtent);
    _liftVelocity = 0;
    _follow.value = (true, _drawn);
  }

  void _move(DragUpdateDetails event) {
    _distance += event.primaryDelta ?? 0;
    // Convert back out of the rubber band's coordinate system so a re-grab
    // starts from exactly the rendered position, not a newly rounded origin.
    _follow.value = (true, _enabled ? _tether(_origin + _distance) : 0);
  }

  void _release() => _follow.value = (false, 0);

  void _cancel() {
    _cancelled = true;
    _liftVelocity = 0;
    _release();
  }

  void _up(DragEndDetails event) {
    if (_cancelled) return;
    final velocity = event.primaryVelocity ?? 0;
    // The fingerprint's dp/s must be projected into the much smaller
    // rubber-band displacement. Limit only the release, never direct input.
    _liftVelocity =
        (velocity * math.exp(-(_origin + _distance).abs() / _elasticExtent))
            .clamp(-155.0, 155.0);
    _release();
    if (_distance.abs() < 54 && velocity.abs() < 420) return;
    final forward = (_distance.abs() >= 54 ? _distance : velocity) < 0;
    final direction =
        forward == (Directionality.of(context) == TextDirection.ltr) ? 1 : -1;
    final gesture = _gesture;
    // Allow every listener on this same pointer event to observe cancellation
    // before committing; this does not wait a frame or defer the visual lift.
    scheduleMicrotask(() {
      if (mounted && !_cancelled && gesture == _gesture)
        widget.onShift(direction);
    });
  }

  @override
  Widget build(BuildContext context) => Listener(
    // An accepted Flutter DragGestureRecognizer may report onEnd for a
    // raw PointerCancelEvent. A lost pointer is never consent to change week.
    behavior: HitTestBehavior.translucent,
    onPointerCancel: (_) => _cancel(),
    child: GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: _down,
      onHorizontalDragUpdate: _move,
      onHorizontalDragEnd: _up,
      onHorizontalDragCancel: _cancel,
      child: Column(
        children: [
          widget.header,
          Expanded(
            child: ClipRect(
              child: ValueListenableBuilder<(bool, double)>(
                valueListenable: _follow,
                child: widget.agenda,
                builder: (context, pose, agenda) => MotionValue(
                  target: _enabled ? pose.$2 : 0,
                  enabled: _enabled && !pose.$1,
                  speed: MotionSpeed.standard,
                  initialVelocity: _liftVelocity,
                  child: agenda,
                  builder: (context, offset, child) {
                    _drawn = offset;
                    // Only the lifted edge rounds. Direct drag, elastic
                    // release and an interrupted re-grab share one sample.
                    // Typography and the fixed toolbar never stretch.
                    return Transform.translate(
                      offset: Offset(offset, 0),
                      child: SchedulePageEdge(
                        key: const ValueKey('week-page-lift'),
                        radius:
                            offset.clamp(-_elasticExtent, _elasticExtent) *
                            1.25,
                        child: child!,
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// A single curved free edge, not a scale effect on all of the page's text.
/// Positive radius lifts the physical left edge; negative lifts the right.
class SchedulePageEdge extends StatelessWidget {
  const SchedulePageEdge({
    super.key,
    required this.radius,
    required this.child,
  });
  final double radius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final lift = radius.abs();
    final edge = Radius.elliptical(lift, lift * (1 + lift / 20));
    return ClipRRect(
      borderRadius: BorderRadius.horizontal(
        left: radius > 0 ? edge : Radius.zero,
        right: radius < 0 ? edge : Radius.zero,
      ),
      clipBehavior: radius == 0 ? Clip.none : Clip.antiAlias,
      child: child,
    );
  }
}

/// The date strip follows the finger using native page scrolling, with a
/// slightly underdamped spring on release. The native ballistic page target,
/// accessibility and overscroll conventions are retained.
class WeekStripPhysics extends PageScrollPhysics {
  const WeekStripPhysics({super.parent});

  @override
  WeekStripPhysics applyTo(ScrollPhysics? ancestor) =>
      WeekStripPhysics(parent: buildParent(ancestor));

  @override
  SpringDescription get spring =>
      SpringDescription.withDampingRatio(mass: 1, stiffness: 205, ratio: .66);

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    // At very high fling velocity a loose spring could cross another week's
    // midpoint. Cap release momentum, not the user's direct finger motion.
    final limit = position.viewportDimension * 5.5;
    return super.createBallisticSimulation(
      position,
      velocity.clamp(-limit, limit),
    );
  }
}

/// A short wave of displacement through the seven date cells follows the
/// actual PageView sample. Text and touch targets move together and retain
/// their original dimensions. At either endpoint the offset is exactly zero.
class WeekStripCells extends StatelessWidget {
  const WeekStripCells({
    super.key,
    required this.controller,
    required this.week,
    required this.compact,
    required this.cells,
  });

  final PageController controller;
  final int week;
  final bool compact;
  final List<Widget> cells;

  @override
  Widget build(BuildContext context) {
    final expressive =
        MotionPolicy.levelOf(context) == 0 &&
        !context.reduceMotion &&
        TickerMode.valuesOf(context).enabled;
    final sign = Directionality.of(context) == TextDirection.ltr ? 1.0 : -1.0;
    Widget layout(double distance) {
      final progress = distance.abs().clamp(0.0, 1.0);
      final wave = 4 * progress * (1 - progress);
      final direction = distance.sign * sign;
      return Row(
        children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              child: Transform.translate(
                offset: Offset(
                  direction * wave * ((i - 3) / 3) * 5.5,
                  compact ? 0 : -wave * wave * (1 - ((i - 3) / 3).abs()) * 1.8,
                ),
                child: cells[i],
              ),
            ),
        ],
      );
    }

    if (!expressive) return layout(0);
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final page =
            controller.positions.length == 1 &&
                controller.position.hasContentDimensions
            ? controller.page
            : null;
        return layout(page == null ? 0 : (week - page).clamp(-1.0, 1.0));
      },
    );
  }
}
