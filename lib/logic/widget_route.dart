import '../core/dates.dart';
import '../data/models.dart';
import 'schedule/current_lesson.dart';

/// Native bridges send the path after journal-study://open/, never a URI,
/// journal record, group, subject, or arbitrary navigation destination.
enum WidgetDestination {
  home,
  now,
  schedule,
  changes,
  week,
  tasks,
  grades,
  absences,
  actions,
  addGrade,
  addAbsence,
  addMark,
  addTask,
  checkToday,
  checkTomorrow,
}

typedef WidgetRoute = ({WidgetDestination destination, DateTime? day});

WidgetRoute? parseWidgetRoute(String value, DateTime instant) {
  if (value.isEmpty || value.length > 32) return null;
  final today = studyDay(instant);
  if (value.contains('/')) {
    final parts = value.split('/');
    if (parts.length != 2 || parts.last.length != 10) return null;
    final date = parseYmd(parts.last);
    if (date == null ||
        ymd(date) != parts.last ||
        date.isBefore(DateTime(2020)) ||
        date.isAfter(DateTime(2100))) {
      return null;
    }
    final destination = switch (parts.first) {
      'schedule' => WidgetDestination.schedule,
      'changes' => WidgetDestination.changes,
      'week' => WidgetDestination.week,
      _ => null,
    };
    return destination == null ? null : (destination: destination, day: date);
  }
  final target = switch (value) {
    'now' => WidgetDestination.now,
    'schedule' ||
    'next' ||
    'day' ||
    'finish' ||
    'first' ||
    'remaining' ||
    'note' ||
    'tomorrow' => WidgetDestination.schedule,
    'week' => WidgetDestination.week,
    'grades' || 'recent' || 'goal' => WidgetDestination.grades,
    'absences' || 'limits' || 'calendar' => WidgetDestination.absences,
    'tasks' ||
    'overdue' ||
    'dueTomorrow' ||
    'deadline' => WidgetDestination.tasks,
    'actions' => WidgetDestination.actions,
    'addGrade' => WidgetDestination.addGrade,
    'addAbsence' => WidgetDestination.addAbsence,
    'addMark' => WidgetDestination.addMark,
    'add' => WidgetDestination.addTask, // existing quick-task widget
    'checkToday' => WidgetDestination.checkToday,
    'checkTomorrow' => WidgetDestination.checkTomorrow,
    'bell' || 'countdown' => WidgetDestination.home,
    _ => null,
  };
  if (target == null) return null;
  final day = switch (target) {
    WidgetDestination.schedule when value == 'tomorrow' => addDays(today, 1),
    WidgetDestination.checkTomorrow => addDays(today, 1),
    WidgetDestination.checkToday ||
    WidgetDestination.schedule ||
    WidgetDestination.week => today,
    _ => null,
  };
  return (destination: target, day: day);
}

/// Widget clicks recompute the current lesson in the app, not from stale
/// rendered text. The same 20-minute verification window is used by ScheduleRepo.
LessonSlot? widgetActiveLesson({
  required DateTime instant,
  required String group,
  required DaySchedule? schedule,
  required BellProfile bells,
}) {
  if (schedule == null) return null;
  final age = instant.difference(schedule.fetchedAt);
  if (age.isNegative || age >= const Duration(minutes: 20)) return null;
  final nums = <int>{};
  int? previousEnd;
  // Same truth rule as the native projection: an incomplete or overlapping
  // day's bells are not a reliable basis for a one-tap record.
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
    if (s.number < 1 ||
        s.number > kMaxPairs ||
        !nums.add(s.number) ||
        s.entries.isEmpty ||
        s.entries.any((e) => e.subject.trim().isEmpty)) {
      return null;
    }
  }
  return currentLesson(
    now: minskClock(instant),
    group: group,
    schedule: schedule,
    bells: bells,
    requireSingleSubject: false,
  );
}
