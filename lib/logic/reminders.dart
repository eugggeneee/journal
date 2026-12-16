import '../core/dates.dart';
import '../data/store.dart';

typedef Reminder = ({
  int id,
  DateTime at,
  String title,
  String body,
  String route,
});

// 0–1439 — минута дня срока, 1440–2879 — минута накануне.
// Выбранная вручную дата хранится как абсолютный момент.
DateTime personalTime(int rule, DateTime day) => rule >= 2880
    ? DateTime.fromMillisecondsSinceEpoch(rule)
    : DateTime(day.year, day.month, day.day - (rule ~/ 1440), 0, rule % 1440);

DateTime afterQuiet(DateTime at) => at.hour >= 22 || at.hour < 7
    ? DateTime(at.year, at.month, at.day + (at.hour >= 22 ? 1 : 0), 7)
    : at;

int personalId(String key) {
  int hash = 0;
  for (final c in key.codeUnits) {
    hash = (hash * 31 + c) & 0x1fffffff;
  }
  return 100000000 + hash;
}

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

  void individual(String key, DateTime day, String title) {
    final rule = store.personal[key];
    if (rule == null || rule < 0 || rule > 8640000000000000) return;
    var at = personalTime(rule, day);
    if (store.quietHours && store.quietPersonal) at = afterQuiet(at);
    if (!at.isAfter(now)) return;
    int id = personalId(key);
    while (result.containsKey(id)) {
      id++;
    }
    result[id] = (
      id: id,
      at: at,
      title: title,
      body: 'Нажмите, чтобы открыть',
      route: key,
    );
  }

  for (final t in store.openTasks) {
    individual('task/${t.id}', t.due, 'Напоминание о задании');
  }
  for (final m in store.marks) {
    individual('mark/${m.id}', m.date, 'Пометка в Journal');
  }

  if (store.lessonAlerts || store.endAlerts || store.personal.isNotEmpty) {
    for (final schedule in store.schedulesFor(store.settings.group)) {
      final day = schedule.date;
      if (dayDiff(day, minskClock(now)) < 0 ||
          dayDiff(day, minskClock(now)) > 6 ||
          schedule.slots.isEmpty)
        continue;
      final bells = store.bellProfileFor(day);
      final slots = schedule.slots.where((s) => s.entries.isNotEmpty).toList()
        ..sort((a, b) => a.number.compareTo(b.number));
      if (slots.isEmpty) continue;
      final last = bells[slots.last.number];
      if (store.endAlerts && last != null && last.valid) {
        add(
          day,
          91,
          minskInstant(day, last.end),
          'Пары окончены',
          'Сегодня в расписании ${pairsText(slots.length)}',
          ymd(day),
        );
      }
      for (final slot in slots) {
        final selected = store
            .personal['pair/${store.settings.group}/${ymd(day)}/${slot.number}'];
        if (selected == null &&
            (!store.lessonAlerts || (store.firstOnly && slot != slots.first)))
          continue;
        final bell = bells[slot.number];
        if (bell == null || !bell.valid) continue;
        final start = minskInstant(day, bell.start);
        final names = slot.entries
            .map(
              (e) => [e.subject, e.room].where((s) => s.isNotEmpty).join(' · '),
            )
            .toSet()
            .join(' / ');
        add(
          day,
          slot.number,
          start.subtract(Duration(minutes: selected ?? store.alertLead)),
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
  final sorted = result.values.where((r) => !store.skipped(r.id, r.at)).toList()
    ..sort((a, b) {
      final byTime = a.at.compareTo(b.at);
      return byTime == 0 ? a.id.compareTo(b.id) : byTime;
    });
  // iOS хранит до 64 запросов. Оставляем запас для системной очереди.
  return sorted.take(60).toList();
}
