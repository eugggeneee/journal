import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Skipping a logical reminder survives removal of a hash-colliding task',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.settings.group = '0000';
      store.settings.onboarded = true;
      final now = journalNow();
      final due = addDays(now, 2);
      // Aa and BB are an intentional pair with the same 31-polynomial hash.
      const first = 'task/Aa';
      const second = 'task/BB';
      expect(personalId(first), personalId(second));
      store.saveTask(Task(id: 'Aa', text: 'Тест A', due: due));
      store.saveTask(Task(id: 'BB', text: 'Тест B', due: due));
      store.setPersonal(first, 9 * 60);
      store.setPersonal(second, 9 * 60);
      final planned = reminders(store, now);
      expect(planned, hasLength(2));
      final skip = planned.singleWhere((r) => r.route == second);
      store.skipAlert(skip.id, skip.at);
      expect(reminders(store, now).map((r) => r.route), [first]);
      store.toggleTask('Aa');
      expect(
        reminders(store, now),
        isEmpty,
        reason: 'skip belongs to a logical task and time, not to the temporary collision slot',
      );
    },
  );

  test(
    'A corrupt task due date must not become a valid shifted reminder date',
    () {
      final invalid = Task.tryFromJson({
        'id': 'corrupt-date',
        't': 'Тест',
        'due': '2027-02-29',
      });
      final valid = Task.tryFromJson({
        'id': 'leap-year',
        't': 'Тест',
        'due': '2028-02-29',
      });
      expect(valid?.due, DateTime(2028, 2, 29));
      expect(
        invalid,
        isNull,
        reason: 'nonexistent leap day must not silently become March 1',
      );
    },
  );

  test(
    'Logical skip persists across app reload and released collision slot',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.settings.group = '0000';
      store.settings.onboarded = true;
      final now = journalNow();
      final due = addDays(now, 2);
      for (final id in ['BB', 'Aa']) {
        store.saveTask(Task(id: id, text: id, due: due));
        store.setPersonal('task/$id', 9 * 60);
      }

      final skipped = reminders(
        store,
        now,
      ).singleWhere((r) => r.route == 'task/BB');
      store.skipAlert(skipped.id, skipped.at, route: skipped.route);
      // Removing the other rule really does release its transport ID.
      store.setPersonal('task/Aa', null);
      expect(reminders(store, now), isEmpty);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final reloaded = await AppStore.load();
      addTearDown(reloaded.dispose);
      expect(reminders(reloaded, now), isEmpty);
      expect(
        reloaded.skipped(
          personalId('task/BB'),
          skipped.at,
          route: skipped.route,
        ),
        isTrue,
      );
      expect(
        reloaded.skipped(personalId('task/BB'), skipped.at, route: 'task/Aa'),
        isFalse,
      );

      // Skip only the original firing time, not the next user-scheduled time.
      reloaded.setPersonal('task/BB', 10 * 60);
      final moved = reminders(reloaded, now).single;
      expect(moved.id, personalId('task/BB'));
      expect(moved.at, skipped.at.add(const Duration(hours: 1)));
    },
  );

  test('Calendar parser keeps real legacy dates, drops overflow dates', () {
    expect(parseYmd('2028-2-29'), DateTime(2028, 2, 29));
    expect(parseYmd('2000-02-29'), DateTime(2000, 2, 29));
    for (final date in [
      '1900-02-29',
      '2027-02-29',
      '2028-04-31',
      '2028-01-00',
      '2028-13-01',
      '2028-00-01',
      '99999999999-01-01',
    ]) {
      expect(parseYmd(date), isNull, reason: date);
    }
  });

  test(
    'Backup with impossible task date is rejected before applying any data',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final now = journalNow();
      store.settings.group = '0000';
      store.settings.onboarded = true;
      store.saveTask(
        Task(id: 'keeper', text: 'Текущая запись', due: addDays(now, 2)),
      );
      store.setPersonal('task/keeper', 9 * 60);
      final backup = store.exportMap()
        ..['tasks'] = <Object>[
          {'id': 'valid', 't': 'Валидная часть', 'due': '2028-02-29'},
          {'id': 'invalid', 't': 'Неверная дата', 'due': '2027-02-29'},
        ];
      expect(store.importJson(jsonEncode(backup)), isNotNull);
      expect(store.tasks.map((t) => t.id), ['keeper']);
      expect(reminders(store, now).single.route, 'task/keeper');
    },
  );
}
