import '../core/dates.dart';
import '../data/store.dart';

typedef Reminder = ({
  int id,
  DateTime at,
  String title,
  String body,
  String route,
});

/// Резервируем номера 1–7 под пары, 0 и 90 под вечер и утро, 91 под конец занятий.
/// Идентификатор не зависит от порядка загрузки и текста уведомления.
List<Reminder> reminders(AppStore store, DateTime now) {
  if (!store.onboarded || !store.hasGroup) return [];
  final result = <int, Reminder>{};
  void add(
    DateTime day,
    int slot,
    DateTime at,
    String title,
    String body,
    String route,
  ) {
    if (!at.isAfter(now)) return;
    final id = dayDiff(day, DateTime(1970)) * 100 + slot;
    result[id] = (id: id, at: at, title: title, body: body, route: route);
  }

  if (store.lessonAlerts || store.endAlerts) {
    for (final schedule in store.schedulesFor(store.settings.group)) {
      final day = schedule.date;
      if (dayDiff(day, now) < 0 || schedule.slots.isEmpty) continue;
      final bells = store.bellProfileFor(day);
      final slots = schedule.slots.where((s) => s.entries.isNotEmpty).toList()
        ..sort((a, b) => a.number.compareTo(b.number));
      if (slots.isEmpty) continue;
      final last = bells[slots.last.number];
      if (store.endAlerts && last != null && last.valid) {
        add(
          day,
          91,
          DateTime(day.year, day.month, day.day, 0, last.end),
          'Пары окончены',
          'Сегодня в расписании ${pairsText(slots.length)}',
          ymd(day),
        );
      }
      if (!store.lessonAlerts) continue;
      for (final slot in store.firstOnly ? slots.take(1) : slots) {
        final bell = bells[slot.number];
        if (bell == null || !bell.valid) continue;
        final start = DateTime(day.year, day.month, day.day, 0, bell.start);
        final names = slot.entries
            .map(
              (e) => [e.subject, e.room].where((s) => s.isNotEmpty).join(' · '),
            )
            .toSet()
            .join(' / ');
        add(
          day,
          slot.number,
          start.subtract(Duration(minutes: store.alertLead)),
          '${slot.number}-я пара в ${fmtMin(bell.start)}',
          store.alertDetails
              ? String.fromCharCodes(names.runes.take(150))
              : 'Откройте расписание, чтобы посмотреть кабинет',
          ymd(day),
        );
      }
    }
  }
  if (store.taskAlerts) {
    final counts = <DateTime, int>{};
    for (final task in store.tasks) {
      if (!task.done && dayDiff(task.due, now) >= 0) {
        counts.update(dateOnly(task.due), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    for (final MapEntry(key: day, value: count) in counts.entries) {
      add(
        day,
        0,
        DateTime(day.year, day.month, day.day - 1, store.alertHour),
        'Задания на ${shortDate(day)}',
        'Осталось выполнить: $count',
        'tasks',
      );
      if (store.morningAlerts) {
        add(
          day,
          90,
          DateTime(day.year, day.month, day.day, store.morningHour),
          'Сдать сегодня',
          'Осталось выполнить: $count',
          'tasks',
        );
      }
    }
  }
  final sorted = result.values.toList()
    ..sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime == 0 ? a.id.compareTo(b.id) : byTime;
    });
  // iOS хранит до 64 запросов. Оставляем запас для системной очереди.
  return sorted.take(60).toList();
}
