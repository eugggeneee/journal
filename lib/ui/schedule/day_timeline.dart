import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../kit/foundation/journal_theme.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_steps.dart';
import 'lesson_card.dart';
import 'calendar_grid.dart';

class DayTimeline extends StatelessWidget {
  const DayTimeline({
    super.key,
    required this.date,
    required this.slots,
    required this.store,
    required this.now,
    this.selectedLesson,
    this.onOpenLesson,
    this.cachedWarning = false,
    this.tourAnchorsEnabled = true,
  });
  final DateTime date;
  final List<LessonSlot> slots;
  final AppStore store;
  final DateTime now;
  final int? selectedLesson;
  final ValueChanged<LessonSlot>? onOpenLesson;
  final bool cachedWarning;
  final bool tourAnchorsEnabled;

  @override
  Widget build(BuildContext context) {
    final profile = store.bellProfileFor(date);
    final compact = onOpenLesson != null || cachedWarning;
    final minute = !cachedWarning && sameDay(date, now)
        ? now.hour * 60 + now.minute
        : null;
    final numbered = [...slots]..sort((a, b) => a.number.compareTo(b.number));
    final timed = numbered.where((s) => profile[s.number] != null).toList()
      ..sort(
        (a, b) => profile[a.number]!.start.compareTo(profile[b.number]!.start),
      );
    final next = timed
        .where((s) => minute != null && profile[s.number]!.start > minute)
        .firstOrNull;
    final darker = darkerLessons(slots);
    final rows = <Widget>[];
    var lessonIndex = 0;
    Widget anchor(Widget card) {
      final i = lessonIndex++;
      if (i >= 2 || !tourAnchorsEnabled) return card;
      return TourAnchor(
        target: i == 0 ? TourTarget.lessonOpen : TourTarget.lessonHold,
        child: card,
      );
    }

    for (var i = 0; i < timed.length; i++) {
      final slot = timed[i];
      final bell = profile[slot.number]!;
      final previous = i > 0 ? timed[i - 1] : null;
      final from = previous == null
          ? bell.start ~/ 60 * 60
          : profile[previous.number]!.end;
      if (!cachedWarning && from < bell.start && (i > 0 || !compact)) {
        final gap = previous == null
            ? null
            : gapBetween(profile, previous.number, slot.number);
        final label = gap == null ? const SizedBox.shrink() : _BreakLabel(gap);
        if (!compact) {
          rows.add(
            CalendarBand(
              start: from,
              end: bell.start,
              minute: minute,
              child: label,
            ),
          );
        } else if (gap != null) {
          rows.add(label);
        }
      }
      final card = anchor(
        LessonCard(
          slot: slot,
          date: date,
          store: store,
          darker: darker.contains(slot.number),
          minute: minute,
          next: slot == next,
          selected: selectedLesson == slot.number,
          onOpen: onOpenLesson == null ? null : () => onOpenLesson!(slot),
        ),
      );
      rows.add(
        compact
            ? Padding(padding: const JournalInsets.only(bottom: 8), child: card)
            : CalendarBand(
                start: bell.start,
                end: bell.end,
                minute: minute,
                child: Padding(
                  padding: const JournalInsets.fromLTRB(8, 2, 0, 2),
                  child: card,
                ),
              ),
      );
    }
    if (numbered.any((s) => profile[s.number] == null)) {
      rows.add(
        Padding(
          padding: const JournalInsets.symmetric(vertical: 8),
          child: Text(
            'Время звонков не задано',
            style: context.tt.labelLarge?.copyWith(
              color: context.cs.onSurfaceVariant,
            ),
          ),
        ),
      );
    }
    for (final slot in numbered.where((s) => profile[s.number] == null)) {
      rows.add(
        Padding(
          padding: const JournalInsets.symmetric(vertical: 3),
          child: anchor(
            LessonCard(
              slot: slot,
              date: date,
              store: store,
              darker: darker.contains(slot.number),
              selected: selectedLesson == slot.number,
              onOpen: onOpenLesson == null ? null : () => onOpenLesson!(slot),
            ),
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: rows,
    );
  }
}

class _BreakLabel extends StatelessWidget {
  const _BreakLabel(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    final lunch = label.startsWith('Обед');
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const JournalInsets.fromLTRB(8, 2, 4, 2),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: context.cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Padding(
            padding: const JournalInsets.symmetric(horizontal: 8, vertical: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  lunch ? Icons.local_cafe_outlined : Icons.timer_outlined,
                  size: 14,
                  color: context.cs.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: context.tt.labelMedium?.copyWith(
                      color: context.cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
