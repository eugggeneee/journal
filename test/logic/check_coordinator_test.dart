import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/check_coordinator.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  if (Platform.isLinux)
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  final day = DateTime(2026, 12, 16);
  late DateTime now;
  late Database db;
  late AppStore store;
  late List<CheckEvent> sent;
  late List<http.Request> requests;
  late FutureOr<http.Response> Function(http.Request) reply;
  late ScheduleCheckCoordinator check;
  http.Response ok(
    String name, {
    String date = '16.12.26',
    String group = '6312',
  }) => http.Response.bytes(
    utf8.encode(
      '<html><body><p>Расписание $date</p><p>│$group│1│$name│101│Преподаватель│</p></body></html>',
    ),
    200,
    headers: {
      'etag': '"one"',
      'last-modified': 'Thu, 01 Jan 2026 10:00:00 GMT',
    },
  );
  setUp(() async {
    now = DateTime.utc(2026, 12, 16, 7);
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings.group = '6312';
    store.settings.onboarded = true;
    store.setAlerts(check: true);
    db = await databaseFactoryFfiNoIsolate.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: ScheduleCheckCoordinator.create,
      ),
    );
    requests = [];
    sent = [];
    reply = (_) => ok('А');
    check = ScheduleCheckCoordinator(
      store,
      clock: () => now,
      database: db,
      deliver: (e) async {
        sent.add(e);
      },
      client: MockClient((req) async {
        requests.add(req);
        return reply(req);
      }),
    );
  });
  tearDown(() async {
    check.dispose();
    store.dispose();
    await db.close();
  });

  test('Окно Минска, поездка и граница года', () {
    for (final (minute, open) in [
      (599, false),
      (600, true),
      (899, true),
      (900, false),
    ]) {
      expect(inCheckWindow(minskInstant(day, minute)), open);
    }
    expect(
      nextCheck(
        DateTime.utc(2026, 12, 31, 11, 59),
        DateTime.utc(2026, 12, 31, 11, 59),
      ).toUtc(),
      DateTime.utc(2027, 1, 1, 7),
    );
    final fri = DateTime.utc(2026, 12, 18, 8);
    expect(checkDays(fri, '').last.weekday, DateTime.monday);
    expect(
      checkDays(
        fri,
        '19;https://bseumtc.by/schedule/public/rasp/PODNAM 19_12.htm',
      ).last.weekday,
      DateTime.saturday,
    );
  });
  test('Вне окна нет запроса, ручные нажатия объединяются', () async {
    now = DateTime.utc(2026, 12, 16, 12);
    await check.run();
    expect(requests, isEmpty);
    await Future.wait([check.check(day), check.check(day)]);
    await check.check(day);
    expect(requests, hasLength(1));
    expect(requests.single.url, ScheduleService.urlFor(day));
    expect(requests.single.url.toString(), isNot(contains('6312')));
    expect(sent, isEmpty);
  });
  test('404, публикация, 304, А → Б → А и отсутствие группы', () async {
    Future<void> cycle(http.Response r) async {
      reply = (_) => r;
      await check.check(day, automatic: true);
      now = now.add(checkPeriod);
    }

    await cycle(http.Response('', 404));
    await cycle(ok('А'));
    expect(sent.single.changed, isFalse);
    await cycle(http.Response('', 304));
    expect(requests.last.headers['If-None-Match'], '"one"');
    expect(requests.last.headers['If-Modified-Since'], isNotNull);
    await cycle(ok(' Б '));
    await cycle(ok('Б'));
    await cycle(ok('А'));
    await cycle(ok('А', group: '1111'));
    await cycle(ok('Б', date: '16.12.25'));
    expect(sent.map((e) => e.changed), [false, true, true]);
    expect(sent.map((e) => e.id).toSet(), hasLength(3));
    expect(store.cachedSchedule('6312', day)!.slots.single.subject, 'А');
    expect((await check.history()).length, 3);
    expect(await check.report(), isNot(contains('Преподаватель')));
    await check.clearHistory();
    expect(await check.history(), isEmpty);
  });
  test(
    '304 без кэша, базовый снимок и новая попытка не раньше Retry-After',
    () async {
      reply = (_) => requests.length == 1 ? http.Response('', 304) : ok('А');
      await check.check(day, automatic: true);
      expect(requests, hasLength(2));
      expect(sent, isEmpty);
      now = now.add(checkPeriod);
      reply = (_) => http.Response('', 429, headers: {'retry-after': '2400'});
      await check.check(day, automatic: true);
      now = now.add(checkPeriod);
      await check.check(day, automatic: true);
      expect(requests, hasLength(3));
      expect(store.cachedSchedule('6312', day), isNotNull);
    },
  );
  test(
    'После 15:00 не начинается вторая загрузка, первая сохраняется',
    () async {
      now = DateTime.utc(2026, 12, 16, 11, 59);
      reply = (r) {
        if (r.url.path == '/raspisanie') return http.Response('', 200);
        now = DateTime.utc(2026, 12, 16, 12, 0);
        return ok('А');
      };
      await check.run();
      expect(requests, hasLength(2));
      expect(store.cachedSchedule('6312', day), isNotNull);
    },
  );
  test('Смена группы во время обработки не публикует старый день', () async {
    reply = (_) {
      store.setGroup('1111');
      return ok('А');
    };
    await check.check(day, automatic: true);
    expect(sent, isEmpty);
    expect(await check.records(), isEmpty);
    expect(store.cachedSchedule('6312', day), isNull);
  });

  test('Одно окно для двух движков и один каталог', () async {
    final other = ScheduleCheckCoordinator(
      store,
      clock: () => now,
      database: db,
      client: MockClient((req) async {
        requests.add(req);
        return reply(req);
      }),
    );
    addTearDown(other.dispose);
    await Future.wait([other.run(), check.run()]);
    expect(requests, hasLength(3));
    expect(requests.where((r) => r.url.path == '/raspisanie'), hasLength(1));
    expect(sent, isEmpty);
    await check.run();
    expect(requests, hasLength(3));
    now = now.add(checkPeriod);
    reply = (_) => ok('Б', date: '16.12.2026');
    await check.run();
    expect(sent.single.changed, isTrue);
  });

  test(
    'Сбой доставки переживает новый запуск, выключение сбрасывает очередь',
    () async {
      final failing = ScheduleCheckCoordinator(
        store,
        clock: () => now,
        database: db,
        client: MockClient((req) async => reply(req)),
        deliver: (_) async => throw StateError('offline'),
      );
      addTearDown(failing.dispose);
      await check.check(day, automatic: true);
      now = now.add(checkPeriod);
      reply = (_) => ok('Б');
      await failing.check(day, automatic: true);
      expect(sent, isEmpty);
      await check.run();
      await check.run();
      expect(sent, hasLength(1));
      now = now.add(checkPeriod);
      reply = (_) => ok('В');
      await failing.check(day, automatic: true);
      store.setAlerts(check: false);
      store.setAlerts(check: true);
      await check.run();
      expect(sent, hasLength(1));
    },
  );
}
