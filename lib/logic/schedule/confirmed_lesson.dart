import '../../core/dates.dart';
import '../../data/models.dart';
import 'current_lesson.dart';
import 'schedule_validation.dart';

LessonSlot? confirmedLesson({
  required DateTime instant,
  required String group,
  required DaySchedule? schedule,
  required BellProfile bells,
}) {
  if (schedule == null) return null;
  final age = instant.difference(schedule.fetchedAt);
  if (age.isNegative || age >= const Duration(minutes: 20)) return null;
  if (!validScheduleSlots(schedule.slots)) return null;
  int? previousEnd;
  // Same truth rule as the native tracking window: an incomplete or overlapping
  // day's bells are not a reliable basis for a tracking request.
  final ordered = [...schedule.slots]
    ..sort((a, b) => a.number.compareTo(b.number));
  for (final s in ordered) {
    final b = bells[s.number];
    if (b == null ||
        !b.valid ||
        (b.breakStart == null) != (b.breakEnd == null) ||
        (previousEnd != null && b.start < previousEnd))
      return null;
    previousEnd = b.end;
  }
  return currentLesson(
    now: minskClock(instant),
    group: group,
    schedule: schedule,
    bells: bells,
    requireSingleSubject: false,
  );
}

/// The numeric, anonymous scope of an explicitly tracked lesson. Both
/// the sync and the user's tap must agree on this exact window.
typedef TrackingWindow = ({
  int epoch,
  int number,
  int startMs,
  int segmentStartMs,
  int segmentEndMs,
  int endMs,
  int verifiedAtMs,
});

extension TrackingPayload on TrackingWindow {
  Map<String, int> toPayload() => {
    'epoch': epoch,
    'number': number,
    'startMs': startMs,
    'segmentStartMs': segmentStartMs,
    'segmentEndMs': segmentEndMs,
    'endMs': endMs,
    'verifiedAtMs': verifiedAtMs,
  };
}

TrackingWindow trackingWindow({
  required int epoch,
  required int number,
  required BellSlot bell,
  required DateTime instant,
  required DaySchedule verified,
}) {
  final day = verified.date;
  final afterBreak =
      bell.hasBreak && !instant.isBefore(minskInstant(day, bell.breakEnd!));
  int ms(int minute) => minskInstant(day, minute).millisecondsSinceEpoch;
  return (
    epoch: epoch,
    number: number,
    startMs: ms(bell.start),
    endMs: ms(bell.end),
    segmentStartMs: ms(afterBreak ? bell.breakEnd! : bell.start),
    segmentEndMs: ms(
      bell.hasBreak && !afterBreak ? bell.breakStart! : bell.end,
    ),
    verifiedAtMs: verified.fetchedAt.millisecondsSinceEpoch,
  );
}
