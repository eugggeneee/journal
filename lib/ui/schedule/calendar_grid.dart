import 'package:flutter/foundation.dart' show listEquals;

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/subject_names.dart';
import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

const double calendarGutter = 48;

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

/// Часы, события и текущее время привязаны к одним координатам. В режиме дня
/// интервал растёт с содержимым, в режиме недели шкала общая у всех колонок.
class CalendarBand extends StatelessWidget {
  const CalendarBand({
    super.key,
    required this.start,
    required this.end,
    required this.child,
    this.columns = 1,
    this.minute,
    this.todayColumn = 0,
    this.pixelsPerMinute = 1.35,
  });
  final int start;
  final int end;
  final int columns;
  final int? minute;
  final int todayColumn;
  final double pixelsPerMinute;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final live = minute;
    final showTime =
        live != null && todayColumn >= 0 && live >= start && live < end;
    final text = context.tt.labelSmall?.copyWith(
      color: cs.onSurfaceVariant,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return Stack(
      clipBehavior: Clip.none,
      children: [
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, box) {
              final columnWidth = (box.maxWidth - calendarGutter) / columns;
              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (var i = 0; i < columns; i++)
                    Positioned(
                      left: calendarGutter + i * columnWidth,
                      top: 0,
                      bottom: 0,
                      width: 1,
                      child: ColoredBox(
                        color: cs.outlineVariant.withValues(alpha: .48),
                      ),
                    ),
                  for (var h = ((start + 59) ~/ 60) * 60; h < end; h += 60) ...[
                    Positioned(
                      left: calendarGutter,
                      right: 0,
                      top: (h - start) * box.maxHeight / (end - start),
                      height: 1,
                      child: ColoredBox(
                        color: cs.outlineVariant.withValues(alpha: .50),
                      ),
                    ),
                    if (!showTime ||
                        (live - h).abs() * box.maxHeight / (end - start) > 22)
                      Positioned(
                        left: 0,
                        width: calendarGutter - 6,
                        top: (h - start) * box.maxHeight / (end - start),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(fmtMin(h), style: text),
                        ),
                      ),
                  ],
                ],
              );
            },
          ),
        ),
        Padding(
          padding: const JournalInsets.only(left: calendarGutter),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (end - start) * pixelsPerMinute,
              minWidth: double.infinity,
            ),
            child: child,
          ),
        ),
        if (showTime)
          Positioned.fill(
            child: IgnorePointer(
              child: LayoutBuilder(
                builder: (context, box) {
                  final width = (box.maxWidth - calendarGutter) / columns;
                  final y = (live - start) * box.maxHeight / (end - start);
                  final left = calendarGutter + todayColumn * width;
                  return Stack(
                    clipBehavior: Clip.none,
                    children: [
                      Positioned(
                        left: 0,
                        top: math.max(0, y - 9),
                        width: calendarGutter - 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: cs.primary,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                fmtMin(live),
                                semanticsLabel: 'Сейчас ${fmtMin(live)}',
                                style: text?.copyWith(
                                  color: cs.onPrimary,
                                  fontWeight: JournalType.heading,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Positioned(
                        left: left,
                        width: columns == 1 ? 8 : width,
                        top: y,
                        height: 1.5,
                        child: ColoredBox(color: cs.primary),
                      ),
                      Positioned(
                        left: left - 3,
                        top: y - 2.25,
                        width: 6,
                        height: 6,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: cs.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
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
    final dayColor = selected ? cs.onPrimary : cs.onSurface;
    final nameColor = selected
        ? cs.onPrimary
        : isWeekend(date)
        ? cs.error
        : cs.onSurfaceVariant;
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
            child: AnimatedContainer(
              duration: duration,
              curve: Motion.standard,
              margin: JournalInsets.symmetric(
                vertical: compact ? (selected ? 2 : 5) : (selected ? 0 : 6),
              ),
              decoration: BoxDecoration(
                color: selected ? cs.primary : cs.surfaceContainerLow,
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
                        curve: Motion.standard,
                        height: 4,
                        width: marked || isToday ? 4 : 0,
                        decoration: BoxDecoration(
                          color: selected ? cs.onPrimary : cs.primary,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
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
