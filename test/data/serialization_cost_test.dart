import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('границы фрагментов, перестановка, отмена и те же ID', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final prefs = await SharedPreferences.getInstance();
    Future<void> verify() async {
      expect(await store.flushData(), isTrue);
      expect(jsonDecode(prefs.getString('data_v1')!), store.exportMap());
    }

    final day = DateTime(2031, 1, 1);
    store.tasks.addAll(
      List.generate(513, (i) => Task(id: '$i', text: 'Запись $i', due: day)),
    );
    store.toggleTask('128');
    await verify();
    final undo = store.deleteTask('127');
    await verify();
    undo();
    await verify();
    store.tasks.insert(0, store.tasks.removeLast());
    store.saveTask(Task(id: '256', text: 'Замена "строки"\nтеста', due: day));
    await verify();
    final copy = store.exportJson();
    store.toggleTask('256');
    await verify();
    expect(store.importJson(copy), isNull);
    await verify();
    expect(await store.clearRecords('tasks'), isTrue);
    expect(store.tasks, isEmpty);
    await verify();
  });

  for (final n in [1000, 10000]) {
    test('сохранение $n записей', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.tasks.addAll(
        List.generate(
          n,
          (i) => Task(id: '$i', text: 'Запись $i', due: DateTime(2030, 1, 1)),
        ),
      );
      final action = <int>[], full = <int>[];
      for (int i = 0; i < 9; i++) {
        final watch = Stopwatch()..start();
        store.toggleTask('0');
        if (i > 1) action.add(watch.elapsedMicroseconds);
        expect(await store.flushData(), isTrue);
        if (i > 1) full.add(watch.elapsedMicroseconds);
      }
      action.sort();
      full.sort();
      final prefs = await SharedPreferences.getInstance();
      expect(jsonDecode(prefs.getString('data_v1')!), store.exportMap());
      final loaded = await AppStore.load();
      expect(loaded.tasks, hasLength(n));
      expect(loaded.tasks.first.done, isTrue);
      // ignore: avoid_print
      print('records=$n action_us=${action[3]} persisted_us=${full[3]}');
    });
  }
}
