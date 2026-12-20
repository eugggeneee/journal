import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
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
