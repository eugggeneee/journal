import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';

/// Reveals one day's lessons without replaying on refresh or a minute tick.
/// A fully collapsed section owns no mounted lesson, focus node or semantics.
class WeekAgendaReveal extends StatefulWidget {
  const WeekAgendaReveal({
    super.key,
    required this.expanded,
    required this.child,
  });

  final bool expanded;
  final Widget child;

  @override
  State<WeekAgendaReveal> createState() => _WeekAgendaRevealState();
}

class _WeekAgendaRevealState extends State<WeekAgendaReveal>
    with SingleTickerProviderStateMixin {
  late final _controller =
      AnimationController.unbounded(vsync: this, value: widget.expanded ? 1 : 0)
        ..addListener(_atEdge)
        ..addStatusListener(_settled);
  bool _updating = false;

  double get _progress => _controller.value.clamp(0.0, 1.0).toDouble();
  double get _destination => widget.expanded ? 1 : 0;

  void _atEdge() {
    // At a full reveal or collapse the remaining, invisible overshoot must
    // not delay focus, input or removal of the hidden subtree.
    if (_updating ||
        !_controller.isAnimating ||
        (_progress - _destination).abs() >= .0003) {
      return;
    }
    _updating = true;
    try {
      _controller.value = _destination;
    } finally {
      _updating = false;
    }
    if (mounted) setState(() {});
  }

  void _settled(AnimationStatus status) {
    if (!_updating &&
        mounted &&
        (status == AnimationStatus.dismissed ||
            status == AnimationStatus.completed)) {
      // Remove the closed subtree or restore input just once at the endpoint.
      setState(() {});
    }
  }

  void _target({required bool animate}) {
    _updating = true;
    try {
      // Retarget from the same physical position and current velocity.
      // Layout is bounded to the real child size; no invisible overshoot
      // produces negative heights or empty space between schedule rows.
      Motion.springTo(
        _controller,
        _destination,
        speed: MotionSpeed.normal,
        enabled: animate,
      );
    } finally {
      _updating = false;
    }
  }

  bool get _canAnimate =>
      !context.reduceMotion &&
      TickerMode.valuesOf(context).enabled &&
      TabWorkMode.activeOf(context) &&
      (ModalRoute.isCurrentOf(context) ?? true);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_canAnimate) _target(animate: false);
  }

  @override
  void didUpdateWidget(WeekAgendaReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    final animate = _canAnimate;
    if (widget.expanded != oldWidget.expanded ||
        (!animate && _controller.isAnimating)) {
      _target(animate: animate);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.expanded && !_controller.isAnimating && _progress == 0) {
      return const SizedBox.shrink();
    }
    final accessible =
        widget.expanded && !_controller.isAnimating && _progress == 1;
    return AnimatedBuilder(
      animation: _controller,
      child: ExcludeSemantics(
        excluding: !accessible,
        child: ExcludeFocus(
          excluding: !accessible,
          child: IgnorePointer(
            ignoring: !accessible,
            child: TickerMode(enabled: accessible, child: widget.child),
          ),
        ),
      ),
      builder: (context, child) {
        final size = _progress;
        final alpha = const Interval(
          .03,
          .86,
          curve: Motion.effects,
        ).transform(size).clamp(0.0, 1.0).toDouble();
        return ClipRect(
          child: Align(
            heightFactor: size,
            alignment: Alignment.topCenter,
            child: Opacity(opacity: alpha, child: child),
          ),
        );
      },
    );
  }
}
