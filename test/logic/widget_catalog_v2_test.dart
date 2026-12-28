import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/widget_catalog_v2.dart';
import 'package:journal/logic/schedule/progress_pauses.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const allow = (personal: true, rooms: true);
  final day = DateTime(2026, 12, 23);
  final now = DateTime.utc(2026, 12, 23, 7, 30);
  late AppStore s;
  const subject =
      'Технология программирования и разработка информационных систем с использованием современных средств автоматизации';
  LessonSlot row(int n, String name, {String room = 'Б-215'}) => LessonSlot(
    number: n,
    entries: [
      LessonEntry(subject: name, room: room, teacher: 'DO_NOT_SEND_TEACHER'),
    ],
  );
  void saveDay(DateTime d, List<LessonSlot> rows, {List<LessonSlot>? before}) {
    s.putSchedule(
      DaySchedule(
        group: '6312',
        date: d,
        fetchedAt: now,
        slots: rows,
        previousSlots: before,
      ),
      memoryOnly: true,
    );
  }

  JournalWidgetSnapshot build({
    WidgetDataPolicy policy = allow,
    Map<String, DayState> states = const {},
    DateTime? clock,
  }) => JournalWidgetSnapshot.build(
    s,
    clock ?? now,
    policy: policy,
    deviceDay: day,
    states: states,
  );
  Map facts(JournalWidgetSnapshot snap, DateTime d, {bool lock = false}) =>
      ((lock ? snap.lock : snap.home)['days'] as Map)[ymd(d)] as Map;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    s = await AppStore.load();
    s.settings.onboarded = true;
    s.settings.group = '6312';
    s.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
          3: BellSlot(start: 635, end: 730),
          4: BellSlot(start: 740, end: 840),
          7: BellSlot(start: 1020, end: 1110),
        },
        lunchAfter: 3,
      ),
    );
    saveDay(
      day,
      [
        row(7, 'Практика'),
        row(1, subject),
        LessonSlot(
          number: 3,
          entries: [
            row(3, 'Бухгалтерский учёт').entries.first,
            row(3, 'Деловые коммуникации', room: 'А-101').entries.first,
          ],
        ),
      ],
      before: [row(4, 'История'), row(1, 'Математика')],
    );
    saveDay(addDays(day, 1), []);
    s.saveTask(
      Task(
        id: 'DO_NOT_SEND_ID',
        text: 'Подготовить отчёт',
        subject: subject,
        due: day,
      ),
    );
    s.saveTask(Task(id: 'another', text: 'Сдать работу', due: addDays(day, 1)));
    s.saveTask(Task(id: 'early', text: 'Внести правки', due: addDays(day, -1)));
    s.saveTask(
      Task(id: 'complete', text: 'DO_NOT_SEND_DONE', due: day, done: true),
    );
    for (final (id, v, k) in [
      ('g1', 8, ''),
      ('g2', 10, ''),
      ('g3', 6, 'ОКР'),
    ]) {
      s.saveGrade(
        Grade(
          id: id,
          subject: subject,
          value: v,
          date: day,
          kind: k,
          note: 'DO_NOT_SEND_GRADE_NOTE',
        ),
      );
    }
    s.saveAbsence(
      Absence(
        id: 'a',
        date: day,
        lesson: 1,
        subject: subject,
        hours: 2,
        note: 'DO_NOT_SEND_ABSENCE_NOTE',
      ),
    );
    s.saveAbsence(
      Absence(
        id: 'b',
        date: day,
        lesson: 3,
        subject: 'Математика',
        hours: 2,
        excused: true,
      ),
    );
  });
  tearDown(() async {
    await s.flushData();
    s.dispose();
  });
  test('all 128 subsets of seven slots preserve baseline Home pause predicates even with conflicting custom bells', () {
    for (final overlap in [false, true]) {
      for (final lunch in [0, 1, 2, 3, 4, 5, 6, 7]) {
        final profile = BellProfile(
          lunchAfter: lunch,
          slots: {
            for (var i = 1; i <= 7; i++)
              i: BellSlot(
                start: 400 + i * 70 - ((overlap && i == 4) ? 50 : 0),
                end: 400 + i * 70 + 64,
                breakStart: i.isOdd ? 400 + i * 70 + 24 : null,
                breakEnd: i.isOdd ? 400 + i * 70 + 34 : null,
              ),
          },
        );
        for (var mask = 0; mask < 128; mask++) {
          final rows = [
            for (var i = 1; i <= 7; i++)
              if ((mask & (1 << (i - 1))) != 0) (i, profile[i]!),
          ];
          for (var j = 0; j < rows.length; j++) {
            final (n, b) = rows[j];
            final s = b.breakStart, e = b.breakEnd;
            final oldInside =
                s != null &&
                e != null &&
                !rows.any((v) => v.$1 != n && v.$2.start < e && v.$2.end > s);
            expect(visibleInnerPause(n, b, rows), oldInside);
            if (j == 0) continue;
            final (previousNumber, previous) = rows[j - 1];
            final old = previous.end >= b.start
                ? null
                : profile.slots.values.any(
                    (candidate) =>
                        candidate.start < b.start &&
                        candidate.end > previous.end,
                  )
                ? 'Окно'
                : profile.isLunchAfter(previousNumber)
                ? 'Обед'
                : 'Перерыв';
            expect(
              progressGap(profile, previous, previousNumber, b)?.label,
              old,
            );
          }
        }
      }
    }
  });
  test('seven native routes and strict instance presentation defaults', () {
    expect(JournalWidgetKind.values.map((v) => v.name), [
      'now',
      'schedule',
      'tasks',
      'grades',
      'absences',
      'week',
      'actions',
    ]);
    const defaults = JournalWidgetOptions();
    expect(defaults.toJson(), JournalWidgetOptions.fromJson({}).toJson());
    expect(defaults.color, JournalWidgetColor.dark);
    expect(defaults.motif, '01');
    expect(defaults.illustration, true);
    expect(const JournalWidgetOptions(motif: 'invalid').motif, '01');
    expect(
      const JournalWidgetOptions(motif: 'invalid', illustration: false).motif,
      'solid',
    );
    expect(
      JournalWidgetOptions.fromJson({'illustration': false}).motif,
      'solid',
    );
    expect(
      JournalWidgetOptions.fromJson({'motif': 'unknown', 'illustration': false})
          .motif,
      'solid',
    );
    expect(JournalWidgetOptions.fromJson({'motif': 'unknown'}).motif, '01');
    expect(
      JournalWidgetOptions.fromJson({'motif': '01', 'illustration': false})
          .motif,
      '01',
    );
    expect(
      JournalWidgetOptions.fromJson({'motif': 'solid', 'illustration': true})
          .illustration,
      false,
    );
    for (final motif in JournalWidgetOptions.motifs) {
      final config = JournalWidgetOptions.fromJson({'motif': motif});
      expect(config.motif, motif);
      expect(config.illustration, motif != 'solid');
      expect(
        JournalWidgetOptions.fromJson(config.toJson()).toJson(),
        config.toJson(),
      );
    }
    expect(defaults.hidePersonal, false);
    expect(
      JournalWidgetOptions.fromJson({'hidePersonal': 3}).hidePersonal,
      true,
    );
    expect(
      JournalWidgetOptions.fromJson({'scheduleDay': '2027-02-29'}).scheduleDay,
      'today',
    );
    expect(
      JournalWidgetOptions.fromJson({'scheduleDay': '2028-02-29'}).scheduleDay,
      '2028-02-29',
    );
    for (final color in JournalWidgetColor.values) {
      expect(JournalWidgetOptions.fromJson({'color': color.name}).color, color);
    }
  });
  test('native timetable keeps all slots, exact subjects, changes and real minute boundaries', () {
    final snap = build(), d = facts(snap, day);
    expect((snap.home['days'] as Map).length, 14);
    expect(snap.home['weekStart'], '2026-12-21');
    expect(d['status'], 'scheduled');
    expect(d['timingValid'], true);
    final slots = d['slots'] as List;
    expect(slots.map((v) => v['number']), [1, 3, 7]);
    expect(slots[0]['entries'][0]['subject'], subject);
    expect(
      slots[0]['breakStartMs'],
      minskInstant(day, 545).millisecondsSinceEpoch,
    );
    expect(slots[1]['entries'].length, 2);
    expect((d['changes'] as List).map((v) => [v['number'], v['type']]), [
      [1, 'changed'],
      [3, 'added'],
      [4, 'removed'],
      [7, 'added'],
    ]);
    expect(facts(snap, addDays(day, 1))['status'], 'empty');
    expect(
      snap.home['validUntilMs'],
      minskInstant(DateTime(2027, 1, 4), 0).millisecondsSinceEpoch,
    );
  });
  test('academic records separate from privacy-safe lock and home; genuine weighted average/remaining limit', () {
    final snap = build();
    final p = snap.home['personal'] as Map;
    expect(p['grades']['average'], 7.5);
    expect(p['grades']['count'], 3);
    expect(p['grades']['latest'][0]['subject'], subject);
    expect(p['grades']['latest'][0]['value'], 6);
    expect(p['absences']['monthHours'], 2);
    expect(p['absences']['semesterHours'], 2);
    expect(p['absences']['monthRemaining'], 8);
    expect(p['absences']['semesterRemaining'], 70);
    expect(p['tasks']['count'], 3);
    expect(p['tasks']['totalCount'], 4);
    expect(p['tasks']['overdue'], 1);
    expect(p['tasks']['dueDays']['2026-12-24'], 1);
    expect(
      (p['tasks']['items'] as List)
          .where((v) => v['subject'] == subject)
          .length,
      1,
    );
    for (final forbidden in ['DO_NOT_SEND', '6312']) {
      expect(jsonEncode(snap.home), isNot(contains(forbidden)));
    }
    for (final forbidden in [
      'Подготовить отчёт',
      'Математика',
      'Деловые коммуникации',
      subject,
      'Б-215',
      'А-101',
      'История',
      '"subject"',
      '"room"',
      '"personal":',
      '"entries"',
      '"changes"',
    ]) {
      expect(jsonEncode(snap.lock), isNot(contains(forbidden)));
    }
    final denied = build(policy: (personal: false, rooms: false));
    expect(denied.home.containsKey('personal'), false);
    expect(jsonEncode(denied.home), isNot(contains('Б-215')));
    expect(jsonEncode(denied.home), isNot(contains('Подготовить')));
  });
  test('noGroup, unpublished, archived, inferred day off, outage and cached results remain distinct', () {
    final fri = addDays(day, 2), sun = addDays(day, 4), past = addDays(day, -1);
    expect(facts(build(), fri)['status'], 'unknown');
    expect(facts(build(), sun)['status'], 'possibleRest');
    for (final (status, wire) in [
      (DayStatus.offline, 'offline'),
      (DayStatus.error, 'error'),
      (DayStatus.noGroup, 'groupMissing'),
      (DayStatus.archiveUnavailable, 'archiveUnavailable'),
      (DayStatus.notPublished, 'notPublished'),
    ]) {
      expect(
        facts(build(states: {ymd(fri): DayState(status)}), fri)['status'],
        wire,
      );
    }
    s.recordPublicationCheck('6312', past, now);
    expect(facts(build(), past)['status'], 'archiveUnavailable');
    final fromCache = facts(
      build(states: {ymd(day): const DayState(DayStatus.offline)}),
      day,
    );
    expect(fromCache['status'], 'scheduled');
    expect(fromCache['warning'], 'offline');
    s.settings.group = '';
    final empty = build();
    expect(facts(empty, day)['status'], 'noGroup');
    expect(empty.home.containsKey('personal'), false);
  });
  test('missing or overlapping bells never authorize a current countdown', () {
    s.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          1: BellSlot(start: 500, end: 730),
          3: BellSlot(start: 630, end: 750),
        },
      ),
    );
    expect(facts(build(), day)['timingValid'], false);
    expect(facts(build(), day)['slots'].length, 3);
  });
  test(
    'Minsk midnight advances academic date independently of machine zone',
    () {
      expect(
        build(clock: DateTime.utc(2026, 12, 23, 20, 59, 59)).home['studyDate'],
        '2026-12-23',
      );
      expect(
        build(clock: DateTime.utc(2026, 12, 23, 21)).home['studyDate'],
        '2026-12-24',
      );
    },
  );
  test('device-local due date never shifts the Minsk timetable or discloses a personal date to lock', () {
    final earlier = JournalWidgetSnapshot.build(
      s,
      now,
      deviceDay: addDays(day, -1),
      policy: allow,
    );
    final later = JournalWidgetSnapshot.build(
      s,
      now,
      deviceDay: addDays(day, 1),
      policy: allow,
    );
    expect(earlier.lock, later.lock);
    expect((earlier.home['personal'] as Map)['tasks']['overdue'], 0);
    expect((later.home['personal'] as Map)['tasks']['overdue'], 2);
    expect(later.home['studyDate'], earlier.home['studyDate']);
  });
  test(
    'publication tick is shared and independent of a wall-clock reversal',
    () {
      final earlier = JournalWidgetSnapshot.build(
        s,
        now,
        publicationTickUs: 2000,
        policy: allow,
      );
      final later = JournalWidgetSnapshot.build(
        s,
        now.subtract(const Duration(hours: 2)),
        publicationTickUs: 3000,
        policy: allow,
      );
      expect(earlier.home['publicationTickUs'], 2000);
      expect(earlier.lock['publicationTickUs'], 2000);
      expect(later.home['publicationTickUs'], 3000);
      expect(later.lock['publicationTickUs'], 3000);
      expect(build().home.containsKey('publicationTickUs'), false);
    },
  );
  test('native home/lock fixtures match exactly the shared wire contract', () {
    final snap = build();
    const update = bool.fromEnvironment('UPDATE_WIDGET_V2_FIXTURE');
    for (final (name, data) in [('home', snap.home), ('lock', snap.lock)]) {
      final file = File('test/fixtures/widgets/v2/$name.json');
      if (update)
        file.writeAsStringSync(
          '${const JsonEncoder.withIndent("  ").convert(data)}\n',
        );
      expect(jsonDecode(file.readAsStringSync()), data);
    }
  });
}
