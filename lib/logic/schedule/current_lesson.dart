import '../../core/dates.dart';
import '../../data/models.dart';

/// Returns the one lesson that is actually in progress for this group/date.
LessonSlot? currentLesson({
  required DateTime now,
  required String group,
  required DaySchedule? schedule,
  required BellProfile bells,
  bool requireSingleSubject = true,
}) {
  if (group.isEmpty ||
      schedule == null ||
      schedule.group != group ||
      !sameDay(schedule.date, now)) {
    return null;
  }
  final minute = now.hour * 60 + now.minute;
  LessonSlot? current;
  for (final slot in schedule.slots) {
    final bell = bells[slot.number];
    if (slot.number < 1 ||
        bell == null ||
        !bell.valid ||
        (bell.breakStart == null) != (bell.breakEnd == null) ||
        minute < bell.start ||
        minute >= bell.end ||
        (bell.hasBreak &&
            minute >= bell.breakStart! &&
            minute < bell.breakEnd!)) {
      continue;
    }
    if (current != null) return null;
    current = slot;
  }
  if (current == null) return null;
  // Subgroups that share a subject do not make the prefilled field ambiguous.
  final subjects = current.subjects;
  return (!requireSingleSubject || subjects.length == 1) &&
          subjects.isNotEmpty &&
          subjects.every((s) => s.trim().isNotEmpty)
      ? current
      : null;
}
