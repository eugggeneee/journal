import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';

/// One continuous, interruptible spatial value for the whole hero. Layout
/// has physical limits, so the spring is critically damped rather than
/// ringing outside its range; the velocity survives an immediate reversal.
class HomeFoldMotion extends StatefulWidget {
  const HomeFoldMotion({
    super.key,
    required this.folded,
    required this.builder,
  });
  final bool folded;
  final Widget Function(double open) builder;
  @override
  State<HomeFoldMotion> createState() => _HomeFoldMotionState();
}

class _HomeFoldMotionState extends State<HomeFoldMotion>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final Ticker _ticker = createTicker(_tick);
  late double _open = _target;
  SpringSimulation? _spring;
  double _elapsed = 0;
  bool _enabled = false;
  int _level = Motion.level;
  double get _target => widget.folded ? 0 : 1;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  bool get _inView {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed)
      return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final view = RenderAbstractViewport.maybeOf(box);
    return view == null ||
        MatrixUtils.transformRect(
          box.getTransformTo(view),
          box.paintBounds,
        ).overlaps(view.paintBounds);
  }

  void _snap() {
    if (_ticker.isActive) _ticker.stop();
    _spring = null;
    _elapsed = 0;
    _open = _target;
  }

  void _syncEnabled() {
    _enabled =
        !context.reduceMotion &&
        TabWorkMode.activeOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_enabled) _snap();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncEnabled();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed && _spring != null) setState(_snap);
  }

  void _retarget() {
    if (!_enabled || context.reduceMotion || !_inView) {
      _snap();
      return;
    }
    final velocity = _spring?.dx(_elapsed) ?? 0;
    if (_ticker.isActive) _ticker.stop();
    _elapsed = 0;
    _spring = SpringSimulation(
      SpringDescription.withDampingRatio(
        mass: 1,
        stiffness: Motion.level == 1 ? 2000 : 700,
        ratio: 1,
      ),
      _open,
      _target,
      velocity,
      tolerance: const Tolerance(distance: .002, velocity: .04),
    );
    _ticker.start();
  }

  @override
  void didUpdateWidget(HomeFoldMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncEnabled();
    final changedLevel = _level != Motion.level;
    _level = Motion.level;
    if (context.reduceMotion) {
      _snap();
    } else if (oldWidget.folded != widget.folded ||
        (changedLevel && _spring != null)) {
      _retarget();
    }
  }

  void _tick(Duration elapsed) {
    final spring = _spring!;
    _elapsed = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    setState(() {
      if (!_inView || spring.isDone(_elapsed)) {
        _snap();
      } else {
        _open = spring.x(_elapsed);
      }
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(_open.clamp(0.0, 1.0));
}

/// The two metric rows and timer treatments share one accessible value. A
/// partially revealed copy never receives focus, taps or screen-reader input.
class HomeReveal extends StatelessWidget {
  const HomeReveal({
    super.key,
    required this.amount,
    required this.child,
    this.opacity,
  });
  final double amount;
  final double? opacity;
  final Widget child;
  @override
  Widget build(BuildContext context) => amount == 0
      ? const SizedBox.shrink()
      : ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: amount,
            child: IgnorePointer(
              ignoring: amount < 1,
              child: ExcludeFocus(
                excluding: amount < 1,
                child: ExcludeSemantics(
                  excluding: amount < 1,
                  child: Opacity(opacity: opacity ?? amount, child: child),
                ),
              ),
            ),
          ),
        );
}

double homeCompactOpacity(double open) =>
    1 - const Interval(0, .56).transform(open);
double homeExpandedOpacity(double open) =>
    const Interval(.42, 1).transform(open);
