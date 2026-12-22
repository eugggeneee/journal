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
  late final _controller = AnimationController(
    vsync: this,
    value: widget.expanded ? 1 : 0,
  )..addStatusListener(_settled);
  late final _size = _controller.drive(CurveTween(curve: Motion.standard));
  late final _opacity = _controller.drive(
    CurveTween(curve: const Interval(.03, .86, curve: Motion.effects)),
  );
  bool _updating = false;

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
      if (!animate) {
        _controller.value = widget.expanded ? 1 : 0;
      } else {
        _controller
          ..duration = Motion.ms(248)
          ..reverseDuration = Motion.ms(192);
        // Retarget from this exact frame: no jump and no duplicate outgoing tree.
        if (widget.expanded) {
          _controller.forward();
        } else {
          _controller.reverse();
        }
      }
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
    if (!widget.expanded && _controller.isDismissed) {
      return const SizedBox.shrink();
    }
    final accessible = widget.expanded && _controller.isCompleted;
    return SizeTransition(
      sizeFactor: _size,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _opacity,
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
      ),
    );
  }
}
