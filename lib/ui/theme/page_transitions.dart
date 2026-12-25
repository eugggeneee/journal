import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';

/// Навигация использует жесты и механику переходов платформы. Настройка
/// движения подменяет значения анимаций, а не стек маршрутов и не их экраны.
class JournalPageTransitionsBuilder extends PageTransitionsBuilder {
  const JournalPageTransitionsBuilder(this.platformMotion);

  final PageTransitionsBuilder platformMotion;

  @override
  Duration get transitionDuration =>
      Motion.ms(platformMotion.transitionDuration.inMilliseconds);

  @override
  Duration get reverseTransitionDuration =>
      Motion.ms(platformMotion.reverseTransitionDuration.inMilliseconds);

  @override
  DelegatedTransitionBuilder? get delegatedTransition {
    final transition = platformMotion.delegatedTransition;
    if (transition == null) return null;
    return (context, animation, secondaryAnimation, allowSnapshotting, child) {
      final reduce = context.reduceMotion;
      return transition(
        context,
        reduce ? _restingPrimary(animation) : animation,
        reduce ? _restingSecondary(secondaryAnimation) : secondaryAnimation,
        allowSnapshotting,
        child,
      );
    };
  }

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _RouteMotionPreference(
    animation: animation,
    secondary: secondaryAnimation,
    child: child,
    builder: (context, primary, secondary, child) => platformMotion
        .buildTransitions(route, context, primary, secondary, child),
  );
}

// A route already closing must not reappear when Reduce Motion is enabled
// halfway through its reverse animation. A new route still opens instantly.
Animation<double> _restingPrimary(Animation<double> animation) =>
    animation.status == AnimationStatus.reverse
    ? kAlwaysDismissedAnimation
    : kAlwaysCompleteAnimation;
Animation<double> _restingSecondary(Animation<double> animation) =>
    animation.status == AnimationStatus.forward ||
        animation.status == AnimationStatus.completed
    ? kAlwaysCompleteAnimation
    : kAlwaysDismissedAnimation;

typedef _RouteBuilder = Widget Function(
  BuildContext context,
  Animation<double> animation,
  Animation<double> secondary,
  Widget child,
);

class _RouteMotionPreference extends StatefulWidget {
  const _RouteMotionPreference({
    required this.animation,
    required this.secondary,
    required this.builder,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondary;
  final _RouteBuilder builder;
  final Widget child;

  @override
  State<_RouteMotionPreference> createState() => _RouteMotionPreferenceState();
}

class _RouteMotionPreferenceState extends State<_RouteMotionPreference> {
  bool _settledVisually = false;

  bool get _moving =>
      widget.animation.isAnimating || widget.secondary.isAnimating;

  void _onStatus(AnimationStatus _) {
    if (_settledVisually && mounted) {
      setState(() {
        if (!_moving) _settledVisually = false;
      });
    }
  }

  void _listen() {
    widget.animation.addStatusListener(_onStatus);
    widget.secondary.addStatusListener(_onStatus);
  }

  void _unlisten(_RouteMotionPreference old) {
    old.animation.removeStatusListener(_onStatus);
    old.secondary.removeStatusListener(_onStatus);
  }

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_RouteMotionPreference old) {
    super.didUpdateWidget(old);
    if (old.animation != widget.animation ||
        old.secondary != widget.secondary) {
      _unlisten(old);
      _listen();
      _settledVisually = false;
    }
  }

  @override
  void dispose() {
    _unlisten(widget);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = context.reduceMotion;
    if (reduce && _moving) _settledVisually = true;
    final still = reduce || _settledVisually;
    return widget.builder(
      context,
      still ? _restingPrimary(widget.animation) : widget.animation,
      still ? _restingSecondary(widget.secondary) : widget.secondary,
      widget.child,
    );
  }
}
