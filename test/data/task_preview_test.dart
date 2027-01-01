import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Сводка соответствует полному списку, даже при замене записи и смене года',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final base = DateTime(2026, 12, 31);
      final random = Random(173);
      for (final n in [0, 1, 2, 3, 4, 11, 257, 10000]) {
        final tasks = List.generate(
          n,
          (i) => Task(
            id: '$i',
            text: 'Задание $i',
            due: addDays(base, random.nextInt(7) - 3),
            done: i % 5 == 2,
          ),
        )..shuffle(random);
        store.tasks = tasks;
        final original = List<Task>.of(tasks);
        for (final offset in [0, 1, -1, 0]) {
          final day = addDays(base, offset);
          final preview = store.taskIndex.preview(day);
          final open = store.openTasks;
          expect(preview.first, orderedEquals(open.take(7)));
          expect(preview.count, open.length);
          expect(
            preview.overdue,
            open.where((t) => t.due.isBefore(day)).length,
          );
          expect(
            preview.dueToday,
            open.where((t) => sameDay(t.due, day)).length,
          );
          expect(
            preview.dueTomorrow,
            open.where((t) => sameDay(t.due, addDays(day, 1))).length,
          );
          expect(preview.first.clear, throwsUnsupportedError);
          expect(store.taskIndex.preview(day).first, same(preview.first));
        }
        expect(store.tasks, orderedEquals(original));
        if (n == 0) continue;
        final old = store.taskIndex.preview(base);
        final task = store.tasks.first;
        store.tasks[0] = task.copyWith(done: !task.done);
        final changed = store.taskIndex.preview(base);
        expect(changed.count, old.count + (task.done ? 1 : -1));
        expect(changed.first, orderedEquals(store.openTasks.take(7)));
      }
    },
  );

  test(
    'Даты задания и пары при чтении копии сохраняют строгую проверку и формат',
    () async {
      final decoder = Task.batchDecoder();
      for (final raw in <Object?>[
        'bad',
        null,
        <Object, Object>{5: 42, 't': 'x', 'due': '2028-02-29'},
        {'id': 'bad', 'due': '2027-02-29', 't': 'x'},
        {'id': 'bad', 'due': '2027-02-29', 't': 'x'},
        {'id': 'leap', 'due': '2028-02-29', 'd': '2027-02-29', 't': 'x'},
        {'id': 'old', 'due': '2027-4-1', 't': '  сохранить  ', 'd': '2027-4-2'},
        for (int i = 0; i < 650; i++)
          Task(
            id: '$i',
            text: 'Задание',
            due: DateTime(2026, 1, i + 1),
            date: DateTime(2026, 12, 31),
            lesson: i % 8,
          ).toJson(),
        {'id': 'bad', 'due': '2027-04-31', 't': 'x'},
      ]) {
        expect(decoder(raw)?.toJson(), Task.tryFromJson(raw)?.toJson());
      }

      SharedPreferences.setMockInitialValues({});
      final seed = await AppStore.load();
      final first = Task(
        id: 'a',
        text: 'Первое',
        due: DateTime(2026, 12, 31),
      ).toJson();
      for (final last in [
        first,
        {...first, 'id': 'b', 'due': '2026-04-31'},
        {...first, 'id': 'c', 'l': 8},
      ]) {
        final raw = jsonEncode({
          ...seed.exportMap(),
          'tasks': [first, last],
        });
        SharedPreferences.setMockInitialValues({'data_v1': raw});
        final restored = await AppStore.load();
        expect(restored.recoveryRequired, isTrue);
        expect(restored.tasks, isEmpty);
        expect(
          (await SharedPreferences.getInstance()).getString('data_v1'),
          raw,
        );
        restored.dispose();
      }
      seed.dispose();
    },
  );
}
