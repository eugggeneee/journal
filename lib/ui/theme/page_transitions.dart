import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart' show JournalRouteTitleTravel;

/// Навигация использует жесты и механику переходов платформы. Настройка
/// движения подменяет значения анимаций, а не стек маршрутов и не их экраны.
class JournalPageTransitionsBuilder extends PageTransitionsBuilder {
  const JournalPageTransitionsBuilder(this.platformMotion);

  final PageTransitionsBuilder platformMotion;

  // Snapping just the paint still leaves a timed route barrier on screen.
  // With assistive navigation the route itself must also finish immediately.
  Duration _duration(Duration native, {double scale = 1}) =>
      WidgetsBinding
          .instance
          .platformDispatcher
          .accessibilityFeatures
          .accessibleNavigation
      ? Duration.zero
      : Motion.ms((native.inMilliseconds * scale).round());

  @override
  Duration get transitionDuration =>
      _duration(platformMotion.transitionDuration);

  @override
  Duration get reverseTransitionDuration =>
      _duration(platformMotion.reverseTransitionDuration, scale: .78);

  // Keep the delegate identity stable for route hosts that compare it.
  // A delegate from a different route follows the same reduction latch as
  // a local transition; restoring motion never replays half of the slide.
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      platformMotion.delegatedTransition == null ? null : _buildDelegated;

  Widget? _buildDelegated(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondary,
    bool allowSnapshotting,
    Widget? child,
  ) {
    if (child == null) return null;
    return _RouteMotionPreference(
      animation: animation,
      secondary: secondary,
      child: child,
      builder: (context, primary, next, original) =>
          platformMotion.delegatedTransition!(
            context,
            primary,
            next,
            allowSnapshotting,
            original,
          ) ??
          original,
    );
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
    titleTravel: true,
    child: child,
    builder: (context, primary, secondary, child) => platformMotion
        .buildTransitions(route, context, primary, secondary, child),
  );
}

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
    this.titleTravel = false,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondary;
  final _RouteBuilder builder;
  final bool titleTravel;
  final Widget child;

  @override
  State<_RouteMotionPreference> createState() => _RouteMotionPreferenceState();
}

class _RouteMotionPreferenceState extends State<_RouteMotionPreference> {
  bool _settledVisually = false;
  bool? _flightExpressive;

  bool get _moving =>
      widget.animation.isAnimating || widget.secondary.isAnimating;

  void _onStatus(AnimationStatus _) {
    if (!_moving && mounted) {
      _flightExpressive = null;
      if (_settledVisually) setState(() => _settledVisually = false);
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
      _flightExpressive = null;
    }
  }

  @override
  void dispose() {
    _unlisten(widget);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce =
        context.reduceMotion || MediaQuery.accessibleNavigationOf(context);
    if (reduce && _moving) _settledVisually = true;
    final still = reduce || _settledVisually;
    final expressive = MotionPolicy.levelOf(context) == 0;
    if (_moving) _flightExpressive ??= expressive;
    return widget.builder(
      context,
      still ? kAlwaysCompleteAnimation : widget.animation,
      still ? kAlwaysDismissedAnimation : widget.secondary,
      widget.titleTravel
          ? JournalRouteTitleTravel(
              animation: still || !(_flightExpressive ?? expressive)
                  ? kAlwaysCompleteAnimation
                  : widget.animation,
              child: widget.child,
            )
          : widget.child,
    );
  }
}
