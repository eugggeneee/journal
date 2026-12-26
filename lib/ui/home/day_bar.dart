import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/schedule/progress_pauses.dart';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:flutter/scheduler.dart' show Ticker;

import '../kit/animation/tab_switcher.dart';
import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Текущая пара мягко раздвигает соседей. Сегменты, их подписи, семантика
/// и области нажатия занимают одни и те же реальные границы.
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
        '${p.slot!.number}-я пара · до ${fmtMin(internalPause != null && minute < internalPause.start ? internalPause.start : p.end)}',
      _ when minute < parts.first.start =>
        'Начало в ${fmtMin(parts.first.start)}',
      _ when minute >= end => 'День завершён',
      _ => '${fmtMin(parts.first.start)}–${fmtMin(end)}',
    };
    final motion = context.motion(Motion.short);
    final visible =
        TickerMode.valuesOf(context).enabled &&
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    final duration = visible ? motion : Duration.zero;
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
                        final target = _focusedWidths(
                          parts,
                          boxes,
                          currentIndex,
                          pressed,
                        );
                        return _SpringRow(
                          base: boxes,
                          widths: target,
                          parts: parts,
                          children: [
                            for (var i = 0; i < parts.length; i++)
                              _DaySegment(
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
                                pressed: parts[i].widgetKey == pressed,
                                onHighlight: (down) =>
                                    highlight(parts[i].widgetKey, down),
                              ),
                          ],
                        );
                      },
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
      result.add(
        _Part(
          start: previous.end,
          end: bell.start,
          pause: progressGap(profile, previous, priorNumber, bell)?.label,
        ),
      );
    }
    final recess = bell.breakStart;
    final resumes = bell.breakEnd;
    // A conflicting custom class still occupies time; don't mark any of
    // that interval as a pause on its account.
    final split = visibleInnerPause(
      slot.number,
      bell,
      timed.map((e) => (e.$1.number, e.$2)),
    );
    result.add(
      _Part(
        start: bell.start,
        end: bell.end,
        slot: slot,
        innerPause: split
            ? _InnerPause(
                recess!,
                resumes!,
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

// Strong active card, quieter pressure response. Adjacent cards give up most
// of the space; distant ones contribute just enough to keep all labels legible.
List<double> _focusedWidths(
  List<_Part> parts,
  List<(double, double)> boxes,
  int active,
  Key? pressed,
) {
  final w = [for (final box in boxes) box.$2];
  final floors = [
    for (var i = 0; i < w.length; i++) _minimumWidth(parts[i], w[i]),
  ];
  void expand(int index, double request) {
    if (index < 0 || w.length < 2) return;
    var need = request;
    // Ближайшие соседи уступают место первыми, пока читается номер.
    for (var round = 0; round < w.length && need > .001; round++) {
      final weights = [
        for (var i = 0; i < w.length; i++)
          i == index || w[i] - floors[i] < .001
              ? 0.0
              : 1 / math.pow((i - index).abs(), 1.45).toDouble(),
      ];
      final total = weights.fold(0.0, (a, b) => a + b);
      if (total == 0) break;
      var taken = 0.0;
      for (var i = 0; i < w.length; i++) {
        if (weights[i] == 0) continue;
        final part = math.min(w[i] - floors[i], need * weights[i] / total);
        w[i] -= part;
        taken += part;
      }
      w[index] += taken;
      need -= taken;
    }
  }

  if (active >= 0) {
    final pause = parts[active].slot == null;
    expand(
      active,
      pause ? math.min(12.0, w[active] * .58) : math.min(30.0, w[active] * .24),
    );
  }
  final touch = parts.indexWhere((p) => p.widgetKey == pressed);
  if (touch >= 0 && touch == active) {
    expand(touch, math.min(10.0, boxes[touch].$2 * .10));
  }
  return w;
}

double _minimumWidth(_Part part, double original) => part.slot == null
    ? math.min(7.0, original * .80)
    : (original >= 48
          ? 48.0
          : math.min(original, math.max(24.0, original * .84)));

// A quick reversal can otherwise briefly undershoot the donors' minimum.
// Bound the displayed geometry only: the underlying springs keep their velocity.
List<double> _readableWidths(List<double> raw, List<double> minimum) {
  var deficit = 0.0, slack = 0.0;
  for (var i = 0; i < raw.length; i++) {
    final delta = raw[i] - minimum[i];
    if (delta < 0) {
      deficit -= delta;
    } else {
      slack += delta;
    }
  }
  if (deficit <= 1e-8) return raw;
  if (slack <= deficit) return minimum;
  final keep = 1 - deficit / slack;
  return [
    for (var i = 0; i < raw.length; i++)
      minimum[i] + math.max(0.0, raw[i] - minimum[i]) * keep,
  ];
}

// При повторной смене фокуса пружина стартует с нарисованной позиции и
// скорости. Донор на нижней границе не должен сначала «возвращать долг»
// невидимой пружины, прежде чем снова начнёт расширяться.
List<double> _visibleVelocity(
  List<double> widths,
  List<double> floors,
  List<double> velocity,
) {
  double deficit = 0, slack = 0, slackRate = 0;
  for (var i = 0; i < widths.length; i++) {
    final extra = widths[i] - floors[i];
    if (extra < 0) {
      deficit -= extra;
    } else {
      slack += extra;
      if (extra > 0 || velocity[i] > 0) slackRate += velocity[i];
    }
  }
  if (deficit <= 1e-8) return velocity;
  if (slack <= deficit) return List.filled(widths.length, 0);
  // Суммарная ширина и её скорость постоянны. Дифференцируем то же
  // распределение доступного места, что используется при отрисовке.
  final keep = 1 - deficit / slack;
  return [
    for (var i = 0; i < widths.length; i++)
      if (widths[i] > floors[i] || (widths[i] == floors[i] && velocity[i] > 0))
        keep * (velocity[i] - (widths[i] - floors[i]) * slackRate / slack)
      else
        0,
  ];
}

// A finite spatial spring per width, driven by one ticker. Coordinates sum
// to the same width, so neither the outer edges nor the gutters can drift.
class _SpringRow extends StatefulWidget {
  const _SpringRow({
    required this.base,
    required this.widths,
    required this.parts,
    required this.children,
  });
  final List<(double, double)> base;
  final List<double> widths;
  final List<_Part> parts;
  final List<Widget> children;
  @override
  State<_SpringRow> createState() => _SpringRowState();
}

class _SpringRowState extends State<_SpringRow>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  late List<double> _widths;
  late List<double> _minimum;
  List<SpringSimulation> _springs = const [];
  double _t = 0;
  bool _enabled = false;
  bool _elastic = false;
  static final _jelly = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 325,
    ratio: .66,
  );
  static final _calm = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 520,
    ratio: 1,
  );

  @override
  void initState() {
    super.initState();
    _minimum = [
      for (var i = 0; i < widget.parts.length; i++)
        _minimumWidth(widget.parts[i], widget.base[i].$2),
    ];
    _widths = widget.widths;
  }

  void _snap() {
    if (_ticker.isActive) _ticker.stop();
    _springs = const [];
    _t = 0;
    _widths = widget.widths;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !context.reduceMotion &&
        TickerMode.valuesOf(context).enabled &&
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_enabled) _snap();
  }

  bool get _inView {
    final appState = WidgetsBinding.instance.lifecycleState;
    if (appState != null && appState != AppLifecycleState.resumed) return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final view = RenderAbstractViewport.maybeOf(box);
    return view == null ||
        MatrixUtils.transformRect(
          box.getTransformTo(view),
          box.paintBounds,
        ).overlaps(view.paintBounds);
  }

  @override
  void didUpdateWidget(_SpringRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!listEquals(oldWidget.base, widget.base) ||
        !listEquals(
          [for (final p in oldWidget.parts) p.widgetKey],
          [for (final p in widget.parts) p.widgetKey],
        )) {
      _minimum = [
        for (var i = 0; i < widget.parts.length; i++)
          _minimumWidth(widget.parts[i], widget.base[i].$2),
      ];
      _snap();
      return;
    }
    if (listEquals(oldWidget.widths, widget.widths)) return;
    if (!_enabled || !_inView) {
      _snap();
      return;
    }
    final calm = MotionPolicy.levelOf(context) == 1;
    final spring = calm ? _calm : _jelly;
    // Keep an in-flight contour continuous if the profile changes during
    // a reversal. Off/hidden clears the entire geometry immediately.
    if (_springs.isEmpty) _elastic = !calm;
    final velocities = _visibleVelocity(_widths, _minimum, [
      for (var i = 0; i < _widths.length; i++)
        _springs.isEmpty ? 0.0 : _springs[i].dx(_t),
    ]);
    _widths = _readableWidths(_widths, _minimum);
    if (_ticker.isActive) _ticker.stop();
    _springs = [
      for (var i = 0; i < _widths.length; i++)
        SpringSimulation(
          spring,
          _widths[i],
          widget.widths[i],
          velocities[i],
          tolerance: const Tolerance(distance: .025, velocity: .45),
        ),
    ];
    _t = 0;
    _ticker.start();
  }

  void _tick(Duration elapsed) {
    _t = elapsed.inMicroseconds / Duration.microsecondsPerSecond;
    setState(() {
      if (!_inView || _springs.every((s) => s.isDone(_t))) {
        _snap();
      } else {
        _widths = [for (final spring in _springs) spring.x(_t)];
      }
    });
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final base = widget.base;
    final widths = _readableWidths(_widths, _minimum);
    final speeds = _elastic && _springs.isNotEmpty
        ? _visibleVelocity(_widths, _minimum, [
            for (final spring in _springs) spring.dx(_t),
          ])
        : null;
    final right = base.last.$1 + base.last.$2;
    final gap = base.length < 2 ? 0.0 : base[1].$1 - base[0].$2;
    var left = 0.0;
    final tiles = <Widget>[];
    for (var i = 0; i < base.length; i++) {
      final width = i == base.length - 1 ? right - left : widths[i];
      tiles.add(
        Positioned(
          key: widget.parts[i].widgetKey,
          left: left,
          width: math.max(0, width),
          top: 0,
          height: 48,
          child: _WidthFlow(
            // Elasticity comes from the actual presented width in dp/s,
            // not the time since a press. A neighbour being squeezed reacts
            // in the opposite direction. No separate animation or replay.
            rate: speeds == null ? 0 : speeds[i] / math.max(24.0, width),
            child: widget.children[i],
          ),
        ),
      );
      left += width + gap;
    }
    return Stack(children: tiles);
  }
}

/// Only the segment painter depends on width flow. Its static numeral,
/// semantic selection and 48 dp hit target stay in their real coordinates.
class _WidthFlow extends InheritedWidget {
  const _WidthFlow({required this.rate, required super.child});
  final double rate;
  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WidthFlow>()!.rate;
  @override
  bool updateShouldNotify(_WidthFlow old) => rate != old.rate;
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
    required this.pressed,
    required this.onHighlight,
  });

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
        : '${slot.number}-я пара, ${slot.subjects.join(' / ')}, ${fmtMin(part.start)}'
              '${insetPause == null ? '' : ', ${insetPause.label.toLowerCase()} внутри пары, ${fmtMin(insetPause.start)}–${fmtMin(insetPause.end)}'}';
    final number = SizedBox.expand(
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
    );
    Widget drawFrame(_Frame frame, Widget? child) => Builder(
      builder: (context) => CustomPaint(
        painter: _SegmentPainter(
          frame: frame,
          widthRate: _WidthFlow.of(context),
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
      ),
    );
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
          Positioned.fill(
            key: ValueKey('home-day-visual-${part.widgetKey.value}'),
            // The visual subtree alone stops and settles when the policy
            // changes. The positioned hit target, InkWell and semantics below
            // stay mounted. Merely changing an implicit duration to zero
            // would leave its existing same-target tween in flight.
            child: duration == Duration.zero
                ? drawFrame(target, number)
                : TweenAnimationBuilder<_Frame>(
                    tween: _FrameTween(end: target),
                    duration: duration,
                    curve: Motion.effects,
                    builder: (_, frame, child) => drawFrame(frame, child),
                    child: number,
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
    required this.widthRate,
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
  final double widthRate;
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
    final restHeight = pause
        ? lerpDouble(13, 16, expansion)! + 5 * f
        : lerpDouble(23, 28, expansion)! + 5 * f;
    // A soft saturation has no clipping cusp at fast reversals. Even in
    // dense rows this leaves the content, internal break and tap area clear.
    final strain = widthRate / math.sqrt(1 + widthRate * widthRate);
    final h = restHeight - (pause ? 1.6 : 3.4) * strain;
    final box = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width,
      height: h,
    );
    Radius radius(double a, double b) {
      final r = math.min(
        size.width / 2,
        lerpDouble(lerpDouble(a, b, f)!, 6, frame.press)!,
      );
      // The face taking space flattens. Its donors curl up instead.
      final left = strain * (1 - frame.press);
      return Radius.elliptical(r * (1 - .58 * left), r * (1 + .31 * left));
    }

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
      oldDelegate.widthRate != widthRate ||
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
