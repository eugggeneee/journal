import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../limits.dart';
import '../schedule/day_rules.dart';
import '../schedule/schedule_changes.dart';

typedef WidgetSnapshot = Map<String, Object?>;

/// A bounded display projection for the operating system's widget renderer.
/// No backup, notes, group identifier, record ID, or individual marks leave the app.
WidgetSnapshot journalWidgetSnapshot(
  AppStore store,
  DateTime now, {
  required Map<String, Map<String, String>> colors,
}) {
  final configured = store.onboarded && store.hasGroup;
  final today = dateOnly(now);
  final weekStart = addDays(today, 1 - today.weekday);
  final tasks = configured ? store.openTasks : const <Task>[];
  final marks = configured ? store.grades : const <Grade>[];
  final absencesHours = configured
      ? monthUnexcusedHours(store.absences, now)
      : 0;
  // Do not display a prior month's allowance as if it were the current one.
  final monthBoundary = DateTime(now.year, now.month + 1);
  final freshnessEnd = now.add(const Duration(hours: 48));
  final validUntil = freshnessEnd.isBefore(monthBoundary)
      ? freshnessEnd
      : monthBoundary;
  return {
    'v': 1,
    'generatedAt': now.millisecondsSinceEpoch,
    'validUntil': validUntil.millisecondsSinceEpoch,
    'configured': configured,
    'themeMode': switch (store.settings.themeMode) {
      1 => 'light',
      2 => 'dark',
      _ => 'system',
    },
    'colors': colors,
    'days': [
      if (configured)
        for (var i = 0; i < 14; i++) _day(store, addDays(weekStart, i), now),
    ],
    'tasks': [
      for (final task in tasks.take(8))
        {
          'title': _oneLine(task.text, 80),
          'due': task.due.millisecondsSinceEpoch,
        },
    ],
    'counts': {
      'tasks': tasks.length,
      'grades': marks.length,
      'absencesHours': absencesHours,
    },
    'average': marks.isEmpty
        ? null
        : marks.fold<int>(0, (total, mark) => total + mark.value) /
              marks.length,
    'allowance': {
      'remaining': (kMonthLimit - absencesHours).clamp(0, kMonthLimit),
      'limit': kMonthLimit,
    },
  };
}

WidgetSnapshot _day(AppStore store, DateTime date, DateTime now) {
  final schedule = store.cachedSchedule(store.settings.group, date);
  final slots = schedule?.slots ?? const <LessonSlot>[];
  final previous = schedule?.previousSlots;
  final status = slots.isNotEmpty
      ? 'scheduled'
      : schedule != null ||
            defaultRestReason(date, hasSlots: false, now: now) != null
      ? 'empty'
      : 'unknown';
  final lessons = <WidgetSnapshot>[];
  for (final slot in slots) {
    final bell = store.bellFor(date, slot.number);
    if (bell == null || !bell.valid || slot.entries.isEmpty) continue;
    int instant(int minutes) => DateTime(
      date.year,
      date.month,
      date.day,
      minutes ~/ 60,
      minutes % 60,
    ).millisecondsSinceEpoch;
    // Do not choose the first subgroup's room and teacher for everyone.
    String labels(String Function(LessonEntry) read, int max) => _oneLine(
      slot.entries
          .map(read)
          .map((text) => text.trim())
          .where((t) => t.isNotEmpty)
          .toSet()
          .join(' / '),
      max,
    );
    lessons.add({
      'number': slot.number,
      'start': instant(bell.start),
      'end': instant(bell.end),
      'subject': labels((entry) => entry.subject, 84),
      'room': labels((entry) => entry.room, 32),
      'teacher': labels((entry) => entry.teacher, 56),
      if (bell.hasBreak) 'breakStart': instant(bell.breakStart!),
      if (bell.hasBreak) 'breakEnd': instant(bell.breakEnd!),
    });
  }
  lessons.sort((a, b) => (a['start'] as int).compareTo(b['start'] as int));
  return {
    'date': ymd(date),
    'status': status,
    'lessons': lessons.take(kMaxPairs).toList(),
    'changes': previous == null
        ? 0
        : compareScheduleSlots(previous, slots).length,
  };
}

/// The native teacher tile displays the first current/upcoming cached lesson.
({DateTime date, String teacher})? journalWidgetTeacher(
  AppStore store,
  DateTime now,
) {
  final today = dateOnly(now);
  for (var i = 0; i < 14; i++) {
    final date = addDays(today, i);
    final schedule = store.cachedSchedule(store.settings.group, date);
    if (schedule == null) continue;
    final slots =
        schedule.slots.where((slot) {
          final bell = store.bellFor(date, slot.number);
          if (bell == null || !bell.valid || slot.entries.isEmpty) return false;
          final end = DateTime(
            date.year,
            date.month,
            date.day,
            bell.end ~/ 60,
            bell.end % 60,
          );
          return end.isAfter(now);
        }).toList()..sort(
          (a, b) => store
              .bellFor(date, a.number)!
              .start
              .compareTo(store.bellFor(date, b.number)!.start),
        );
    if (slots.isEmpty) continue;
    final teachers = slots.first.entries
        .map((entry) => entry.teacher.trim())
        .toSet();
    return teachers.length == 1 && teachers.single.isNotEmpty
        ? (date: date, teacher: teachers.single)
        : null;
  }
  return null;
}

String _oneLine(String text, int limit) {
  // Cap the work even for a long imported task. Strip directional overrides
  // and formatting controls from user data before handing it to native labels.
  final head = String.fromCharCodes(text.runes.take(limit * 4));
  final cleaned = head
      .replaceAll(RegExp(r'[\u202a-\u202e\u2066-\u2069]'), '')
      .replaceAll(RegExp(r'[\s\u0000-\u001f\u007f]+'), ' ')
      .trim();
  final runes = cleaned.runes.take(limit + 1).toList();
  return runes.length <= limit
      ? cleaned
      : '${String.fromCharCodes(runes.take(limit - 1))}…';
}
