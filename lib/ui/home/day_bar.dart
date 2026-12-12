import 'dart:ui' show lerpDouble;
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../kit/animation/motion.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';

/// Шкала дня: усиленный узел текущей пары, волна пройденного времени и
/// прямой участок оставшегося времени. Все позиции вычисляются в минутах.
class DayBar extends StatelessWidget {
  const DayBar({
    super.key,
    required this.slots,
    required this.profile,
    required this.minute,
    required this.fg,
    required this.bg,
    required this.onOpen,
    double? expansion,
    bool compact = false,
  }) : expansion = expansion ?? (compact ? 0 : 1);
  final List<LessonSlot> slots;
  final BellProfile profile;
  final int minute;
  final Color fg;
  final Color bg;
  final double expansion;
  final ValueChanged<LessonSlot> onOpen;

  @override
  Widget build(BuildContext context) {
    final timed = [
      for (final slot in slots)
        if (profile[slot.number] case final bell?) (slot, bell),
    ]..sort((a, b) => a.$2.start.compareTo(b.$2.start));
    if (timed.isEmpty) return const SizedBox.shrink();
    final start = timed.first.$2.start;
    final end = timed.map((x) => x.$2.end).reduce(math.max);
    if (end <= start) return const SizedBox.shrink();
    final markerVisible = minute >= start && minute < end;
    final active = timed.indexWhere(
      (x) => minute >= x.$2.start && minute < x.$2.end,
    );
    final trackY = lerpDouble(24, markerVisible ? 48 : 28, expansion)!;
    final height = trackY + lerpDouble(24, 44, expansion)!;
    final cs = context.cs;
    final tt = context.tt;
    final duration = context.motion(Motion.medium);

    return Semantics(
      label:
          'Ход дня, с ${fmtMin(start)} до ${fmtMin(end)}${markerVisible && expansion > 0 ? ', сейчас ${fmtMin(minute)}' : ''}',
      container: true,
      child: LayoutBuilder(
        builder: (context, box) {
          final width = box.maxWidth;
          if (width <= 0) return const SizedBox.shrink();
          final target = math.min(48.0, width / timed.length);
          final pad = target / 2;
          // Первая и последняя пары занимают крайние позиции полосы,
          // даже если последняя пара длиннее остальных. Между ними сохраняем
          // реальную последовательность звонков и не пересекаем зоны нажатия.
          final lastStart = timed.last.$2.start;
          final startRange = math.max(1, lastStart - start);
          final nodes = <double>[];
          for (var i = 0; i < timed.length; i++) {
            final lower = i == 0 ? pad : nodes.last + target;
            final upper = width - pad - (timed.length - i - 1) * target;
            final natural = switch (i) {
              _ when timed.length == 1 => width / 2,
              0 => pad,
              _ when i == timed.length - 1 => width - pad,
              _ =>
                pad +
                    (timed[i].$2.start - start) / startRange * (width - target),
            };
            nodes.add(natural.clamp(math.min(lower, upper), upper).toDouble());
          }

          // Интерполируем по фактическим центрам: метка не уходит вперёд,
          // когда плотные соседние пары пришлось раздвинуть.
          double currentPosition() {
            if (minute < start) return 0;
            if (minute >= end) return width;
            for (var i = 1; i < timed.length; i++) {
              final next = timed[i].$2.start;
              if (minute < next) {
                final prev = timed[i - 1].$2.start;
                return nodes[i - 1] +
                    (nodes[i] - nodes[i - 1]) * (minute - prev) / (next - prev);
              }
            }
            return nodes.last +
                (width - nodes.last) *
                    (minute - lastStart) /
                    math.max(1, end - lastStart);
          }

          final progress = currentPosition();
          final labelWidth = math.min(50.0, width / timed.length);
          Widget animateProgress(
            double end,
            Widget Function(double value, Widget? child) paint, {
            Widget? child,
          }) => duration == Duration.zero
              ? paint(end, child)
              : TweenAnimationBuilder<double>(
                  tween: Tween(end: end),
                  duration: duration,
                  curve: Motion.standard,
                  builder: (_, value, stableChild) => paint(value, stableChild),
                  child: child,
                );

          return SizedBox(
            height: height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: animateProgress(
                        progress,
                        (done, _) => CustomPaint(
                          key: const ValueKey('home-timeline-track'),
                          painter: _TimelineWave(
                            from: 1.5,
                            to: width - 1.5,
                            done: done,
                            y: trackY,
                            line: fg,
                            showProgress: minute > start,
                            amplitude: lerpDouble(2, 3.2, expansion)!,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                if (markerVisible && expansion > 0)
                  Positioned(
                    key: const ValueKey('home-current-time'),
                    left: 0,
                    top: 0,
                    height: 24,
                    width: math.min(width, 50.0),
                    child: animateProgress(
                      ((active < 0 ? progress : nodes[active]) - 25)
                          .clamp(0, math.max(0, width - 50))
                          .toDouble(),
                      (x, child) => Transform.translate(
                        offset: Offset(x, 0),
                        child: child,
                      ),
                      child: Opacity(
                        opacity: const Interval(.4, 1).transform(expansion),
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: cs.inverseSurface,
                            borderRadius: BorderRadius.circular(100),
                          ),
                          child: Padding(
                            padding: const JournalInsets.symmetric(
                              horizontal: 4,
                            ),
                            child: Center(
                              child: FittedBox(
                                child: Text(
                                  fmtMin(minute),
                                  style: tt.labelMedium?.copyWith(
                                    color: cs.onInverseSurface,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                for (var i = 0; i < timed.length; i++) ...[
                  Positioned(
                    key: ValueKey('home-day-node-${timed[i].$1.number}'),
                    left: nodes[i] - pad,
                    top: trackY - 24,
                    width: target,
                    height: 48,
                    child: _DayNode(
                      slot: timed[i].$1,
                      bell: timed[i].$2,
                      active: i == active,
                      passed: minute >= timed[i].$2.end,
                      foreground: fg,
                      background: bg,
                      target: target,
                      expansion: expansion,
                      onOpen: onOpen,
                    ),
                  ),
                  if (expansion > 0)
                    Positioned(
                      left: (nodes[i] - labelWidth / 2)
                          .clamp(0, width - labelWidth)
                          .toDouble(),
                      top: trackY + lerpDouble(24, 28, expansion)!,
                      width: labelWidth,
                      height: 16 * expansion,
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: expansion,
                          child: Center(
                            child: FittedBox(
                              child: Text(
                                fmtMin(timed[i].$2.start),
                                style: tt.labelMedium?.copyWith(color: fg),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

class _DayNode extends StatelessWidget {
  const _DayNode({
    required this.slot,
    required this.bell,
    required this.active,
    required this.passed,
    required this.foreground,
    required this.background,
    required this.onOpen,
    required this.target,
    required this.expansion,
  });

  final LessonSlot slot;
  final BellSlot bell;
  final bool active;
  final bool passed;
  final Color foreground;
  final Color background;
  final ValueChanged<LessonSlot> onOpen;
  final double target;
  final double expansion;

  @override
  Widget build(BuildContext context) {
    final size = math.min(
      target,
      active ? lerpDouble(32, 48, expansion)! : lerpDouble(24, 36, expansion)!,
    );
    final color = active || passed
        ? foreground
        : Color.alphaBlend(foreground.withValues(alpha: .13), background);
    final onColor = active || passed ? background : foreground;
    final status = active
        ? ', идёт сейчас'
        : passed
        ? ', завершена'
        : '';
    void open() => onOpen(slot);

    return Semantics(
      button: true,
      selected: active,
      label:
          '${slot.number} пара, ${slot.subjects.join(' / ')}, ${fmtMin(bell.start)}$status',
      onTap: open,
      excludeSemantics: true,
      child: InkResponse(
        containedInkWell: true,
        radius: 24,
        onTap: open,
        child: Center(
          child: SizedBox.square(
            dimension: size,
            child: AnimatedContainer(
              duration: Motion.level == 0
                  ? context.motion(Motion.shape)
                  : Duration.zero,
              curve: Motion.standard,
              decoration: ShapeDecoration(
                color: color,
                shape: active || passed
                    ? expressiveShape(JournalShape.cookie)
                    : const CircleBorder(),
              ),
              alignment: Alignment.center,
              child: FittedBox(
                child: passed
                    ? Icon(Icons.check_rounded, color: onColor, size: 14)
                    : Text(
                        '${slot.number}',
                        style: context.tt.labelLarge?.copyWith(color: onColor),
                      ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TimelineWave extends CustomPainter {
  const _TimelineWave({
    required this.from,
    required this.to,
    required this.done,
    required this.y,
    required this.line,
    required this.showProgress,
    required this.amplitude,
  });
  final double from;
  final double to;
  final double done;
  final double y;
  final Color line;
  final bool showProgress;
  final double amplitude;

  @override
  void paint(Canvas canvas, Size size) {
    if (to <= from) return;
    final track = Paint()
      ..color = line.withValues(alpha: .35)
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(Offset(from, y), Offset(to, y), track);
    if (!showProgress) return;
    final path = Path()..moveTo(from, y);
    final end = done.clamp(from, to);
    for (double x = from; x < end; x += 2) {
      path.lineTo(x, y + amplitude * math.sin((x - from) * math.pi / 10));
    }
    path.lineTo(end.toDouble(), y);
    canvas.drawPath(
      path,
      Paint()
        ..color = line
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke,
    );
  }

  @override
  bool shouldRepaint(_TimelineWave old) =>
      from != old.from ||
      to != old.to ||
      done != old.done ||
      y != old.y ||
      line != old.line ||
      showProgress != old.showProgress ||
      amplitude != old.amplitude;
}
