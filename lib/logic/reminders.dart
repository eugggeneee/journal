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

// Отрицательные значения — минуты до подтверждённой пары этой группы.
DateTime? markTime(AppStore store, DateTime day, int lesson, int rule) {
  if (rule >= 0) return personalTime(rule, day);
  if (lesson < 1 || !const {-15, -30, -60}.contains(rule)) return null;
  final slots = store.cachedSchedule(store.settings.group, day)?.slots;
  final bell = store.bellFor(day, lesson);
  if (slots == null ||
      bell == null ||
      !bell.valid ||
      slots.where((s) => s.number == lesson && s.entries.isNotEmpty).length !=
          1)
    return null;
  return minskInstant(day, bell.start + rule);
}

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
  // Резервируем номера до фильтрации выполненных записей и выключенных
  // категорий. Это номера транспорта, а не идентификаторы отмены.
  final legacyPersonal = store.hasLegacyAlertSkips
      ? <int, ({DateTime at, String route})>{}
      : null;
  final personalIds = <String, int>{};
  final reserved = <int>{};
  final keys =
      store.personal.keys
          .where((key) => key.startsWith('task/') || key.startsWith('mark/'))
          .toList()
        ..sort();
  for (final key in keys) {
    var id = personalId(key);
    while (!reserved.add(id)) {
      id++;
    }
    personalIds[key] = id;
  }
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
    // В прежней очереди этот запрос заменял личный при совпадении номера.
    legacyPersonal?.remove(id);
    result[id] = (id: id, at: at, title: title, body: body, route: route);
  }

  void individual(String key, DateTime day, String title, {int lesson = 0}) {
    final rule = store.personal[key];
    if (rule == null || rule > 8640000000000000) return;
    var at = markTime(store, day, lesson, rule);
    if (at == null) return;
    if (store.quietHours && store.quietPersonal) at = afterQuiet(at);
    if (!at.isAfter(now)) return;
    // Точный порядок предыдущей версии: только активные openTasks по сроку
    // и идентификатору, после них пометки в порядке хранения.
    if (legacyPersonal != null) {
      var legacyId = personalId(key);
      while (legacyPersonal.containsKey(legacyId)) {
        legacyId++;
      }
      legacyPersonal[legacyId] = (at: at, route: key);
    }
    final id = personalIds[key]!;
    result[id] = (
      id: id,
      at: at,
      title: title,
      body: 'Нажмите, чтобы открыть',
      route: key,
    );
  }

  if (store.personalTasks)
    for (final t in store.openTasks) {
      individual('task/${t.id}', t.due, 'Напоминание о задании');
    }
  if (store.personalMarks)
    for (final m in store.marks) {
      individual('mark/${m.id}', m.date, 'Пометка в Journal', lesson: m.lesson);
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
  if (store.taskAlerts || store.digestAlerts) {
    final counts = <DateTime, int>{};
    for (final task in store.tasks) {
      if (!task.done && dayDiff(task.due, now) >= 0) {
        counts.update(dateOnly(task.due), (n) => n + 1, ifAbsent: () => 1);
      }
    }
    // Сводка заменяет вечерний счётчик на ту же дату.
    if (store.digestAlerts) {
      for (int i = 1; i <= 4; i++) {
        final day = addDays(now, i);
        final slots =
            [...?store.cachedSchedule(store.settings.group, day)?.slots]
              ..removeWhere((s) => s.entries.isEmpty)
              ..sort((a, b) => a.number.compareTo(b.number));
        final bell = slots.isEmpty
            ? null
            : store.bellFor(day, slots.first.number);
        final first = slots.isEmpty
            ? 'Расписание пока не подтверждено'
            : bell == null || !bell.valid
            ? 'Первая пара № ${slots.first.number}'
            : 'Первая пара в ${fmtMin(bell.start)} по Минску';
        add(
          day,
          0,
          DateTime(day.year, day.month, day.day - 1, store.alertHour),
          'Завтра · ${shortDate(day)}',
          '$first. Заданий на завтра: ${counts[day] ?? 0}',
          ymd(day),
        );
      }
    }
    if (store.taskAlerts)
      for (final MapEntry(key: day, value: count) in counts.entries) {
        if (!store.digestAlerts || dayDiff(day, now) > 4)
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
  if (legacyPersonal != null) {
    store.migrateLegacyPersonalAlertSkips(legacyPersonal);
  }
  final sorted =
      result.values
          .where((r) => !store.skipped(r.id, r.at, route: r.route))
          .toList()
        ..sort((a, b) {
          final byTime = a.at.compareTo(b.at);
          return byTime == 0 ? a.id.compareTo(b.id) : byTime;
        });
  // iOS хранит до 64 запросов. Оставляем запас для системной очереди.
  return sorted.take(60).toList();
}
