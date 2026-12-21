import '../core/dates.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'bells.dart';
import 'forecast.dart';
import 'limits.dart';

// Строки карточки: заголовок, показатель, подпись, затем подробности.
// В общий контейнер не попадают идентификаторы, преподаватели и весь журнал.
typedef WidgetCards = Map<String, List<String>>;

String _short(String s) => String.fromCharCodes(
  s.replaceAll(RegExp(r'\s+'), ' ').trim().runes.take(64),
);
String _name(LessonSlot slot) =>
    _short(slot.entries.map((e) => e.subject).toSet().join(' / '));
String _room(LessonSlot slot, bool show) => show
    ? _short(
        slot.entries
            .map((e) => e.room)
            .where((r) => r.isNotEmpty)
            .toSet()
            .join(' / '),
      )
    : '';

WidgetCards _summary(AppStore store, DateTime day, List<Task> open, DateTime study) {
  final tomorrow = addDays(day, 1);
  final tomorrowTasks = open.where((task) => sameDay(task.due, tomorrow));
  final due = tomorrowTasks.length;
  final overdue = open.where((task) => dateOnly(task.due).isBefore(day));
  final late = overdue.length;
  final todayTasks = open.where((task) => sameDay(task.due, day));
  Iterable<String> details(Iterable<Task> tasks) sync* {
    if (!store.widgetPrivate) return;
    for (final task in tasks.take(7)) {
      yield '${two(task.due.day)}.${two(task.due.month)}  ${_short(task.text)}';
    }
  }

  final totals = store.widgetMore && !store.widgetPrivate;
  final cards = <String, List<String>>{
    'tasks': [
      'Задания',
      '${open.length}',
      open.isEmpty ? (store.tasks.isEmpty ? 'Нет заданий' : 'Всё сделано') : late > 0 ? 'Просрочено: $late' :
          todayTasks.isNotEmpty ? 'Сегодня: ${todayTasks.length}' :
          due > 0 ? 'На завтра: $due' : 'Ближайший срок: ${shortDate(open.first.due)}',
      if (totals) ...[
        'На сегодня · ${todayTasks.length}',
        if (late > 0) 'На завтра · $due',
        'Позже · ${open.length - late - due - todayTasks.length}',
      ],
      ...details(open),
    ],
    'overdue': [
      'Просрочено',
      '$late',
      late == 0 ? 'Всё в срок' : 'Проверьте задания',
      if (totals && late > 0) 'Старейшее · ${shortDate(overdue.first.due)}',
      ...details(overdue),
    ],
    'dueTomorrow': [
      'Сдать завтра',
      '$due',
      shortDate(tomorrow),
      if (totals) 'На сегодня · ${todayTasks.length}',
      if (totals && late > 0) 'Просрочено · $late',
      ...details(tomorrowTasks),
    ],
    'deadline': [
      'Сдать сегодня',
      '${todayTasks.length}',
      'На завтра: $due',
      if (totals) 'Всего открыто · ${open.length}',
      if (totals && late > 0) 'Просрочено · $late',
      ...details(todayTasks),
    ],
  };
  if (!store.widgetPrivate) {
    for (final key in [
      'grades',
      'limits',
      'goal',
      'note',
      'recent',
      'calendar',
    ]) {
      cards[key] = ['Скрыто', '•••', 'Настройки → Виджеты'];
    }
    return cards;
  }
  final hours = monthUnexcusedHours(store.absences, day);
  final semester = semesterUnexcusedHours(
    store.absences,
    store.semesterOn(day),
  );
  cards['limits'] = [
    'Пропуски · месяц',
    '$hours ч',
    'из $kMonthLimit ч',
    'Семестр: $semester из $kSemesterLimit ч',
  ];
  final byDay = <int, int>{};
  for (final a in store.absences) {
    if (a.date.month == day.month && a.date.year == day.year && !a.excused) {
      byDay[a.date.day] = (byDay[a.date.day] ?? 0) + a.hours;
    }
  }
  cards['calendar'] = [
    'Дней с пропусками',
    '${byDay.length}',
    'За месяц: $hours ч',
    for (final d in (byDay.keys.toList()..sort()).reversed.take(5))
      '${two(d)}.${two(day.month)}  ·  ${byDay[d]} ч',
  ];
  final notes = store.marksOn(study);
  cards['note'] = [
    'Пометки на сегодня',
    '${notes.length}',
    if (notes.isEmpty) 'Нет пометок',
    for (final m in notes.take(5))
      '${m.lesson == 0 ? 'Весь день' : m.lesson} · ${_short(m.label)}',
  ];
  return cards;
}

// The same marks and forecast appear throughout the timeline. Compute them
// once, with the journal's id tie-breaker for grades on the same day.
WidgetCards _grades(AppStore store) {
  if (!store.widgetPrivate) return {};
  final cards = <String, List<String>>{};
  final grades = store.grades;
  final average = grades.isEmpty
      ? null
      : grades.fold<int>(0, (total, grade) => total + grade.value) /
            grades.length;
  final recent = [...store.grades]
    ..sort((a, b) {
      final date = b.date.compareTo(a.date);
      return date != 0 ? date : compareGradeIds(b.id, a.id);
    });
  final entries = [
    for (final g in recent.take(5)) '${g.value}  ·  ${_short(g.subject)}',
  ];
  cards['grades'] = [
    'Средний балл',
    average == null ? 'Нет отметок' : fmtAvg(average),
    'Отметок: ${recent.length}',
    ...entries,
  ];
  cards['recent'] = [
    'Последняя отметка',
    recent.isEmpty ? 'Нет отметок' : '${recent.first.value}',
    recent.isEmpty ? 'Добавьте отметку' : _short(recent.first.subject),
    ...entries.skip(1),
  ];
  final goals = store.settings.goals.entries;
  cards['goal'] = goals.isEmpty
      ? ['Цель', 'Не задана', 'Выберите цель в отметках']
      : [
          _short(goals.first.key),
          '→ ${goals.first.value}',
          for (final g in goals.take(4))
            '${g.key == goals.first.key ? '' : '${_short(g.key)} · '}${forecastText(Forecast.to(store.gradesOf(g.key).map((v) => v.value).toList(), g.value), g.value)}',
        ];
  return cards;
}

List<Map<String, Object>> widgetTimeline(AppStore store, DateTime now) {
  final frames = <Map<String, Object>>[];
  final open = store.openTasks;
  final grades = _grades(store);
  for (var d = 0; d < 4; d++) {
    final day = addDays(studyDay(now), d);
    final tomorrow = addDays(day, 1);
    List<LessonSlot> slots(DateTime date) =>
        [...?store.cachedSchedule(store.settings.group, date)?.slots]
          ..sort((a, b) => a.number.compareTo(b.number));
    final lessons = slots(day);
    final nextDay = slots(tomorrow);
    final base = {...grades};
    // Сроки и личные записи переключаются в полночь устройства, даже
    // когда это происходит в середине учебного дня.
    final startOfDay = minskInstant(day, 0);
    final nextLocal = addDays(startOfDay, 1);
    final boundary = nextLocal.difference(startOfDay).inMinutes;
    final personal = _summary(store, dateOnly(startOfDay), open, day);
    final later = boundary < 1440 ? _summary(store, nextLocal, open, day) : personal;
    String start(DateTime date, LessonSlot s) {
      final bell = store.bellFor(date, s.number);
      return bell == null || !bell.valid ? '№ ${s.number}' : fmtMin(bell.start);
    }

    String room(LessonSlot s) => _room(s, store.widgetRooms);
    String label(DateTime date, LessonSlot s) {
      final number = '№ ${s.number}';
      if (!store.widgetTimes) return number;
      final bell = store.bellFor(date, s.number);
      if (bell == null || !bell.valid) return number;
      final time = fmtMin(bell.start);
      return store.widgetMore ? '$time–${fmtMin(bell.end)}' : time;
    }

    String row(DateTime date, LessonSlot s) => [
      label(date, s),
      _name(s),
      room(s),
    ].where((s) => s.isNotEmpty).join(' · ');
    String empty(DateTime date) {
      if (!store.hasGroup) return 'Выберите группу';
      if (store.cachedSchedule(store.settings.group, date) != null) {
        return 'Пар нет';
      }
      return store.missingPublication(store.settings.group, date) == null
          ? 'Нет данных'
          : 'Не опубликовано';
    }

    base['tomorrow'] = [
      'Завтра',
      nextDay.isEmpty ? empty(tomorrow) : start(tomorrow, nextDay.first),
      if (nextDay.isEmpty) shortDate(tomorrow),
      for (final s in nextDay) row(tomorrow, s),
    ];
    base['first'] = [
      'Первая пара',
      lessons.isEmpty ? empty(day) : start(day, lessons.first),
      if (lessons.isEmpty)
        shortDate(day)
      else
        [
          _name(lessons.first),
          room(lessons.first),
        ].where((s) => s.isNotEmpty).join(' · '),
      if (store.widgetMore)
        for (final s in lessons.skip(1)) row(day, s),
    ];
    final verifiedAt = <String, int>{
      for (final pair in {'day': day, 'tomorrow': tomorrow}.entries)
        if (store.cachedSchedule(store.settings.group, pair.value) case final schedule?)
          pair.key: schedule.fetchedAt.millisecondsSinceEpoch,
    };
    final times = {0, if (boundary > 0 && boundary < 1440) boundary};
    final bells = store.bellProfileFor(day);
    for (final s in lessons) {
      final b = bells[s.number];
      if (b == null || !b.valid) continue;
      times.addAll([
        b.start,
        b.end,
        if (b.hasBreak) ...[b.breakStart!, b.breakEnd!],
      ]);
    }
    final missing = lessons.any((s) => bells[s.number]?.valid != true) ||
        Iterable.generate(lessons.length).skip(1).any((i) =>
            bells[lessons[i-1].number]!.end > bells[lessons[i].number]!.start);
    final numbers = lessons.map((s) => s.number).toList();
    for (final minute in (times.toList()..sort())) {
      // Полночь принадлежит следующему дню, включая звонок в 24:00.
      if (minute >= 1440) continue;
      final date = minskInstant(day, minute);
      final cards = {...base, ...(minute < boundary ? personal : later)};
      final remaining = lessons.where((s) {
        final b = bells[s.number];
        return b != null && b.valid && b.end > minute;
      }).toList();
      final first = remaining.firstOrNull;
      final bell = first == null ? null : bells[first.number];
      final split =
          bell != null &&
          bell.hasBreak &&
          minute >= bell.breakStart! &&
          minute < bell.breakEnd!;
      final live = !missing && bell != null && minute >= bell.start && !split;
      final next = remaining.skip(live ? 1 : 0).firstOrNull;
      final rest = lessons.isEmpty
          ? empty(day)
          : lessons.any((s) => bells[s.number]?.valid != true)
          ? 'Проверьте звонки'
          : 'Пары окончены';
      int until = 0;
      if (!missing && first != null && bell != null) {
        final clock = dayClock(bells, numbers, minute);
        final countdown = dayCountdown(
          bells,
          clock,
          minute,
          hasNext: numbers.any((n) => n > (clock.pair ?? 0)),
        );
        final end = minute + countdown.left;
        final context = [
          [_name(first), room(first)].where((s) => s.isNotEmpty).join(' · '),
          for (final s in remaining.skip(1).take(store.widgetMore ? 6 : 1))
            row(day, s),
        ];
        cards['countdown'] = [
          countdown.reason,
          fmtMin(end),
          'Пара № ${first.number} · ${fmtMin(end)}',
          ...context,
        ];
        until = minskInstant(day, end).millisecondsSinceEpoch;
        final label = live
            ? _name(first)
            : split || first != lessons.first
            ? 'Перемена'
            : 'До первой пары';
        cards['now'] = [
          label,
          fmtMin(end),
          [
            if (!live) _name(first),
            if (room(first).isNotEmpty) 'каб. ${room(first)}',
            if (live) 'до ${fmtMin(end)}',
          ].join(' · '),
          for (final s in remaining.skip(1)) row(day, s),
        ];
        cards['bell'] = [
          live ? 'До звонка' : 'До начала',
          fmtMin(end),
          'Пара № ${first.number}',
          ...context,
        ];
      } else {
        cards['now'] = [
          rest,
          shortDate(day),
          nextDay.isEmpty
              ? 'Расписание'
              : 'Завтра в ${start(tomorrow, nextDay.first)}',
        ];
        final idle = [
          rest,
          nextDay.isEmpty ? shortDate(day) : start(tomorrow, nextDay.first),
          if (nextDay.isNotEmpty)
            'Завтра · первая пара'
          else if (lessons.isNotEmpty)
            pairsText(lessons.length)
          else
            shortDate(day),
          if (store.widgetMore)
            for (final s in nextDay) row(tomorrow, s),
        ];
        cards['countdown'] = idle;
        cards['bell'] = idle;
      }
      cards['next'] = next == null
          ? ['Дальше', first == null ? rest : 'Последняя пара', shortDate(day)]
          : [
              'Дальше · ${start(day, next)}',
              room(next).isEmpty ? start(day, next) : room(next),
              _name(next),
              if (store.widgetMore)
                for (final s in remaining.skipWhile((s) => s != next).skip(1))
                  row(day, s),
            ];
      cards['day'] = [
        'Сегодня',
        lessons.isEmpty && store.cachedSchedule(store.settings.group, day) == null
            ? rest
            : '${lessons.length}',
        if (lessons.isEmpty) rest,
        for (final s in lessons)
          '${store.widgetHighlight && live && s == first ? '▸ ' : ''}${row(day, s)}',
      ];
      cards['remaining'] = [
        'Осталось пар',
        missing || lessons.isEmpty ? rest : '${remaining.length}',
        missing
            ? 'Проверьте звонки'
            : first == null
            ? rest
            : 'Всего: ${lessons.length}',
        if (!missing)
          for (final s in remaining)
            '${store.widgetHighlight && live && s == first ? '▸ ' : ''}${row(day, s)}',
      ];
      cards['finish'] = [
        'Конец занятий',
        lessons.isEmpty || bells[lessons.last.number]?.valid != true
            ? rest
            : fmtMin(bells[lessons.last.number]!.end),
        first == null ? rest : 'Осталось пар: ${remaining.length}',
        for (final s in remaining) row(day, s),
      ];
      if (missing) {
        const labels = {
          'now': 'Текущая пара', 'next': 'Следующая пара',
          'finish': 'Конец занятий', 'remaining': 'Осталось пар',
          'bell': 'До звонка', 'countdown': 'Отсчёт дня',
        };
        for (final entry in labels.entries) {
          cards[entry.key] = [entry.value, 'Нет звонков', 'Проверьте звонки'];
        }
      }
      for (final key in ['day', 'tomorrow', 'countdown']) {
        final target = key == 'tomorrow' ? tomorrow : day;
        final verified = store.cachedSchedule(store.settings.group, target);
        if (verified?.previousSlots != null) {
          cards[key] = [...cards[key]!];
          cards[key]![0] += ' · Изменения';
        }
      }
      frames.add({
        'at': date.millisecondsSinceEpoch,
        'until': until,
        'cards': cards,
        'verified': verifiedAt,
      });
    }
  }
  frames.add({
    'at': minskInstant(studyDay(now), 4 * 1440).millisecondsSinceEpoch,
    'until': 0,
    'cards': <String, List<String>>{},
  });
  return frames;
}
