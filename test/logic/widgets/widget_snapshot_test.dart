import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/widgets/snapshot.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  const colors = {
    'light': {'surface': '#f8f6ff'},
    'dark': {'surface': '#121318'},
  };

  test(
    'unconfigured or reset application never exports existing records',
    () async {
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final now = DateTime(2026, 12, 12, 10);
      store.tasks = [Task(id: 'secret-id', text: 'secret-title', due: now)];
      store.grades = [
        Grade(id: 'secret-id', subject: 'secret-grade', value: 9, date: now),
      ];
      final result = journalWidgetSnapshot(store, now, colors: colors);
      expect(result['configured'], isFalse);
      expect(result['days'], isEmpty);
      expect(result['tasks'], isEmpty);
      expect(result['average'], isNull);
      expect(jsonEncode(result), isNot(contains('secret')));
    },
  );

  test(
    'exports exact clocks and changes, bounds personal records to display',
    () async {
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final now = DateTime(2026, 12, 12, 10);
      store.settings = Settings(
        group: 'test-group',
        onboarded: true,
        themeMode: 2,
        bells: {
          kBellSat: const BellProfile(
            slots: {
              1: BellSlot(start: 500, end: 595, breakStart: 545, breakEnd: 550),
            },
          ),
        },
      );
      const first = LessonEntry(
        subject: 'Маркетинг',
        room: '205',
        teacher: 'А. Иванов',
      );
      const second = LessonEntry(
        subject: 'Маркетинг',
        room: '206',
        teacher: 'А. Иванов',
      );
      store.putSchedule(
        DaySchedule(
          date: now,
          group: 'test-group',
          fetchedAt: now,
          slots: const [
            LessonSlot(number: 1, entries: [first, second]),
          ],
          previousSlots: const [
            LessonSlot(number: 1, entries: [first]),
          ],
        ),
      );
      store.grades = [
        Grade(
          id: 'gradeID',
          subject: 'Не экспортировать',
          value: 7,
          date: now,
          note: 'gradeNote',
        ),
        Grade(
          id: 'gradeID2',
          subject: 'Не экспортировать 2',
          value: 10,
          date: now,
        ),
      ];
      store.absences = [
        Absence(
          id: 'absenceID',
          subject: 'hidden',
          date: now,
          lesson: 1,
          hours: 2,
          note: 'absenceNote',
        ),
        Absence(
          id: 'excused',
          subject: 'hidden',
          date: now,
          lesson: 2,
          hours: 2,
          excused: true,
        ),
        Absence(
          id: 'prevMonth',
          subject: 'hidden',
          date: DateTime(2026, 11, 24),
          lesson: 1,
          hours: 2,
        ),
      ];
      store.tasks = [
        Task(id: 'taskID', text: 'Курсовая\n\u202e работа', due: now),
        Task(id: 'doneTaskID', text: 'completedOnly', due: now, done: true),
      ];
      final result = journalWidgetSnapshot(store, now, colors: colors);
      final days = result['days'] as List<WidgetSnapshot>;
      final shown = days.singleWhere((d) => d['date'] == '2026-12-12');
      final lesson = (shown['lessons'] as List<WidgetSnapshot>).single;
      expect(
        lesson['start'],
        DateTime(2026, 12, 12, 8, 20).millisecondsSinceEpoch,
      );
      expect(
        lesson['breakStart'],
        DateTime(2026, 12, 12, 9, 5).millisecondsSinceEpoch,
      );
      expect(lesson['room'], '205 / 206');
      expect(shown['status'], 'scheduled');
      expect(shown['changes'], 1);
      expect(
        days.singleWhere((d) => d['date'] == '2026-12-13')['status'],
        'empty',
      );
      expect(
        days.singleWhere((d) => d['date'] == '2026-12-14')['status'],
        'unknown',
      );
      expect(days, hasLength(14));
      expect(result['themeMode'], 'dark');
      expect(result['average'], 8.5);
      expect(result['allowance'], {'remaining': 8, 'limit': 10});
      expect((result['tasks'] as List).single['title'], 'Курсовая работа');
      final json = jsonEncode(result);
      for (final sensitive in [
        'test-group',
        'gradeID',
        'gradeNote',
        'absenceNote',
        'absenceID',
        'taskID',
        'completedOnly',
      ]) {
        expect(json, isNot(contains(sensitive)));
      }
    },
  );

  test('month boundary expires the previous allowance', () async {
    final store = await AppStore.load();
    addTearDown(store.dispose);
    final now = DateTime(2026, 12, 31, 23, 45);
    expect(
      journalWidgetSnapshot(store, now, colors: colors)['validUntil'],
      DateTime(2027).millisecondsSinceEpoch,
    );
  });
}
