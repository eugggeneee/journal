import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/check_coordinator.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  if (Platform.isLinux) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
  final now = DateTime.utc(2026, 12, 17, 7, 5);
  final day = DateTime(2026, 12, 18);
  late Database db;
  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings.group = '0000';
    store.settings.onboarded = true;
    store.setAlerts(check: true);
    db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        singleInstance: false,
        version: 5,
        onCreate: ScheduleCheckCoordinator.create,
      ),
    );
  });
  tearDown(() async {
    await db.close();
    store.dispose();
  });

  Future<bool> readBeforeRelease(
    ScheduleCheckCoordinator c,
    Future<void> operation,
    Completer<void> started,
    void Function() release,
  ) async {
    await started.future.timeout(const Duration(seconds: 3));
    final read = c.history();
    var timely = false;
    try {
      await read.timeout(const Duration(milliseconds: 250));
      timely = true;
    } on TimeoutException {
      // The history query should not require the external dependency to finish.
    } finally {
      release();
    }
    await operation.timeout(const Duration(seconds: 3));
    await read.timeout(const Duration(seconds: 3));
    return timely;
  }

  test(
    'Миграция 3 → 6 сохраняет историю, сбрасывает старую доставку',
    () async {
      final old = await databaseFactoryFfiNoIsolate.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(old.close);
      await old.execute('''CREATE TABLE events (
      id INTEGER PRIMARY KEY AUTOINCREMENT, g TEXT, d TEXT, at INTEGER,
      changed INTEGER, amount INTEGER, pending INTEGER, detected INTEGER,
      requested INTEGER)''');
      await old.insert('events', {
        'g': '0000',
        'd': '2026-12-18',
        'at': 1,
        'changed': 0,
        'amount': 3,
        'pending': 71,
        'detected': 2,
      });
      await ScheduleCheckCoordinator.upgrade(old, 3, 6);
      final event = (await old.query('events')).single;
      expect(event['pending'], 0);
      expect(event['amount'], 3);
      expect(event['detected'], 2);
      expect(event['claimed_until'], isNull);
      expect(await old.query('day_claims'), isEmpty);
      expect(await old.query('host_pauses'), isEmpty);
    },
  );

  test(
    'An in-flight HTTP response must not block reading local check history',
    () async {
      final started = Completer<void>();
      final response = Completer<http.Response>();
      final c = ScheduleCheckCoordinator(
        store,
        database: db,
        clock: () => now,
        client: MockClient((_) {
          if (!started.isCompleted) started.complete();
          return response.future;
        }),
      );
      addTearDown(c.dispose);
      final operation = c.check(day).then((_) {});
      expect(
        await readBeforeRelease(
          c,
          operation,
          started,
          () => response.complete(http.Response('', 404)),
        ),
        isTrue,
        reason: 'short lease and DB commit should be separated by network I/O',
      );
    },
  );

  test('Старое событие после обновления не получит новую доставку', () async {
    await db.insert('events', {
      'g': store.settings.group,
      'd': ymd(day),
      'at': now.millisecondsSinceEpoch,
      'changed': 0,
      'amount': 2,
      'pending': store.watchGeneration,
      'claimed_until': now.millisecondsSinceEpoch,
      'detected': now.millisecondsSinceEpoch,
    });
    await ScheduleCheckCoordinator.upgrade(db, 5, 6);
    final event = (await db.query('events')).single;
    expect(event['pending'], 0);
    expect(event['claimed_until'], isNull);
    expect(event['amount'], 2);
  });
}
