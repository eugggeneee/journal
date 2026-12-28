import '../core/dates.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'grade_balance.dart';
import 'limits.dart';
import 'schedule/day_rules.dart';
import 'schedule/progress_pauses.dart';
import 'schedule/schedule_changes.dart';
import 'schedule/schedule_service.dart';

/// Public platform-independent IDs. User-visible strings never identify a route.
enum JournalWidgetKind {
  now('Сейчас'),
  schedule('Расписание'),
  tasks('Задания'),
  grades('Отметки'),
  absences('Пропуски'),
  week('Неделя'),
  actions('Действия');

  const JournalWidgetKind(this.title);
  final String title;
}

enum JournalWidgetColor {
  dark,
  light,
  amoled,
  graphite,
  teal,
  rose,
  purple,
  system,
  tinted,
  clear,
  materialYou,
}

/// Instance-owned settings, not part of the student's portable journal.
class JournalWidgetOptions {
  const JournalWidgetOptions({
    this.color = JournalWidgetColor.dark,
    bool illustration = true,
    String? motif,
    this.rooms = true,
    this.showTimes = true,
    this.bottomStats = true,
    this.hidePersonal = false,
    this.countBreaks = true,
    this.tomorrowAfter = true,
    this.scheduleDay = 'today',
  }) : _motif = motif,
       _legacyIllustration = illustration;

  final JournalWidgetColor color;

  /// Native editors store this per instance. Original 01 is the default;
  /// an explicitly selected motif always overrides the old boolean.
  static const motifs = {
    '01',
    '02',
    '03',
    '04',
    '05',
    '06',
    '07',
    '08',
    '09',
    '10',
    'solid',
  };
  final String? _motif;
  final bool _legacyIllustration;
  String get motif => motifs.contains(_motif)
      ? _motif!
      : (_legacyIllustration ? '01' : 'solid');
  bool get illustration => motif != 'solid';
  final bool rooms,
      showTimes,
      bottomStats,
      hidePersonal,
      countBreaks,
      tomorrowAfter;

  /// Relative day or an exact calendar date selected by this instance.
  final String scheduleDay;

  factory JournalWidgetOptions.fromJson(Map<Object?, Object?> data) {
    final day = data['scheduleDay'];
    final candidate = data['motif'];
    final valid =
        day is String &&
        (day == 'today' ||
            day == 'tomorrow' ||
            (parseYmd(day) != null && ymd(parseYmd(day)!) == day));
    bool opt(String k, bool other) => data[k] is bool ? data[k] as bool : other;
    return JournalWidgetOptions(
      color:
          JournalWidgetColor.values
              .where((c) => c.name == data['color'])
              .firstOrNull ??
          JournalWidgetColor.dark,
      motif: candidate is String && motifs.contains(candidate)
          ? candidate
          : null,
      illustration: opt('illustration', true),
      rooms: opt('rooms', true),
      showTimes: opt('showTimes', true),
      bottomStats: opt('bottomStats', true),
      // A malformed explicit disclosure instruction fails closed.
      hidePersonal: opt('hidePersonal', data.containsKey('hidePersonal')),
      countBreaks: opt('countBreaks', true),
      tomorrowAfter: opt('tomorrowAfter', true),
      scheduleDay: valid ? day : 'today',
    );
  }
  Map<String, Object> toJson() => {
    'color': color.name,
    'motif': motif,
    'illustration': illustration,
    'rooms': rooms,
    'showTimes': showTimes,
    'bottomStats': bottomStats,
    'hidePersonal': hidePersonal,
    'countBreaks': countBreaks,
    'tomorrowAfter': tomorrowAfter,
    'scheduleDay': scheduleDay,
  };
}

typedef WidgetJson = Map<String, Object?>;

enum WidgetDayFact {
  scheduled,
  empty,
  possibleRest,
  notPublished,
  groupMissing,
  noGroup,
  unknown,
  offline,
  error,
  archiveUnavailable,
}

/// Explicit per-device gates are independent from instance display preferences.
/// An instance cannot widen a device's data-disclosure policy.
typedef WidgetDataPolicy = ({bool personal, bool rooms});

/// Never shorten a course name: the native host must wrap the original.
String _subject(String value) => value;

final _whitespace = RegExp(r'\s+');
String _short(String s, [int limit = 80]) => String.fromCharCodes(
  s.trim().replaceAll(_whitespace, ' ').runes.take(limit),
);

class JournalWidgetSnapshot {
  const JournalWidgetSnapshot._(this.home, this.lock);
  final WidgetJson home, lock;

  static const schema = 2;
  static const daysInProjection = 14;
  static const maxPreviewRows = 7;

  /// Build calendar facts once; project only the minimal fields allowed on
  /// each surface. No teacher names, record IDs, raw journal, note bodies or
  /// full backup is copied to either native store. No synthetic lesson data.
  factory JournalWidgetSnapshot.build(
    AppStore store,
    DateTime now, {
    required WidgetDataPolicy policy,
    DateTime? deviceDay,
    // Optional comparable Android VM monotonic timestamp; the model's study
    // dates remain wall-clock facts. Fixture/iOS callers need not supply it.
    int? publicationTickUs,
    Map<String, DayState> states = const {},
    Set<String> loading = const {},
  }) {
    final study = studyDay(now);
    final monday = addDays(study, 1 - study.weekday);
    final configured =
        !store.recoveryRequired && store.onboarded && store.hasGroup;
    final days = <String, WidgetJson>{}, safe = <String, WidgetJson>{};
    for (var index = 0; index < daysInProjection; index++) {
      final day = addDays(monday, index), id = ymd(day);
      final dayView = _day(
        store,
        now,
        day,
        configured: configured,
        state: states[id],
        rooms: policy.rooms,
      );
      if (configured && loading.contains(id)) dayView['loading'] = true;
      days[id] = dayView;
      safe[id] = _lockedDay(dayView);
    }
    final base = <String, Object>{
      'schema': schema,
      'epoch': store.widgetEpoch,
      if (publicationTickUs != null) 'publicationTickUs': publicationTickUs,
      'studyDate': ymd(study),
      'weekStart': ymd(monday),
      'validUntilMs': minskInstant(
        monday,
        daysInProjection * 1440,
      ).millisecondsSinceEpoch,
    };
    return JournalWidgetSnapshot._(
      {
        ...base,
        'scope': 'home',
        'days': days,
        'personalAllowed': configured && policy.personal,
        'roomsAllowed': configured && policy.rooms,
        if (configured && policy.personal)
          'personal': _personal(store, dateOnly(deviceDay ?? now.toLocal())),
      },
      {
        ...base,
        'scope': 'lock',
        'personalAllowed': false,
        'roomsAllowed': false,
        'days': safe,
      },
    );
  }

  static WidgetJson _day(
    AppStore store,
    DateTime now,
    DateTime day, {
    required bool configured,
    required DayState? state,
    required bool rooms,
  }) {
    final base = <String, Object?>{
      'startMs': minskInstant(day, 0).millisecondsSinceEpoch,
      'endMs': minskInstant(day, 1440).millisecondsSinceEpoch,
      'timingValid': false,
      'slots': <WidgetJson>[],
    };
    if (!configured) return {...base, 'status': WidgetDayFact.noGroup.name};
    final group = store.settings.group;
    final cache = store.cachedSchedule(group, day);
    final checked = store.missingPublication(group, day);
    final snapshot = state?.schedule ?? cache;
    if (snapshot != null) {
      final seen = <int>{};
      if (snapshot.group != group ||
          !sameDay(snapshot.date, day) ||
          snapshot.slots.any(
            (s) =>
                s.number < 1 ||
                s.number > kMaxPairs ||
                !seen.add(s.number) ||
                s.entries.isEmpty ||
                s.entries.any((e) => e.subject.trim().isEmpty),
          )) {
        return {...base, 'status': WidgetDayFact.error.name};
      }
      final sorted = [...snapshot.slots]
        ..sort((a, b) => a.number.compareTo(b.number));
      final deltas = snapshot.previousSlots == null
          ? const <LessonChange>[]
          : compareScheduleSlots(snapshot.previousSlots!, sorted);
      final changes = {for (final d in deltas) d.number: d};
      final bells = store.bellProfileFor(day);
      int? previousEnd;
      var valid = sorted.isNotEmpty;
      final rows = <WidgetJson>[];
      final gapTypes = <int, String>{};
      final timed = [
        for (final slot in sorted)
          if (bells[slot.number] case final b? when b.valid) (slot.number, b),
      ]..sort((a, b) => a.$2.start.compareTo(b.$2.start));
      (int, BellSlot)? prior;
      for (final v in timed) {
        if (prior != null) {
          final gap = progressGap(bells, prior.$2, prior.$1, v.$2);
          if (gap != null) gapTypes[v.$1] = gap.wire;
        }
        if (prior == null || v.$2.end > prior.$2.end) prior = v;
      }
      int ms(int m) => minskInstant(day, m).millisecondsSinceEpoch;
      for (final s in sorted) {
        final b = bells[s.number];
        final usable =
            b != null &&
            b.valid &&
            ((b.breakStart == null) == (b.breakEnd == null));
        if (!usable || (previousEnd != null && b.start < previousEnd))
          valid = false;
        if (usable) previousEnd = b.end;
        rows.add({
          'number': s.number,
          'entries': _entries(s, rooms),
          if (usable) ...{
            'startMs': ms(b.start),
            'endMs': ms(b.end),
            if (b.hasBreak && visibleInnerPause(s.number, b, timed)) ...{
              'breakStartMs': ms(b.breakStart!),
              'breakEndMs': ms(b.breakEnd!),
              'lunchInside': b.lunchInside,
            },
            if (bells.isLunchAfter(s.number)) 'lunchAfter': true,
          },
          if (gapTypes[s.number] case final gap?) 'gapBefore': gap,
          if (changes.containsKey(s.number)) 'changed': true,
        });
      }
      return {
        ...base,
        'status':
            (rows.isEmpty ? WidgetDayFact.empty : WidgetDayFact.scheduled).name,
        'verifiedAtMs': snapshot.fetchedAt.millisecondsSinceEpoch,
        'slots': rows,
        'timingValid': valid,
        if (state?.status == DayStatus.offline)
          'warning': 'offline'
        else if (snapshot.fetchedAt.isAfter(now) ||
            state?.status == DayStatus.error ||
            (state?.fromCache == true && state?.note != null))
          'warning': 'cached',
        if (deltas.isNotEmpty)
          'changes': [
            for (final delta in deltas)
              <String, Object?>{
                'number': delta.number,
                'type': delta.before == null
                    ? 'added'
                    : delta.after == null
                    ? 'removed'
                    : 'changed',
                if (delta.before case final prior?)
                  'before': _entries(prior, rooms),
              },
          ],
      };
    }
    // A provisional rest reason belongs to a verified missing publication,
    // not to a permanent day-off. Re-evaluate it at the current wall clock
    // (including midnight, deadline crossing and a manual rewind).
    final provisional =
        state?.status == DayStatus.dayOff && state?.reason != null;
    final reason =
        (provisional || state == null || state.status == DayStatus.notPublished)
        ? defaultRestReason(
            day,
            hasSlots: false,
            now: now,
            unpublished: checked != null || provisional,
          )
        : null;
    final past = dayDiff(day, studyDay(now)) < 0;
    final status = switch (state?.status) {
      DayStatus.dayOff when state?.reason == null => WidgetDayFact.empty,
      DayStatus.noGroup => WidgetDayFact.groupMissing,
      DayStatus.archiveUnavailable => WidgetDayFact.archiveUnavailable,
      DayStatus.error || DayStatus.ok => WidgetDayFact.error,
      DayStatus.offline => WidgetDayFact.offline,
      _ when reason != null => WidgetDayFact.possibleRest,
      DayStatus.notPublished =>
        past ? WidgetDayFact.archiveUnavailable : WidgetDayFact.notPublished,
      _ when provisional || checked != null =>
        past ? WidgetDayFact.archiveUnavailable : WidgetDayFact.notPublished,
      _ => WidgetDayFact.unknown,
    };
    return {
      ...base,
      'status': status.name,
      if (reason != null) 'reason': reason.name,
      if (checked != null) 'checkedAtMs': checked.millisecondsSinceEpoch,
    };
  }

  static List<WidgetJson> _entries(LessonSlot s, bool rooms) => [
    for (final e in s.entries)
      {
        'subject': _subject(e.subject),
        if (rooms && e.room.trim().isNotEmpty) 'room': _short(e.room, 40),
      },
  ];

  static WidgetJson _lockedDay(WidgetJson day) => {
    for (final k in [
      'status',
      'reason',
      'startMs',
      'endMs',
      'verifiedAtMs',
      'checkedAtMs',
      'warning',
      'timingValid',
      'loading',
    ])
      if (day.containsKey(k)) k: day[k],
    'slots': [
      for (final s in (day['slots'] as List<WidgetJson>))
        <String, Object?>{
          for (final k in [
            'number',
            'startMs',
            'endMs',
            'breakStartMs',
            'breakEndMs',
            'lunchInside',
            'lunchAfter',
            'gapBefore',
          ])
            if (s.containsKey(k)) k: s[k],
        },
    ],
  };

  static WidgetJson _personal(AppStore store, DateTime personalDay) {
    final open = store.openTasks;
    final due = <String, int>{};
    var overdue = 0, later = 0;
    for (final task in open) {
      final delta = dayDiff(task.due, personalDay);
      if (delta < 0) {
        overdue++;
        continue;
      }
      if (delta >= daysInProjection) {
        later++;
        continue;
      }
      final date = ymd(task.due);
      due[date] = (due[date] ?? 0) + 1;
    }
    final recent = <Grade>[];
    int compare(Grade a, Grade b) {
      final d = b.date.compareTo(a.date);
      return d == 0 ? compareGradeIds(b.id, a.id) : d;
    }

    for (final g in store.grades) {
      final idx = recent.indexWhere((v) => compare(g, v) < 0);
      if (idx >= 0)
        recent.insert(idx, g);
      else if (recent.length < maxPreviewRows)
        recent.add(g);
      if (recent.length > maxPreviewRows) recent.removeLast();
    }
    final avg = GradeBalance.of(store.grades).average;
    final previous = recent.isEmpty
        ? null
        : GradeBalance.of(
            store.grades.where((g) => !identical(g, recent.first)),
          ).average;
    final relevant = {
      for (final g in recent)
        if (store.settings.goals.containsKey(g.subject)) g.subject,
    };
    final goalGrades = {for (final sub in relevant) sub: <Grade>[]};
    if (relevant.isNotEmpty) {
      for (final g in store.grades) {
        goalGrades[g.subject]?.add(g);
      }
    }
    final absences = <Absence>[];
    for (final a in store.absences) {
      final idx = absences.indexWhere((v) {
        final d = a.date.compareTo(v.date);
        return d > 0 ||
            (d == 0 &&
                (a.lesson > v.lesson ||
                    (a.lesson == v.lesson && compareGradeIds(a.id, v.id) > 0)));
      });
      if (idx >= 0) {
        absences.insert(idx, a);
      } else if (absences.length < maxPreviewRows) {
        absences.add(a);
      }
      if (absences.length > maxPreviewRows) absences.removeLast();
    }
    final semester = store.semesterOn(personalDay);
    final monthHours = monthUnexcusedHours(store.absences, personalDay);
    final semesterHours = semesterUnexcusedHours(store.absences, semester);
    return {
      'asOfDate': ymd(personalDay),
      'tasks': {
        'count': open.length,
        'totalCount': store.tasks.length,
        'dueDays': due,
        'overdue': overdue,
        'later': later,
        'items': [
          for (final t in open.take(maxPreviewRows))
            {
              'text': _short(t.text),
              'due': ymd(t.due),
              if (t.subject.trim().isNotEmpty) 'subject': _subject(t.subject),
            },
        ],
      },
      'grades': {
        'count': store.grades.length,
        if (avg != null) 'average': avg,
        if (previous != null && avg != null) 'trend': avg.compareTo(previous),
        if (relevant.isNotEmpty)
          'goals': {
            for (final sub in relevant)
              sub: {
                'target': store.settings.goals[sub],
                'average': GradeBalance.of(goalGrades[sub]!).average,
              },
          },
        'latest': [
          for (final g in recent)
            {
              'value': g.value,
              'subject': _subject(g.subject),
              'date': ymd(g.date),
              if (g.kind.trim().isNotEmpty) 'kind': _short(g.kind, 40),
            },
        ],
      },
      'absences': {
        'month': monthKey(personalDay),
        'latest': [
          for (final a in absences)
            {
              'date': ymd(a.date),
              'hours': a.hours,
              'excused': a.excused,
              if (a.subject.isNotEmpty) 'subject': a.subject,
            },
        ],
        'monthHours': monthHours,
        'monthLimit': kMonthLimit,
        'monthRemaining': (kMonthLimit - monthHours).clamp(0, kMonthLimit),
        'semesterHours': semesterHours,
        'semesterLimit': kSemesterLimit,
        'semesterRemaining': (kSemesterLimit - semesterHours).clamp(
          0,
          kSemesterLimit,
        ),
        'semesterStart': ymd(semester.start),
        'semesterEnd': ymd(semester.end),
      },
    };
  }
}
