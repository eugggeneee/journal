import '../../data/models.dart';

/// Shared structural proof for a published timetable. Empty is a valid
/// confirmed publication; duplicate/out-of-range slots or blank subjects are
/// malformed. Caller-specific group/date identity and bell timing checks
/// remain separate so presentation, navigation and widget privacy retain their
/// original contracts.
bool validScheduleSlots(Iterable<LessonSlot> slots) {
  final seen = <int>{};
  for (final slot in slots) {
    if (slot.number < 1 ||
        slot.number > kMaxPairs ||
        !seen.add(slot.number) ||
        slot.entries.isEmpty ||
        slot.entries.any((entry) => entry.subject.trim().isEmpty)) {
      return false;
    }
  }
  return true;
}
