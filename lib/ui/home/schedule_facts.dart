import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/bells.dart';
import '../../logic/schedule/schedule_service.dart';

/// A phone-side estimate must not imply the timing of an unconfigured lesson.
/// The current pair itself is certain when its own verified bell covers now.
DayClock homeDayClock(BellProfile profile, List<int> numbers, int minute) {
  final raw = dayClock(profile, numbers, minute);
  final missing = numbers.where((n) => profile[n] == null);
  if (missing.isEmpty) return raw;
  return switch (raw.phase) {
    DayPhase.before when missing.any((n) => n < raw.next!) => const DayClock(
      DayPhase.none,
    ),
    DayPhase.gap when missing.any((n) => n > raw.pair! && n < raw.next!) =>
      const DayClock(DayPhase.none),
    DayPhase.after => const DayClock(DayPhase.none),
    _ => raw,
  };
}

/// A successful *published* empty list is a confirmed no-lessons day. A
/// malformed or unrelated payload is not evidence that the student is free.
DayState? homeScheduleFacts(DayState? state, DateTime date, String group) {
  if (state?.status != DayStatus.ok) return state;
  final schedule = state!.schedule;
  final seen = <int>{};
  if (schedule == null ||
      schedule.group != group ||
      !sameDay(date, schedule.date) ||
      schedule.slots.any(
        (slot) =>
            slot.number < 1 ||
            slot.number > kMaxPairs ||
            !seen.add(slot.number) ||
            slot.entries.isEmpty ||
            slot.entries.any((e) => e.subject.trim().isEmpty),
      )) {
    return const DayState(
      DayStatus.error,
      note: 'Не удалось подтвердить пары на сегодня.',
    );
  }
  if (schedule.slots.isNotEmpty) return state;
  return DayState(
    DayStatus.dayOff,
    schedule: schedule,
    fromCache: state.fromCache,
    note: state.note,
    showNote: state.note != null,
  );
}
