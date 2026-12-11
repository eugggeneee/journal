import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Равные сегменты; текущий выделен формой, а не только цветом.
class StartProgress extends StatelessWidget {
  const StartProgress({super.key, required this.index, required this.count});
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final duration = context.motion(Motion.medium);
    Widget paintStep(int i, double wave) => CustomPaint(
      size: const Size(double.infinity, 16),
      painter: _StepRibbon(
        fill: i <= index ? cs.primary : cs.outlineVariant,
        accent: cs.primaryContainer,
        wave: wave,
      ),
    );
    return Semantics(
      key: const ValueKey('start-progress'),
      label: 'Шаг ${index + 1} из $count',
      excludeSemantics: true,
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child:
                  duration == Duration.zero ||
                      !TickerMode.valuesOf(context).enabled
                  ? paintStep(i, i == index ? 1 : 0)
                  : TweenAnimationBuilder<double>(
                      tween: Tween<double>(end: i == index ? 1 : 0),
                      duration: duration,
                      curve: Motion.effects,
                      builder: (_, wave, _) => paintStep(i, wave),
                    ),
            ),
          ],
        ],
      ),
    );
  }
}

class _StepRibbon extends CustomPainter {
  const _StepRibbon({
    required this.fill,
    required this.accent,
    required this.wave,
  });
  final Color fill;
  final Color accent;
  final double wave;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.height / 2;
    if (wave == 0 || size.width < 9) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(0, center - 2, size.width, 4),
          const Radius.circular(2),
        ),
        Paint()..color = fill,
      );
      return;
    }

    final stroke = uiLerp(4, 6, wave);
    final left = stroke / 2;
    final end = size.width - left;
    final usable = end - left;
    final cycles = (usable / 21).round().clamp(1, 7);
    final amplitude = math.min(3.6, usable / 10) * wave;
    final path = Path()..moveTo(left, center);
    for (var n = 1; n <= 12 * cycles; n++) {
      final u = n / (12 * cycles);
      path.lineTo(
        left + usable * u,
        center - amplitude * math.sin(u * math.pi * 2 * cycles),
      );
    }
    final tint = Paint()..color = accent.withValues(alpha: wave);
    if (usable >= 20) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(8)),
        tint,
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = fill,
    );
  }

  static double uiLerp(double from, double to, double t) =>
      from + (to - from) * t;

  @override
  bool shouldRepaint(_StepRibbon oldDelegate) =>
      oldDelegate.fill != fill ||
      oldDelegate.accent != accent ||
      oldDelegate.wave != wave;
}
