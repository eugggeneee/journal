import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/subject_names.dart';
import '../kit/animation/motion.dart';
import '../kit/components/shapes.dart';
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
    final duration = context.motion(Motion.short);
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
        child: Material(
          type: MaterialType.transparency,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(48),
            child: SpringSelection(
              selected: selected,
              builder: (context, spatial, amount) {
                final background = Color.lerp(
                  cs.surfaceContainerLow,
                  cs.primary,
                  amount.clamp(0.0, 1.0).toDouble(),
                )!;
                final luma = background.computeLuminance() + .05;
                Color readable(Color preferred) {
                  final ink = preferred.computeLuminance() + .05;
                  return math.max(luma, ink) / math.min(luma, ink) >= 4.5
                      ? preferred
                      : onColorFor(background);
                }

                final selectedInk = amount >= .5;
                final dayColor = readable(
                  selectedInk ? cs.onPrimary : cs.onSurface,
                );
                final nameColor = readable(
                  selectedInk
                      ? cs.onPrimary
                      : isWeekend(date)
                      ? cs.error
                      : cs.onSurfaceVariant,
                );
                final normal = compact ? 5.0 : 6.0;
                final active = compact ? 2.0 : 0.0;
                final inset = (normal + (active - normal) * spatial)
                    .clamp(active, normal)
                    .toDouble();
                return Container(
                  margin: JournalInsets.symmetric(vertical: inset),
                  decoration: BoxDecoration(
                    color: background,
                    borderRadius: BorderRadius.circular(48),
                  ),
                  child: Center(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            weekdayShort(date),
                            style: context.tt.labelMedium?.copyWith(
                              color: nameColor,
                              fontWeight: JournalType.emphasis,
                            ),
                          ),
                          SizedBox(height: compact ? 0 : 2),
                          Text(
                            '${date.day}',
                            style: context.tt.titleMedium?.copyWith(
                              fontWeight: JournalType.emphasis,
                              color: dayColor,
                              fontSize: compact
                                  ? context.tt.labelLarge?.fontSize
                                  : null,
                            ),
                          ),
                          SizedBox(height: compact ? 1 : 3),
                          AnimatedContainer(
                            duration: duration,
                            curve: Motion.defaultEffects,
                            height: 4,
                            width: marked || isToday ? 4 : 0,
                            decoration: BoxDecoration(
                              color: readable(
                                selectedInk ? cs.onPrimary : cs.primary,
                              ),
                              borderRadius: BorderRadius.circular(2),
                            ),
                          ),
                        ],
                      ),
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
