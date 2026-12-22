import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import 'day_progress_rail.dart';
import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Сегменты пар и настоящих перерывов. При смене состояния границы и зоны
/// нажатия неподвижны: меняются только очертание, цвет и заполнение сегмента.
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
    final parts = _parts(slots, profile);
    if (parts.isEmpty) return const SizedBox.shrink();
    final open = expansion.clamp(0.0, 1.0).toDouble();
    final end = parts.map((p) => p.end).reduce(math.max);
    final currentIndex = parts.indexWhere(
      (part) => minute >= part.start && minute < part.end,
    );
    final current = currentIndex < 0 ? null : parts[currentIndex];
    final internalPause = current?.innerPause;
    final isInternalPause = internalPause?.contains(minute) ?? false;
    final status = switch (current) {
      final _Part _ when isInternalPause =>
        '${internalPause!.label} · ${internalPause.end - internalPause.start} мин',
      final _Part p when p.slot == null => '${p.pause} · ${p.duration} мин',
      final _Part p =>
        '${p.slot!.number} пара · до ${fmtMin(internalPause != null && minute < internalPause.start ? internalPause.start : p.end)}',
      _ when minute < parts.first.start =>
        'Начало в ${fmtMin(parts.first.start)}',
      _ when minute >= end => 'День завершён',
      _ => '${fmtMin(parts.first.start)}–${fmtMin(end)}',
    };
    final duration = context.motion(Motion.ms(320));
    final pauseTone = tertiaryTone(context.cs);
    final fillTone = _safeFill(bg, fg);
    return Semantics(
      label:
          'Ход дня, с ${fmtMin(parts.first.start)} до ${fmtMin(end)}. $status'
          '${current == null ? '' : '. Сейчас ${fmtMin(minute)}'}',
      container: true,
      explicitChildNodes: true,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          if (!width.isFinite || width <= 0) return const SizedBox.shrink();
          final boxes = _bounds(parts, width);
          final hasPauses = parts.any(
            (part) => part.slot == null || part.innerPause != null,
          );
          final progress = current == null
              ? (minute < parts.first.start ? 0.0 : 1.0)
              : (boxes[currentIndex].$1 +
                        boxes[currentIndex].$2 *
                            ((minute - current.start) / current.duration)) /
                    width;
          return RepaintBoundary(
            key: const ValueKey('home-timeline-track'),
            child: SizedBox(
              width: width,
              height: 48 + 28 * open,
              child: Stack(
                clipBehavior: Clip.hardEdge,
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 48,
                    child: _PressedRow(
                      builder: (pressed, highlight) {
                        final visual = _pressedBounds(
                          parts,
                          boxes,
                          parts.indexWhere((p) => p.widgetKey == pressed),
                          context.reduceMotion
                              ? 0
                              : Motion.level == 1
                              ? .06
                              : .15,
                        );
                        return Stack(
                          clipBehavior: Clip.none,
                          children: [
                            for (var i = 0; i < parts.length; i++)
                              Positioned(
                                key: parts[i].widgetKey,
                                left: boxes[i].$1,
                                width: boxes[i].$2,
                                top: 0,
                                height: 48,
                                child: MotionPart(
                                  stage: i + 1,
                                  role: MotionRole.row,
                                  child: _DaySegment(
                                    part: parts[i],
                                    selected: i == currentIndex,
                                    minute: minute,
                                    first: i == 0,
                                    last: i == parts.length - 1,
                                    expansion: open,
                                    duration: duration,
                                    bg: bg,
                                    fg: fg,
                                    pauseTone: pauseTone,
                                    fillTone: fillTone,
                                    onOpen: onOpen,
                                    visualOffset: (
                                      visual[i].$1 - boxes[i].$1,
                                      boxes[i].$1 +
                                          boxes[i].$2 -
                                          visual[i].$1 -
                                          visual[i].$2,
                                    ),
                                    pressed: parts[i].widgetKey == pressed,
                                    onHighlight: (down) =>
                                        highlight(parts[i].widgetKey, down),
                                  ),
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                  ),
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: 7,
                    child: DayProgressRail(
                      progress: progress,
                      inLesson: current?.slot != null && !isInternalPause,
                      ink: fg,
                      track: Color.lerp(bg, fg, .30)!,
                    ),
                  ),
                  if (open > 0)
                    Positioned(
                      left: 0,
                      right: 0,
                      top: 48,
                      height: 28 * open,
                      child: ExcludeSemantics(
                        child: Opacity(
                          opacity: const Interval(.35, 1).transform(open),
                          child: _RailLabels(
                            status: status,
                            clock: current == null ? null : fmtMin(minute),
                            hasPauses: hasPauses,
                            foreground: fg,
                            pauseColor: Color.lerp(bg, pauseTone.bg, .69)!,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _InnerPause {
  const _InnerPause(this.start, this.end, this.label);
  final int start;
  final int end;
  final String label;
  bool contains(int minute) => minute >= start && minute < end;
}

class _Part {
  const _Part({
    required this.start,
    required this.end,
    this.slot,
    this.innerPause,
    this.pause,
  });
  final int start;
  final int end;
  final LessonSlot? slot;
  final _InnerPause? innerPause;
  final String? pause;

  int get duration => end - start;

  ValueKey<String> get widgetKey => ValueKey(
    slot == null
        ? 'home-day-pause-$start-$end'
        : 'home-day-node-${slot!.number}',
  );
}

List<_Part> _parts(List<LessonSlot> slots, BellProfile profile) {
  final seen = <int>{};
  final timed = [
    for (final slot in slots)
      if (seen.add(slot.number))
        if (profile[slot.number] case final bell? when bell.valid) (slot, bell),
  ]..sort((a, b) => a.$2.start.compareTo(b.$2.start));
  final result = <_Part>[];
  BellSlot? prior;
  int? priorNumber;
  for (final (slot, bell) in timed) {
    if (prior case final previous? when previous.end < bell.start) {
      final missingPair = profile.slots.values.any(
        (candidate) =>
            candidate.start < bell.start && candidate.end > previous.end,
      );
      result.add(
        _Part(
          start: previous.end,
          end: bell.start,
          pause: missingPair
              ? 'Окно'
              : priorNumber != null && profile.isLunchAfter(priorNumber)
              ? 'Обед'
              : 'Перерыв',
        ),
      );
    }
    final recess = bell.breakStart;
    final resumes = bell.breakEnd;
    // A conflicting custom class still occupies time; don't mark any of
    // that interval as a pause on its account.
    final split =
        recess != null &&
        resumes != null &&
        !timed.any(
          (entry) =>
              entry.$1.number != slot.number &&
              entry.$2.start < resumes &&
              entry.$2.end > recess,
        );
    result.add(
      _Part(
        start: bell.start,
        end: bell.end,
        slot: slot,
        innerPause: split
            ? _InnerPause(
                recess,
                resumes,
                bell.lunchInside ? 'Обед' : 'Перерыв',
              )
            : null,
      ),
    );
    if (prior == null || bell.end > prior.end) {
      prior = bell;
      priorNumber = slot.number;
    }
  }
  return result;
}

List<(double, double)> _bounds(List<_Part> parts, double width) {
  final lessonCount = parts.where((p) => p.slot != null).length;
  final gap = math.min(3.0, width / (parts.length * 9));
  final available = width - gap * (parts.length - 1);
  // A 30-minute pause is visibly longer than a short pause. With a dense
  // schedule, scale pause widths together rather than sacrificing an entire
  // lesson hit target to one gap.
  final pauses = [
    for (final part in parts)
      part.slot == null
          ? (7 + .48 * part.duration).clamp(9.0, 25.0).toDouble()
          : 0.0,
  ];
  final pauseWanted = pauses.fold(0.0, (a, b) => a + b);
  final pauseBudget = math.min(
    pauseWanted,
    math.max(available * .12, available - lessonCount * 48),
  );
  final usableForLessons = available - pauseBudget;
  final minimum = math.min(48.0, usableForLessons / lessonCount);
  final flex = math.max(0.0, usableForLessons - minimum * lessonCount);
  final weights = [
    for (final part in parts)
      part.slot == null ? 0 : part.duration.clamp(12, 120),
  ];
  final sum = weights.fold(0, (a, b) => a + b);
  final boxes = <(double, double)>[];
  var left = 0.0;
  for (var i = 0; i < parts.length; i++) {
    final size = i == parts.length - 1
        ? width - left
        : parts[i].slot == null
        ? pauses[i] * pauseBudget / pauseWanted
        : minimum + flex * weights[i] / sum;
    boxes.add((left, size));
    left += size + gap;
  }
  return boxes;
}

// При нажатии ширина заимствуется у ближайших соседей, а не у всей строки.
// У номеров сохраняем доступный минимум; в плотном расписании остаётся
// смена формы без раздвигания. Исходные зоны касания не перемещаются.
List<(double, double)> _pressedBounds(
  List<_Part> parts,
  List<(double, double)> boxes,
  int index,
  double fraction,
) {
  if (index < 0 || fraction <= 0 || boxes.length < 2) return boxes;
  final delta = List<double>.filled(boxes.length, 0);
  var need = math.min(boxes[index].$2 * fraction, 14.0);
  for (var d = 1; d < boxes.length && need > .001; d++) {
    final neighbors = [
      if (index - d >= 0) index - d,
      if (index + d < boxes.length) index + d,
    ];
    double slack(int i) =>
        math.max(0, boxes[i].$2 - (parts[i].slot == null ? 7 : 48));
    final available = neighbors.fold(0.0, (a, i) => a + slack(i));
    if (available == 0) continue;
    final take = math.min(need, available);
    for (final i in neighbors) {
      delta[i] -= take * slack(i) / available;
    }
    delta[index] += take;
    need -= take;
  }
  var shift = 0.0;
  final result = <(double, double)>[];
  for (var i = 0; i < boxes.length; i++) {
    result.add((boxes[i].$1 + shift, boxes[i].$2 + delta[i]));
    shift += delta[i];
  }
  return result;
}

typedef _Highlight = void Function(Key key, bool down);

class _PressedRow extends StatefulWidget {
  const _PressedRow({required this.builder});
  final Widget Function(Key?, _Highlight) builder;
  @override
  State<_PressedRow> createState() => _PressedRowState();
}

class _PressedRowState extends State<_PressedRow> {
  Key? _pressed;
  void _highlight(Key key, bool down) {
    if (!mounted || (!down && _pressed != key)) return;
    final next = down ? key : null;
    if (next != _pressed) setState(() => _pressed = next);
  }

  @override
  Widget build(BuildContext context) => widget.builder(_pressed, _highlight);
}

// Keep numbered segments readable even at full fill, including custom themes.
Color _safeFill(Color background, Color foreground) {
  final label = foreground.computeLuminance();
  var lo = 0.0;
  var hi = .38;
  for (var i = 0; i < 9; i++) {
    final t = (lo + hi) / 2;
    final value = Color.lerp(background, foreground, t)!.computeLuminance();
    final contrast =
        (math.max(label, value) + .05) / (math.min(label, value) + .05);
    if (contrast >= 4.5) {
      lo = t;
    } else {
      hi = t;
    }
  }
  return Color.lerp(background, foreground, lo)!;
}

class _RailLabels extends StatelessWidget {
  const _RailLabels({
    required this.status,
    required this.clock,
    required this.hasPauses,
    required this.foreground,
    required this.pauseColor,
  });

  final String status;
  final String? clock;
  final bool hasPauses;
  final Color foreground;
  final Color pauseColor;

  @override
  Widget build(BuildContext context) {
    final style = context.tt.labelMedium?.copyWith(color: foreground);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          flex: 3,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(status, style: style, maxLines: 1),
          ),
        ),
        if (clock case final current?) ...[
          const SizedBox(width: 8),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(current, style: style, maxLines: 1),
            ),
          ),
        ],
        if (hasPauses) ...[
          const SizedBox(width: 8),
          Flexible(
            flex: 2,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerEnd,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 9,
                    height: 5,
                    decoration: BoxDecoration(
                      color: pauseColor,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(2),
                        topRight: Radius.circular(4),
                        bottomLeft: Radius.circular(4),
                        bottomRight: Radius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text('перерывы', style: style, maxLines: 1),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _DaySegment extends StatelessWidget {
  const _DaySegment({
    required this.part,
    required this.selected,
    required this.minute,
    required this.first,
    required this.last,
    required this.expansion,
    required this.duration,
    required this.bg,
    required this.fg,
    required this.pauseTone,
    required this.fillTone,
    required this.onOpen,
    required this.visualOffset,
    required this.pressed,
    required this.onHighlight,
  });

  final (double, double) visualOffset;
  final bool pressed;
  final ValueChanged<bool> onHighlight;
  final _Part part;
  final bool selected;
  final int minute;
  final bool first;
  final bool last;
  final double expansion;
  final Duration duration;
  final Color bg;
  final Color fg;
  final Tone pauseTone;
  final Color fillTone;
  final ValueChanged<LessonSlot> onOpen;

  @override
  Widget build(BuildContext context) {
    final slot = part.slot;
    final pause = slot == null;
    final completed = minute >= part.end;
    final insetPause = part.innerPause;
    final insetActive = insetPause?.contains(minute) ?? false;
    final target = _Frame(
      focus: selected ? 1 : 0,
      progress: ((minute - part.start) / part.duration)
          .clamp(0.0, 1.0)
          .toDouble(),
      complete: completed ? 1 : 0,
      inset: insetActive ? 1 : 0,
      press: pressed ? 1 : 0,
    );
    final label = pause
        ? '${part.pause}, ${fmtMin(part.start)}–${fmtMin(part.end)}, ${part.duration} мин'
        : '${slot.number} пара, ${slot.subjects.join(' / ')}, ${fmtMin(part.start)}'
              '${insetPause == null ? '' : ', ${insetPause.label.toLowerCase()} внутри пары, ${fmtMin(insetPause.start)}–${fmtMin(insetPause.end)}'}';
    return Semantics(
      label:
          '$label${insetActive
              ? ', сейчас на перерыве'
              : selected
              ? ', сейчас'
              : completed
              ? ', завершено'
              : ''}',
      button: !pause,
      selected: selected,
      onTap: pause ? null : () => onOpen(slot),
      excludeSemantics: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnimatedPositioned(
            key: ValueKey('home-day-visual-${part.widgetKey.value}'),
            left: visualOffset.$1,
            right: visualOffset.$2,
            top: 0,
            bottom: 0,
            duration: context.motion(Motion.shape),
            curve: Motion.standard,
            child: TweenAnimationBuilder<_Frame>(
              tween: _FrameTween(end: target),
              duration: duration,
              curve: Curves.easeInOutCubic,
              builder: (context, frame, child) {
                return CustomPaint(
                  painter: _SegmentPainter(
                    frame: frame,
                    pause: pause,
                    first: first,
                    last: last,
                    expansion: expansion,
                    bg: bg,
                    fg: fg,
                    pauseTone: pauseTone,
                    fillTone: fillTone,
                    inset: insetPause == null
                        ? null
                        : (
                            (insetPause.start - part.start) / part.duration,
                            (insetPause.end - part.start) / part.duration,
                          ),
                  ),
                  child: child,
                );
              },
              child: SizedBox.expand(
                child: pause
                    ? null
                    : Center(
                        child: SizedBox(
                          height: 20,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '${slot.number}',
                              maxLines: 1,
                              style: context.tt.labelLarge?.copyWith(
                                color: fg,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ),
                      ),
              ),
            ),
          ),
          if (!pause)
            Positioned.fill(
              child: InkWell(
                borderRadius: BorderRadius.circular(14),
                onTap: () => onOpen(slot),
                onHighlightChanged: onHighlight,
              ),
            ),
        ],
      ),
    );
  }
}

class _Frame {
  const _Frame({
    required this.focus,
    required this.progress,
    required this.complete,
    required this.inset,
    required this.press,
  });

  final double focus;
  final double progress;
  final double complete;
  final double inset;
  final double press;

  @override
  bool operator ==(Object other) =>
      other is _Frame &&
      focus == other.focus &&
      progress == other.progress &&
      complete == other.complete &&
      inset == other.inset &&
      press == other.press;

  @override
  int get hashCode => Object.hash(focus, progress, complete, inset, press);
}

class _FrameTween extends Tween<_Frame> {
  _FrameTween({required super.end});

  @override
  _Frame lerp(double t) {
    final x = begin!;
    final y = end!;
    return _Frame(
      focus: lerpDouble(x.focus, y.focus, t)!,
      progress: lerpDouble(x.progress, y.progress, t)!,
      complete: lerpDouble(x.complete, y.complete, t)!,
      inset: lerpDouble(x.inset, y.inset, t)!,
      press: lerpDouble(x.press, y.press, t)!,
    );
  }
}

class _SegmentPainter extends CustomPainter {
  const _SegmentPainter({
    required this.frame,
    required this.pause,
    required this.first,
    required this.last,
    required this.expansion,
    required this.bg,
    required this.fg,
    required this.pauseTone,
    required this.fillTone,
    this.inset,
  });

  final _Frame frame;
  final bool pause;
  final bool first;
  final bool last;
  final double expansion;
  final Color bg;
  final Color fg;
  final Tone pauseTone;
  final Color fillTone;
  final (double, double)? inset;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0) return;
    final f = frame.focus;
    final h = pause
        ? lerpDouble(13, 16, expansion)! + 5 * f
        : lerpDouble(23, 28, expansion)! + 5 * f;
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width,
      height: h,
    );
    Radius radius(double a, double b) => Radius.circular(
      math.min(
        size.width / 2,
        lerpDouble(lerpDouble(a, b, f)!, 6, frame.press)!,
      ),
    );
    final shape = RRect.fromRectAndCorners(
      box,
      topLeft: radius(
        pause
            ? 5
            : first
            ? 16
            : 11,
        pause ? 7 : 16,
      ),
      topRight: radius(
        pause
            ? 9
            : last
            ? 16
            : 6,
        pause ? 11 : 9,
      ),
      bottomRight: radius(
        pause
            ? 5
            : last
            ? 16
            : 6,
        pause ? 7 : 13,
      ),
      bottomLeft: radius(
        pause
            ? 9
            : first
            ? 16
            : 11,
        pause ? 11 : 9,
      ),
    ).scaleRadii();
    final quiet = Color.lerp(bg, fillTone, .53)!;
    final done = Color.lerp(bg, fillTone, .84)!;
    final breakBg = Color.lerp(bg, pauseTone.bg, .74)!;
    final base = Color.lerp(pause ? breakBg : quiet, done, frame.complete)!;
    final fill = pause ? Color.lerp(breakBg, pauseTone.fg, .25)! : fillTone;
    canvas.drawRRect(shape, Paint()..color = base);
    if (f > .001 && frame.progress > .001) {
      canvas.save();
      canvas.clipRRect(shape);
      final x = size.width * frame.progress;
      canvas.drawRect(
        Rect.fromLTRB(0, box.top, x, box.bottom),
        Paint()..color = Color.lerp(base, fill, f)!,
      );
      canvas.restore();
    }
    if (inset case (final start, final end) when size.width >= 12) {
      // The internal break belongs to the lesson, not another pill or tap
      // target. Put a short inset on the lower edge so the number stays clear.
      final center = ((start + end) / 2 * size.width)
          .clamp(5.5, size.width - 5.5)
          .toDouble();
      final markWidth = math.min(
        size.width - 4,
        (((end - start) * size.width).clamp(5.0, 19.0) + frame.inset * 3),
      );
      final mark = Rect.fromCenter(
        center: Offset(center, box.bottom - 3.8),
        width: markWidth,
        height: 2.5 + frame.inset * 1.1,
      );
      final quietPause = Color.lerp(base, pauseTone.bg, .79)!;
      final activePause = Color.lerp(pauseTone.bg, fg, .31)!;
      canvas.save();
      canvas.clipRRect(shape);
      canvas.drawRRect(
        RRect.fromRectAndRadius(mark, const Radius.circular(2)),
        Paint()..color = Color.lerp(quietPause, activePause, frame.inset)!,
      );
      canvas.restore();
    }
    if (f > .001 && size.width >= 4) {
      final ring = pause ? Color.lerp(pauseTone.bg, fg, .45)! : fg;
      canvas.drawRRect(
        shape.deflate(.65),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3
          ..color = ring.withValues(alpha: .82 * f),
      );
    }
    if (pause) {
      canvas.drawCircle(
        size.center(Offset.zero),
        math.min(1.5, size.width / 5),
        Paint()..color = Color.lerp(pauseTone.fg, fg, frame.complete * .36)!,
      );
    }
  }

  @override
  bool shouldRepaint(_SegmentPainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.pause != pause ||
      oldDelegate.first != first ||
      oldDelegate.last != last ||
      oldDelegate.expansion != expansion ||
      oldDelegate.bg != bg ||
      oldDelegate.fg != fg ||
      oldDelegate.fillTone != fillTone ||
      oldDelegate.inset != inset ||
      oldDelegate.pauseTone.bg != pauseTone.bg ||
      oldDelegate.pauseTone.fg != pauseTone.fg;
}
