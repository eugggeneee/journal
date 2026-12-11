import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';

/// Короткое проявление экрана поверх неподвижной предыдущей страницы.
/// Один сдвиг без масштабирования: текст, клавиатура и фон не «прыгают»
/// при быстрых открытиях и возврате во время входа.
class SlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const SlidePageTransitionsBuilder();

  @override
  Duration get transitionDuration => Motion.page;

  @override
  Duration get reverseTransitionDuration => Motion.medium;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => _RouteReveal(animation: animation, child: child);
}

class _RouteReveal extends StatefulWidget {
  const _RouteReveal({required this.animation, required this.child});
  final Animation<double> animation;
  final Widget child;

  @override
  State<_RouteReveal> createState() => _RouteRevealState();
}

class _RouteRevealState extends State<_RouteReveal> {
  AnimationStatus? _suppressed;

  @override
  Widget build(BuildContext context) {
    final animate = !context.reduceMotion;
    final expressive = animate && Motion.level == 0;
    final direction = Directionality.of(context) == TextDirection.rtl ? -1 : 1;
    final animation = widget.animation;
    return AnimatedBuilder(
      animation: animation,
      child: widget.child,
      builder: (context, child) {
        final status = animation.status;
        final moving =
            status == AnimationStatus.forward ||
            status == AnimationStatus.reverse;
        if (!animate && moving) {
          _suppressed = status;
        } else if (_suppressed != status || !moving) {
          _suppressed = null;
        }
        // Не возвращаем видимый переход после мгновенного окончания,
        // даже если системный режим успели снова поменять в том же кадре.
        final value = _suppressed == null
            ? animation.value
            : (status == AnimationStatus.reverse ? 0.0 : 1.0);
        final fade = Motion.effects.transform(value);
        final spatial = Motion.decelerate.transform(value);
        // Прежняя страница не меняет геометрию при появлении следующей.
        return Transform.translate(
          offset: Offset(expressive ? direction * (1 - spatial) * 24 : 0, 0),
          child: Opacity(opacity: fade, child: child),
        );
      },
    );
  }
}
