import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final day = DateTime(2026, 12, 21);
  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
  });
  test('повреждённый оригинал переживает попытку записи', () async {
    const raw = '{"grades":[{"id":"важно"';
    SharedPreferences.setMockInitialValues({'data_v1': raw});
    final broken = await AppStore.load();
    broken.setGroup('1234');
    expect(await broken.flushData(), isFalse);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('data_v1'), raw);
    expect(prefs.getString('data_v1_recovery'), raw);
    expect(broken.importJson(store.exportJson()), isNull);
    expect(await broken.flushData(), isTrue);
    expect(prefs.getString('data_v1_recovery'), raw);
  });
  test('строгий формат не округляет и не исправляет часы молча', () {
    final before = store.exportJson();
    for (final item in [
      (
        'grades',
        Grade(id: 'g', subject: 'Химия', value: 9, date: day).toJson()
          ..['v'] = 9.5,
      ),
      ('tasks', Task(id: 't', text: 'тест', due: day).toJson()..['l'] = 8),
      (
        'absences',
        Absence(
          id: 'a',
          subject: 'Физика',
          date: day,
          lesson: 1,
          hours: 2,
        ).toJson()..['h'] = 3,
      ),
    ]) {
      expect(
        store.importJson(jsonEncode(store.exportMap()..[item.$1] = [item.$2])),
        isNotNull,
      );
      expect(store.exportJson(), before);
    }
  });
  test('удаление задания убирает правило', () async {
    store.saveTask(Task(id: '1', text: 'тест', due: day));
    store.setPersonal('task/1', 500);
    final undo = store.deleteTask('1');
    await store.flushData();
    expect((await AppStore.load()).personal, isNot(contains('task/1')));
    undo();
    await store.flushData();
    final restored = await AppStore.load();
    expect(restored.tasks.single.id, '1');
    expect(restored.personal['task/1'], 500);
  });
  test('очистка категории сохраняет другие записи и настройки', () async {
    store.setGroup('1234');
    store.saveGrade(Grade(id: 'g', subject: 'Тест', value: 9, date: day));
    store.saveTask(Task(id: 't', text: 'Задача', due: day));
    store.setPersonal('task/t', 300);
    expect(await store.clearRecords('tasks'), isTrue);
    final loaded = await AppStore.load();
    expect(loaded.personal, isEmpty);
    expect(loaded.tasks, isEmpty);
    expect(loaded.grades.single.id, 'g');
    expect(loaded.settings.group, '1234');
  });
  test('кириллица на границе лимита переносится целиком', () {
    store.tasks.add(Task(id: 't', text: 'я', due: day));
    final free =
        AppStore.maxBackupInputBytes -
        utf8.encode(jsonEncode(store.exportMap())).length;
    final value = 'я' * (1 + free ~/ 2) + 'a' * (free % 2);
    store.tasks[0] = Task(id: 't', text: value, due: day);
    final copy = store.exportJson();
    expect(utf8.encode(copy).length, AppStore.maxBackupInputBytes);
    expect(store.importJson(copy), isNull);
    expect(store.tasks.single.text, value);
    store.tasks[0] = Task(id: 't', text: '${value}я', due: day);
    expect(store.exportJson, throwsFormatException);
  });
  test('при одном времени суффикс 10 следует за 9', () {
    store.saveGrade(
      Grade(id: '123456-10', date: day, subject: 'Десятая', value: 9),
    );
    store.saveGrade(
      Grade(id: '123456-9', date: day, subject: 'Девятая', value: 8),
    );
    expect(store.lastGradeSubject, 'Десятая');
    expect(compareGradeIds('old-a', 'old-b'), lessThan(0));
  });

  test('старый день остаётся при переполнении', () async {
    for (int i = 0; i <= AppStore.maxCached; i++) {
      store.putSchedule(
        DaySchedule(
          date: day.subtract(Duration(days: i)),
          group: '1234',
          slots: [],
          fetchedAt: day,
        ),
        deferCacheWrite: true,
      );
    }
    store.flushScheduleCache();
    final next = await AppStore.load();
    expect(
      next.cachedSchedule('1234', day.subtract(const Duration(days: 400))),
      isNotNull,
    );
  });
}
