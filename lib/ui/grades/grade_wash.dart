import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Данные и подписи меняются сразу; только заливка догоняет новое значение.
/// Чернила подбираются к видимой заливке, а не к будущему цвету карточки.
class GradeWash extends StatelessWidget {
  const GradeWash({
    super.key,
    required this.background,
    required this.foreground,
    required this.builder,
  });

  final Color background, foreground;
  final Widget Function(BuildContext, Color background, Color ink) builder;

  @override
  Widget build(BuildContext context) {
    Widget paint(Color fill) {
      final a = foreground.computeLuminance() + .05;
      final b = fill.computeLuminance() + .05;
      final ink = (a > b ? a / b : b / a) >= 4.5
          ? foreground
          : onColorFor(fill);
      return builder(context, fill, ink);
    }

    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      return paint(background);
    }
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: background),
      duration: context.paletteMotion(Motion.short),
      curve: Motion.effects,
      builder: (_, color, _) => paint(color ?? background),
    );
  }
}
