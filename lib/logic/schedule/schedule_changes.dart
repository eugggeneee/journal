import '../../core/dates.dart';
import '../../data/models.dart';

/// Change at a specific pair number. A move between numbers is represented as
/// removal and addition, without guessing whether two same-named pairs match.
typedef LessonChange = ({int number, LessonSlot? before, LessonSlot? after});

String _normalize(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

Set<(String, String, String)> _entries(LessonSlot slot) => {
  for (final entry in slot.entries)
    (
      _normalize(entry.subject),
      _normalize(entry.room),
      _normalize(entry.teacher),
    ),
};

/// Presentation order of subgroup rows is not a schedule change. Compare the
/// complete entries together so swapped teachers/rooms do not disappear.
List<LessonChange> compareScheduleSlots(
  List<LessonSlot> before,
  List<LessonSlot> after,
) {
  final oldSlots = {for (final slot in before) slot.number: slot};
  final newSlots = {for (final slot in after) slot.number: slot};
  final numbers = {...oldSlots.keys, ...newSlots.keys}.toList()..sort();
  return [
    for (final number in numbers)
      if (!_equivalent(oldSlots[number], newSlots[number]))
        (number: number, before: oldSlots[number], after: newSlots[number]),
  ];
}

bool _equivalent(LessonSlot? before, LessonSlot? after) {
  if (before == null || after == null) return before == after;
  final a = _entries(before);
  final b = _entries(after);
  return a.length == b.length && a.containsAll(b);
}

/// A true first load establishes a baseline. Identical refreshes retain the
/// previous meaningful change, including the distinction between null and [].
DaySchedule recordVerifiedSchedule(DaySchedule current, DaySchedule? cached) {
  if (cached == null ||
      cached.group != current.group ||
      !sameDay(cached.date, current.date)) {
    return current;
  }
  if (current.fetchedAt.isBefore(cached.fetchedAt)) return cached;
  final changed = compareScheduleSlots(cached.slots, current.slots).isNotEmpty;
  return current.withPreviousSlots(
    changed ? cached.slots : cached.previousSlots,
  );
}
