import 'package:flutter/foundation.dart' show listEquals;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/subject_names.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Чередование начинается заново в каждом дне. Смена кабинета или порядка
/// подгрупп не меняет тон двух одинаковых занятий подряд.
Set<int> darkerLessons(Iterable<LessonSlot> slots) {
  final ordered = slots.toList()..sort((a, b) => a.number.compareTo(b.number));
  List<String>? previous;
  var darker = false;
  final result = <int>{};
  for (final slot in ordered) {
    final subjects =
        slot.subjects
            .map(
              (s) => (calendarSubjectAliases[s.trim()] ?? s)
                  .toLowerCase()
                  .replaceAll('ё', 'е')
                  .replaceAll(RegExp(r'\s+'), ' ')
                  .trim(),
            )
            .toSet()
            .toList()
          ..sort();
    if (previous != null && !listEquals(previous, subjects)) darker = !darker;
    if (darker) result.add(slot.number);
    previous = subjects;
  }
  return result;
}

Color lessonSurface(BuildContext context, bool darker) {
  final cs = context.cs;
  if (!darker) return cs.surfaceContainerHigh;
  return context.isDark ? cs.surfaceContainer : cs.surfaceContainerHighest;
}

/// Дата в ленте дней: вертикальная «пилюля» Material 3 Expressive. Выбранный день залит цветом primary,
/// выходные выделены цветом названия дня, а сегодня и дни с записями — точкой под числом.
class CalendarDate extends StatelessWidget {
  const CalendarDate({
    super.key,
    required this.date,
    required this.selected,
    required this.onTap,
    this.marked = false,
    this.compact = false,
  });
  final DateTime date;
  final bool selected;
  final bool marked;
  final bool compact;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final isToday = sameDay(date, studyDay());
    final shape = BorderRadius.circular(48);
    final type = context.tt;
    final duration = context.motion(Motion.short);
    Widget face(bool active) {
      final dayColor = active ? cs.onPrimary : cs.onSurface;
      final nameColor = active
          ? cs.onPrimary
          : isWeekend(date)
          ? cs.error
          : cs.onSurfaceVariant;
      return DecoratedBox(
        key: ValueKey(active ? 'date-active-face' : 'date-rest-face'),
        decoration: BoxDecoration(
          color: active ? cs.primary : cs.surfaceContainerLow,
          borderRadius: shape,
        ),
        child: Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  weekdayShort(date),
                  style: type.labelMedium?.copyWith(
                    color: nameColor,
                    fontWeight: JournalType.emphasis,
                  ),
                ),
                SizedBox(height: compact ? 0 : 2),
                Text(
                  '${date.day}',
                  style: type.titleMedium?.copyWith(
                    fontWeight: JournalType.emphasis,
                    color: dayColor,
                    fontSize: compact ? type.labelLarge?.fontSize : null,
                  ),
                ),
                SizedBox(height: compact ? 1 : 3),
                AnimatedContainer(
                  duration: duration,
                  curve: Motion.standard,
                  height: 4,
                  width: marked || isToday ? 4 : 0,
                  // Only the recorded-day state owns this size tween.
                  // The app palette already animates the ink; paint the
                  // current role directly instead of starting another clock.
                  child: DecoratedBox(
                    key: const ValueKey('date-mark-ink'),
                    decoration: BoxDecoration(
                      color: active ? cs.onPrimary : cs.primary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    late final restFace = face(false), activeFace = face(true);
    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      label:
          '${isToday ? 'Сегодня, ' : ''}${longDate(date)}${marked ? ', есть записи' : ''}',
      excludeSemantics: true,
      child: Padding(
        padding: JournalInsets.symmetric(
          horizontal: 2,
          vertical: compact ? 0 : 2,
        ),
        child: _DateFeedback(
          onTap: onTap,
          ink: selected ? cs.onPrimary : cs.onSurface,
          // The ink and its matching labels travel together through a reversal.
          builder: (stateLayer) => MotionValue(
            target: selected ? 1 : 0,
            speed: MotionSpeed.fast,
            domain: MotionDomain.effects,
            builder: (context, value, _) {
              final phase = value.clamp(0.0, 1.0);
              return Padding(
                padding: JournalInsets.symmetric(
                  vertical: compact ? 5 - 3 * phase : 6 * (1 - phase),
                ),
                child: Stack(
                  fit: StackFit.passthrough,
                  children: [
                    if (phase == 1) activeFace else restFace,
                    if (phase > 0 && phase < 1)
                      Positioned.fill(
                        child: ClipRRect(
                          clipper: _DateInkClip(
                            phase,
                            MotionPolicy.levelOf(context) == 0,
                          ),
                          child: activeFace,
                        ),
                      ),
                    Positioned.fill(child: stateLayer),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

// A state layer over the opaque date ink, sharing the real InkWell state.
// IgnorePointer keeps the underlying text, focused target and tap path intact.
class _DateFeedback extends StatefulWidget {
  const _DateFeedback({
    required this.onTap,
    required this.ink,
    required this.builder,
  });
  final VoidCallback onTap;
  final Color ink;
  final Widget Function(Widget) builder;
  @override
  State<_DateFeedback> createState() => _DateFeedbackState();
}

class _DateFeedbackState extends State<_DateFeedback> {
  final _states = WidgetStatesController();

  @override
  void dispose() {
    _states.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      onTap: widget.onTap,
      statesController: _states,
      borderRadius: BorderRadius.circular(48),
      overlayColor: WidgetStatePropertyAll(widget.ink.withValues(alpha: 0)),
      child: widget.builder(
        IgnorePointer(
          child: ValueListenableBuilder<Set<WidgetState>>(
            valueListenable: _states,
            builder: (context, states, _) {
              final alpha =
                  states.contains(WidgetState.pressed) ||
                      states.contains(WidgetState.focused)
                  ? .12
                  : states.contains(WidgetState.hovered)
                  ? .08
                  : 0.0;
              return TweenAnimationBuilder<double>(
                tween: Tween(end: alpha),
                curve: Motion.effects,
                duration: context.motion(
                  alpha == 0 ? Motion.short : Motion.press,
                ),
                builder: (context, a, _) => a == 0
                    ? const SizedBox.shrink()
                    : DecoratedBox(
                        key: const ValueKey('date-touch-state'),
                        decoration: ShapeDecoration(
                          shape: const StadiumBorder(),
                          color: widget.ink.withValues(alpha: a),
                        ),
                      ),
              );
            },
          ),
        ),
      ),
    ),
  );
}

// A seed at the centre opens into the same stadium as the settled date.
class _DateInkClip extends CustomClipper<RRect> {
  const _DateInkClip(this.phase, this.expressive);
  final double phase;
  final bool expressive;

  @override
  RRect getClip(Size size) {
    final stretch = phase * (2 - phase);
    final rect = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: size.width * stretch,
      height: size.height * phase,
    );
    // The ink opens broadside, gathers at two opposed shoulders, then
    // relaxes into the resting stadium. The number never distorts: its
    // foreground is revealed through exactly the same wet edge as the fill.
    final crown = rect.shortestSide / 2;
    final bell = 4 * phase * (1 - phase);
    final shoulder = crown * (1 - (expressive ? .95 * bell * bell : 0));
    return RRect.fromRectAndCorners(
      rect,
      topLeft: Radius.elliptical(
        shoulder,
        shoulder + (crown - shoulder) * phase,
      ),
      bottomRight: Radius.elliptical(
        shoulder + (crown - shoulder) * (1 - phase),
        shoulder,
      ),
      topRight: Radius.circular(crown),
      bottomLeft: Radius.circular(crown),
    );
  }

  @override
  bool shouldReclip(_DateInkClip oldClipper) =>
      phase != oldClipper.phase || expressive != oldClipper.expressive;
}

class CalendarDateDivider extends StatelessWidget {
  const CalendarDateDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.only(top: 8),
    child: Divider(
      height: 1,
      color: context.cs.outlineVariant.withValues(alpha: .6),
    ),
  );
}
