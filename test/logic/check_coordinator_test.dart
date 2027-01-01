import 'dart:ffi';
import 'dart:io';

import 'package:sqlite3/open.dart';

import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/check_coordinator.dart';
import 'package:journal/logic/schedule/day_rules.dart';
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
    reply = (_) => ok('А');
    check = ScheduleCheckCoordinator(
      store,
      clock: () => now,
      database: db,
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

  test('only a newly committed, verified current date reaches the active-session refresher', () async {
    final received = <DaySchedule>[];
    Future<void> cycle() => check.runForActiveTracking(received.add);
    await cycle();
    expect(received.single.group, '6312');
    expect(sameDay(received.single.date, day), isTrue);
    expect(received.single.fetchedAt, now);
    await cycle(); // A second pass inside the throttle window isn't a fetch.
    expect(received.length, 1);
    now = now.add(const Duration(minutes: 16));
    reply = (_) => http.Response('', 500);
    await cycle();
    expect(received.length, 1);
    now = now.add(const Duration(minutes: 16));
    reply = (_) => ok('Б', date: '17.12.26');
    await cycle();
    expect(received.length, 1);
  });

  test('Окно Минска, поездка и граница года', () {
    for (final (minute, open) in [
      (419, false),
      (420, true),
      (1319, true),
      (1320, false),
    ]) {
      expect(inCheckWindow(minskInstant(day, minute)), open);
    }
    expect(
      nextCheck(
        DateTime.utc(2026, 12, 31, 18, 59),
        DateTime.utc(2026, 12, 31, 18, 59),
      ).toUtc(),
      DateTime.utc(2027, 1, 1, 4),
    );
    const catalogue =
        '19;https://bseumtc.by/schedule/public/rasp/PODNAM 19_12.htm';
    for (final (instant, expected) in [
      (
        DateTime.utc(2026, 12, 16, 21),
        ['2026-12-17', '2026-12-18', '2026-12-19', '2026-12-21'],
      ),
      (
        DateTime.utc(2026, 12, 17, 7),
        ['2026-12-17', '2026-12-18', '2026-12-19', '2026-12-21'],
      ),
      (
        DateTime.utc(2026, 12, 18, 8),
        ['2026-12-18', '2026-12-19', '2026-12-21'],
      ),
      (DateTime.utc(2026, 12, 19, 8), ['2026-12-19', '2026-12-21']),
      (
        DateTime.utc(2026, 12, 31, 8),
        ['2026-12-31', '2027-01-01', '2027-01-02', '2027-01-04'],
      ),
    ]) {
      expect(checkTargetDays(instant).map(ymd), expected);
      expect(checkDays(instant, '').map(ymd), expected);
      expect(checkDays(instant, catalogue).map(ymd), expected);
    }
  });
  test('Проверяем и сегодняшний день, выходные без каталога', () async {
    now = DateTime.utc(2026, 12, 17, 7);
    final dates = [
      DateTime(2026, 12, 18),
      DateTime(2026, 12, 19),
      DateTime(2026, 12, 21),
    ];
    final urls = dates.map(ScheduleService.urlFor).toList();
    final todayUrl = ScheduleService.urlFor(DateTime(2026, 12, 17));
    String format(DateTime date) =>
        '${two(date.day)}.${two(date.month)}.${two(date.year % 100)}';

    reply = (_) => http.Response('', 404);
    await check.run();
    expect(requests.map((r) => r.url), [todayUrl, ...urls]);
    expect(await check.history(), isEmpty);
    expect((await check.records(days: dates)).map((r) => r.day), dates);
    expect((await check.records(days: [dates.last])).single.day, dates.last);
    expect(await check.records(days: []), isEmpty);

    now = now.add(checkPeriod);
    reply = (r) {
      if (r.url == todayUrl) return http.Response('', 404);
      final i = urls.indexOf(r.url);
      if (i == 1) return ok('Неправильный год', date: '19.12.25');
      return ok('Опубликовано ${i + 1}', date: format(dates[i]));
    };
    await check.run();
    expect(requests.skip(4).map((r) => r.url), [todayUrl, ...urls]);
    expect((await check.history()).reversed.map((e) => e.day), [
      dates.first,
      dates.last,
    ]);
    expect((await check.history()).every((e) => !e.changed), isTrue);
    expect(store.cachedSchedule('6312', dates[1]), isNull);

    now = DateTime.utc(2026, 12, 18, 7);
    reply = (r) => r.url == urls[1]
        ? ok('Пары в субботу', date: format(dates[1]))
        : http.Response('', 304);
    await check.run();
    expect(requests.skip(8).map((r) => r.url), urls);
    expect((await check.history()).reversed.map((e) => e.day), [
      dates.first,
      dates.last,
      dates[1],
    ]);
    expect(
      (await check.history()).reversed.map((e) => e.id).toSet(),
      hasLength(3),
    );

    now = DateTime.utc(2026, 12, 19, 7);
    reply = (_) => http.Response('', 304);
    await check.run();
    expect(requests.skip(11).map((r) => r.url), [urls[1], urls.last]);
    expect(await check.history(), hasLength(3));
    final history = await check.history();
    expect(history.map((e) => e.day).toSet(), dates.toSet());
    expect(history.every((e) => !e.changed), isTrue);
  });

  test(
    'Пауза 429 на одной дате действует на весь хост и ручные проверки',
    () async {
      now = DateTime.utc(2026, 12, 17, 7);
      final dates = checkTargetDays(now);
      final urls = dates.map(ScheduleService.urlFor).toList();
      reply = (_) => http.Response('', 429, headers: {'retry-after': '2400'});
      await check.run();
      expect(requests.map((r) => r.url), [urls.first]);
      expect(await check.history(), isEmpty);
      now = now.add(checkPeriod);
      final blocked = await check.check(dates.last);
      expect(blocked.status, DayStatus.error);
      expect(blocked.note, 'Сайт просит подождать');
      await check.run();
      expect(requests, hasLength(1));

      now = now.add(const Duration(minutes: 25));
      reply = (_) => http.Response('', 404);
      await check.run();
      expect(requests.skip(1).map((r) => r.url), urls);
      expect(await check.history(), isEmpty);
    },
  );

  test(
    '429 каталога не ведёт к запросу расписания и не считается отсутствием',
    () async {
      reply = (_) => http.Response('', 429, headers: {'retry-after': '1800'});
      await check.run();
      expect(requests.single.url.path, '/raspisanie');
      expect(await check.records(), isEmpty);
      final blocked = await check.check(day);
      expect(blocked.status, DayStatus.error);
      expect(requests, hasLength(1));
    },
  );

  test('Офлайн-копия для экрана не становится базой уведомления', () async {
    store.putSchedule(
      DaySchedule(
        date: day,
        group: '6312',
        slots: [
          LessonSlot(
            number: 1,
            entries: [
              LessonEntry(subject: 'Копия', room: '101', teacher: 'Тест'),
            ],
          ),
        ],
        fetchedAt: now.subtract(const Duration(hours: 1)),
      ),
    );
    reply = (_) => ok('Старое расписание', date: '16.12.25');
    final fallback = await check.check(day, automatic: true);
    expect(fallback.fromCache, isTrue);
    expect(fallback.schedule!.slots.single.subject, 'Копия');
    expect((await db.query('days')).single['snapshot'], isNull);
    now = now.add(checkPeriod);
    reply = (_) => ok('Подтверждённое');
    final first = await check.check(day, automatic: true);
    expect(await check.history(), isEmpty);
    expect(first.schedule!.previousSlots, isNull);
    now = now.add(checkPeriod);
    reply = (_) => ok('Замена');
    await check.check(day, automatic: true);
    expect((await check.history()).single.changed, isTrue);
  });

  test('Вне окна нет запроса, ручные нажатия объединяются', () async {
    now = DateTime.utc(2026, 12, 16, 19);
    await check.run();
    expect(requests, isEmpty);
    // The app's pull-to-refresh calls repo.load(force: true).
    final repo = ScheduleRepo(store)..manualCheck = check.check;
    final refreshed = await Future.wait([
      repo.load(day, force: true),
      repo.load(day, force: true),
    ]);
    await repo.load(day, force: true);
    expect(
      refreshed.every((r) => r.schedule!.slots.single.subject == 'А'),
      isTrue,
    );
    expect(requests, hasLength(1));
    expect(requests.single.url, ScheduleService.urlFor(day));
    expect(requests.single.url.toString(), isNot(contains('6312')));
    expect(await check.history(), isEmpty);
  });
  test('404, публикация, 304, А → Б → А и отсутствие группы', () async {
    Future<void> cycle(http.Response r) async {
      reply = (_) => r;
      await check.check(day, automatic: true);
      now = now.add(checkPeriod);
    }

    await cycle(http.Response('', 404));
    await cycle(ok('А'));
    expect((await check.history()).single.changed, isFalse);
    await cycle(http.Response('', 304));
    expect(requests.last.headers['If-None-Match'], '"one"');
    expect(requests.last.headers['If-Modified-Since'], isNotNull);
    await cycle(ok(' Б '));
    await cycle(ok('Б'));
    await cycle(ok('А'));
    await cycle(ok('А', group: '1111'));
    await cycle(ok('Б', date: '16.12.25'));
    expect((await check.history()).reversed.map((e) => e.changed), [
      false,
      true,
      true,
    ]);
    expect(
      (await check.history()).reversed.map((e) => e.id).toSet(),
      hasLength(3),
    );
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
      expect(await check.history(), isEmpty);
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
    'После 22:00 не начинается вторая загрузка, первая сохраняется',
    () async {
      now = DateTime.utc(2026, 12, 16, 18, 59);
      reply = (r) {
        if (r.url.path == '/raspisanie') return http.Response('', 200);
        now = DateTime.utc(2026, 12, 16, 19, 0);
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
    expect(await check.history(), isEmpty);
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
    expect(await check.history(), isEmpty);
    await check.run();
    expect(requests, hasLength(3));
    now = now.add(checkPeriod);
    reply = (_) => ok('Б', date: '16.12.2026');
    await check.run();
    expect((await check.history()).single.changed, isTrue);
  });

  test('История изменений не ставит оповещения в очередь', () async {
    await check.check(day, automatic: true);
    now = now.add(checkPeriod);
    reply = (_) => ok('Б');
    await check.check(day, automatic: true);
    store.setAlerts(check: false);
    store.setAlerts(check: true);
    await check.restore();
    final event = (await db.query('events')).single;
    expect(event['changed'], 1);
    expect(event['pending'], 0);
    expect(event['requested'], isNull);
    expect(event['claimed_until'], isNull);
  });

  for (final manual in [true, false]) {
    test(
      'Поздняя публикация после выходного попадает в историю один раз, ручная=$manual',
      () async {
        final tomorrow = addDays(day, 1);
        now = minskInstant(day, 810);
        reply = (_) => http.Response('', 404);
        expect(
          (await check.check(tomorrow, automatic: true)).reason,
          RestReason.possible,
        );
        now = minskInstant(day, 960);
        expect(
          (await check.check(tomorrow, automatic: true)).reason,
          RestReason.deadline,
        );
        expect(store.missingPublication('6312', tomorrow), isNotNull);
        now = minskInstant(day, 1110);
        reply = (_) => ok('А', date: '17.12.26');
        final state = await check.check(tomorrow, automatic: !manual);
        expect(state.status, DayStatus.ok);
        expect(store.missingPublication('6312', tomorrow), isNull);
        expect(
          store.cachedSchedule('6312', tomorrow)!.slots.single.subject,
          'А',
        );
        now = now.add(checkPeriod);
        await check.check(tomorrow, automatic: true);
        expect((await check.history()).single.day, tomorrow);
        expect((await check.history()).single.changed, isFalse);
        expect(await check.history(), hasLength(1));
      },
    );
  }

  test(
    'После ошибки и отсутствия группы публикация появляется без уведомления',
    () async {
      reply = (_) => http.Response('', 500);
      expect((await check.check(day)).status, DayStatus.error);
      now = now.add(checkPeriod);
      reply = (_) => ok('А', group: '1111');
      expect((await check.check(day)).status, DayStatus.noGroup);
      now = now.add(checkPeriod);
      reply = (_) => http.Response('', 404);
      expect((await check.check(day)).status, DayStatus.dayOff);
      now = now.add(checkPeriod);
      reply = (_) => ok('А');
      expect((await check.check(day)).status, DayStatus.ok);
      expect((await db.query('events')).single['pending'], 0);
    },
  );
}
