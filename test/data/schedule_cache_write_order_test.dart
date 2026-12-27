import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Testing the order of writes requires controlling the platform's completion.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _ControlledPreferences extends InMemorySharedPreferencesStore {
  _ControlledPreferences([this.target = 'flutter.sched_v1']) : super.empty();
  final String target;
  final pending = <Completer<bool>>[];
  final snapshots = <String>[];

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key != target) return super.setValue(valueType, key, value);
    snapshots.add(value as String);
    final request = Completer<bool>();
    pending.add(request);
    if (!await request.future) return false;
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'записи журнала завершаются по порядку, отказ допускает повтор',
    () async {
      final writes = _ControlledPreferences('flutter.data_v1');
      SharedPreferencesStorePlatform.instance = writes;
      SharedPreferences.resetStatic();
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup('6312');
      store.setGroup('6313');
      expect(writes.snapshots, hasLength(1));
      writes.pending.single.complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(writes.snapshots, hasLength(2));
      writes.pending.last.completeError(StateError('disk'));
      await Future<void>.delayed(Duration.zero);
      expect(store.saveFailed, isTrue);
      final retry = store.flushData();
      writes.pending.last.complete(true);
      expect(await retry, isTrue);
      expect(store.saveFailed, isFalse);
      SharedPreferences.resetStatic();
      final reopened = await AppStore.load();
      addTearDown(reopened.dispose);
      expect(reopened.settings.group, '6313');
    },
  );

  DaySchedule schedule(int day) => DaySchedule(
    date: DateTime(2026, 11, day),
    group: '6312',
    slots: const [],
    fetchedAt: DateTime(2026, 11, day),
  );

  test(
    'поздний отказ предыдущей записи не откатывает последнюю копию',
    () async {
      final writes = _ControlledPreferences();
      SharedPreferencesStorePlatform.instance = writes;
      SharedPreferences.resetStatic();
      addTearDown(() => SharedPreferences.setMockInitialValues({}));
      final store = await AppStore.load();
      store.putSchedule(schedule(17));
      store.putSchedule(schedule(18), deferCacheWrite: true);
      store.putSchedule(schedule(19), deferCacheWrite: true);
      store.flushScheduleCache(); // lifecycle (or a new visible insertion).
      expect(writes.snapshots, hasLength(1));
      expect((jsonDecode(writes.snapshots.first) as List), hasLength(1));
      writes.pending[0].complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(writes.snapshots, hasLength(2));
      expect((jsonDecode(writes.snapshots.last) as List), hasLength(3));
      writes.pending[1].complete(true);
      await Future<void>.delayed(Duration.zero);
      store.dispose();
      expect(writes.snapshots, hasLength(2));

      SharedPreferences.resetStatic();
      final reopened = await AppStore.load();
      expect(reopened.schedulesFor('6312'), hasLength(3));
      reopened.dispose();
    },
  );
}
