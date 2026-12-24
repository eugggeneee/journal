import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _fixture = File('test/fixtures/PODNAM_30_10.htm').readAsBytesSync();
final _friday = DateTime(2026, 10, 30);

Uint8List _page(DateTime date, {int rows = 2}) {
  final header = '${two(date.day)}.${two(date.month)}.${two(date.year % 100)}';
  return Uint8List.fromList(
    utf8.encode(
      '<html><body><p>Расписание $header</p>'
      '${List.generate(rows, (i) => '<p>│${6312 + i}│1│Математика│101│Преподаватель│</p>').join()}'
      '</body></html>',
    ),
  );
}

DaySchedule _saved(DateTime date, {String group = '6312'}) => DaySchedule(
  date: date,
  group: group,
  slots: const [
    LessonSlot(
      number: 1,
      entries: [
        LessonEntry(subject: 'Сохранённая пара', teacher: '', room: ''),
      ],
    ),
  ],
  fetchedAt: journalNow(),
);

class _PlanService extends ScheduleService {
  final calls = <(DateTime, String, Completer<FetchResult>)>[];

  @override
  Future<FetchResult> fetch(DateTime date, String group) {
    final pending = Completer<FetchResult>();
    calls.add((date, group, pending));
    return pending.future;
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
  });

  tearDown(() => store.dispose());

  test(
    'группа, преподаватели и выбор группы делят запрос и свежий разбор',
    () async {
      final date = studyDay();
      if (date.weekday == DateTime.sunday) return;
      final response = Completer<http.Response>();
      var hits = 0;
      final service = ScheduleService(
        client: MockClient((_) {
          hits++;
          return response.future;
        }),
      );
      final repo = ScheduleRepo(store, service: service);
      final group = repo.load(date, force: true);
      final teacher = service.download(date.add(const Duration(hours: 8)));
      final choices = service.listGroups();
      response.complete(http.Response.bytes(_page(date), 200));
      final ready = await teacher;
      expect((await group).schedule!.group, '6312');
      expect((await choices).groups, ['6312', '6313']);
      expect(
        identical(ready.page, (await service.download(date)).page),
        isTrue,
      );
      expect(hits, 1);
      expect((await repo.load(date)).fromCache, isTrue);
      await repo.load(date, force: true);
      expect(hits, 2);
    },
  );

  test('год не входит в URL, но участвует в разделении и проверке', () async {
    final paths = <Uri>[];
    final service = ScheduleService(
      client: MockClient((request) async {
        paths.add(request.url);
        return http.Response.bytes(_fixture, 200);
      }),
    );
    final previous = DateTime(2025, 10, 30, 22);
    final results = await Future.wait([
      service.download(DateTime(2026, 10, 30, 8)),
      service.download(_friday),
      service.download(previous),
    ]);
    expect(paths.length, 2);
    expect(paths.toSet(), hasLength(1));
    expect(results.map((e) => e.status), [
      FetchStatus.ok,
      FetchStatus.ok,
      FetchStatus.notPublished,
    ]);
    expect(identical(results.first.page, results[1].page), isTrue);
    expect((await service.download(previous)).status, FetchStatus.notPublished);
    expect(paths.length, 3); // ошибочная дата не кэшируется
  });

  test(
    'force не поглощается свежим кэшем; таймаут сохраняет офлайн-снимок',
    () async {
      final date = DateTime(2030, 12, 9);
      final saved = _saved(date);
      store.putSchedule(saved);
      var hits = 0;
      var aborted = 0;
      final service = ScheduleService(
        requestTimeout: const Duration(milliseconds: 25),
        client: MockClient.streaming((request, _) async {
          hits++;
          final abort = (request as http.AbortableRequest).abortTrigger!;
          await abort;
          aborted++;
          throw http.RequestAbortedException(request.url);
        }),
      );
      final repo = ScheduleRepo(store, service: service);
      final cached = repo.load(date);
      final forced = repo.load(date, force: true);
      expect((await cached).schedule, same(saved));
      final failed = await forced;
      expect(failed.status, DayStatus.ok);
      expect(failed.schedule, same(saved));
      expect(failed.note, startsWith('Нет сети'));
      expect(hits, 1);
      expect(aborted, 1);
      expect((await service.download(date)).status, FetchStatus.offline);
      expect(hits, 2);
    },
  );

  test(
    'смена группы использует ту же страницу, но не сохраняет опоздавшую группу',
    () async {
      final response = Completer<http.Response>();
      var hits = 0;
      final service = ScheduleService(
        client: MockClient((_) {
          hits++;
          return response.future;
        }),
      );
      final repo = ScheduleRepo(store, service: service);
      final old = repo.load(_friday, force: true);
      store.setGroup('6492');
      final active = repo.load(_friday, force: true);
      response.complete(http.Response.bytes(_fixture, 200));
      expect((await old).schedule!.group, '6312');
      expect((await active).schedule!.group, '6492');
      expect(store.cachedSchedule('6312', _friday), isNull);
      expect(store.cachedSchedule('6492', _friday), isNotNull);
      expect(hits, 1);
    },
  );

  test(
    'фон начинает с текущего дня и отменяет хвост при смене группы',
    () async {
      final t = studyDay();
      if (t.weekday == DateTime.sunday) return;
      final service = _PlanService();
      final repo = ScheduleRepo(store, service: service);
      final warm = repo.prefetch(force: true, respectSetting: false);
      expect(repo.prefetch(force: true, respectSetting: false), same(warm));
      expect(service.calls.map((c) => c.$1), [t]);
      store.setGroup('6492');
      service.calls.single.$3.complete(
        const FetchResult(FetchStatus.notPublished),
      );
      await warm;
      expect(service.calls, hasLength(1));
      final visible = repo.load(t, force: true);
      expect(service.calls.last.$2, '6492');
      service.calls.last.$3.complete(
        const FetchResult(FetchStatus.notPublished),
      );
      await visible;
    },
  );

  test(
    'крупная страница разбирается без потери строк и проверки года',
    () async {
      final bytes = _page(_friday, rows: 1600);
      expect(bytes.length, greaterThan(64 * 1024));
      final service = ScheduleService(
        client: MockClient((_) async => http.Response.bytes(bytes, 200)),
      );
      final result = await service.download(_friday);
      expect(result.status, FetchStatus.ok);
      expect(result.page!.rows, hasLength(1600));
      expect(
        (await service.download(DateTime(2027, 10, 30))).status,
        FetchStatus.notPublished,
      );
    },
  );

  test(
    'приоритет видимого дня среди очереди, активных запросов максимум четыре',
    () async {
      final requested = <String>[];
      final responses = <Completer<http.Response>>[];
      final service = ScheduleService(
        client: MockClient((request) {
          requested.add(request.url.path);
          final response = Completer<http.Response>();
          responses.add(response);
          return response.future;
        }),
      );
      final first = [
        for (var i = 0; i < 7; i++) service.download(DateTime(2026, 11, 9 + i)),
      ];
      final visibleDate = DateTime(2026, 11, 20);
      final visible = service.fetch(visibleDate, '6312');
      await Future<void>.delayed(Duration.zero);
      expect(requested, hasLength(4));
      responses[0].complete(http.Response('', 404));
      await Future<void>.delayed(Duration.zero);
      expect(requested[4], ScheduleService.urlFor(visibleDate).path);
      for (var i = 1; i < 8; i++) {
        responses[i].complete(http.Response('', 404));
        await Future<void>.delayed(Duration.zero);
      }
      await Future.wait([...first, visible]);
    },
  );

  test('фоновой кэш доступен сразу, журнал записывается немедленно, flush сохраняет все дни', () async {
    final next = addDays(_friday, 1);
    final prefs = await SharedPreferences.getInstance();
    store.putSchedule(_saved(_friday), deferCacheWrite: true);
    store.putSchedule(_saved(next), deferCacheWrite: true);
    expect(store.cachedSchedule('6312', next), isNotNull);
    expect(prefs.getString('sched_v1'), isNull);
    store.setThemeMode(2);
    expect(prefs.getString('data_v1'), isNotNull);
    expect(prefs.getString('sched_v1'), isNull);
    store.flushScheduleCache();
    expect((jsonDecode(prefs.getString('sched_v1')!) as List), hasLength(2));
    final reopened = await AppStore.load();
    expect(reopened.cachedSchedule('6312', _friday), isNotNull);
    expect(reopened.cachedSchedule('6312', next), isNotNull);
    expect(reopened.settings.themeMode, 2);
    reopened.dispose();
  });

  test(
    'лимит 400 действует и при восстановлении старого большого кэша',
    () async {
      SharedPreferences.setMockInitialValues({
        'sched_v1': jsonEncode(
          List.generate(420, (i) => _saved(addDays(_friday, i)).toJson()),
        ),
      });
      final reopened = await AppStore.load();
      expect(reopened.schedulesFor('6312'), hasLength(400));
      expect(reopened.cachedSchedule('6312', _friday), isNull);
      expect(reopened.cachedSchedule('6312', addDays(_friday, 419)), isNotNull);
      reopened.dispose();
    },
  );
}
