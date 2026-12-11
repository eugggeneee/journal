import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bounded_http.dart';
import 'package:journal/logic/release_updates.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

final origin = Uri.parse('https://schedule.example.test/calendar/week');
const timeout = Duration(seconds: 2);
final day = DateTime(2026, 11, 18);
const entries = [
  LessonSlot(
    number: 1,
    entries: [
      LessonEntry(
        subject: 'Сохранённая математика',
        room: '101',
        teacher: 'Учитель',
      ),
    ],
  ),
];

Future<({int statusCode, List<int> bytes})> get(http.Client client) async =>
    await boundedGet(
      client,
      origin,
      timeout: timeout,
      maxBytes: 8,
      accept: 'text/plain',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final knownLength in [false, true]) {
    test(
      'лимит учитывает обычное тело, длина объявлена: $knownLength',
      () async {
        final client = MockClient.streaming((request, _) async {
          expect((request as http.AbortableRequest).followRedirects, isFalse);
          return http.StreamedResponse(
            Stream.fromIterable(['урок', 'А'].map(utf8.encode)),
            200,
            contentLength: knownLength ? 10 : null,
          );
        });
        await expectLater(get(client), throwsA(isA<RejectedResponse>()));
      },
    );
  }

  test('точный предел принимается и HTTPS на том же origin разрешён', () async {
    final requests = <Uri>[];
    final client = MockClient.streaming((request, _) async {
      requests.add(request.url);
      if (requests.length == 1) {
        return http.StreamedResponse(
          const Stream.empty(),
          302,
          headers: {'location': '/calendar/current'},
        );
      }
      return http.StreamedResponse(
        Stream.value(utf8.encode('урок')),
        200,
        contentLength: 8,
      );
    });
    final result = await get(client);
    expect(result.bytes.length, 8);
    expect(requests, [origin, origin.resolve('/calendar/current')]);
  });

  test('для иного origin запрос не отправляется', () async {
    final requests = <Uri>[];
    final client = MockClient.streaming((request, _) async {
      requests.add(request.url);
      return http.StreamedResponse(
        const Stream.empty(),
        302,
        headers: {'location': 'https://other.example.test/calendar'},
      );
    });
    await expectLater(get(client), throwsA(isA<RejectedResponse>()));
    expect(requests, [origin]);
  });

  test('бюджет и отказ доступа не удаляют сохранённое расписание', () async {
    final store = await AppStore.load();
    addTearDown(store.dispose);
    store.setGroup('6312');
    final saved = DaySchedule(
      date: day,
      group: '6312',
      slots: entries,
      fetchedAt: day,
    );
    store.putSchedule(saved);
    var request = 0;
    final service = ScheduleService(
      maxResponseBytes: 8,
      client: MockClient(
        (_) async => request++ == 0
            ? http.Response('Расписание группы', 200)
            : http.Response('', 403),
      ),
    );
    final repo = ScheduleRepo(store, service: service);
    for (var i = 0; i < 2; i++) {
      final result = await repo.load(day, force: true);
      expect(result.fromCache, isTrue);
      expect(result.schedule, same(saved));
      expect(result.note, isNotNull);
    }
    expect(store.cachedSchedule('6312', day), same(saved));
    expect(request, 2);
  });

  test(
    'исторический формат без заголовка доступен, но не заменяет точный кэш',
    () async {
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup('6312');
      final saved = DaySchedule(
        date: day,
        group: '6312',
        slots: entries,
        fetchedAt: day,
      );
      store.putSchedule(saved);
      final repo = ScheduleRepo(
        store,
        service: ScheduleService(
          client: MockClient(
            (_) async => http.Response.bytes(
              utf8.encode('<p>│6312│1│Математика│101│Учитель│</p>'),
              200,
            ),
          ),
        ),
      );
      final fallback = await repo.load(day, force: true);
      expect(fallback.schedule, same(saved));
      expect(fallback.note, contains('дату'));
      final date2 = DateTime(2026, 11, 19);
      final unconfirmed = await repo.load(date2);
      expect(unconfirmed.status, DayStatus.ok);
      expect(unconfirmed.schedule!.slots.single.subject, 'Математика');
      expect(unconfirmed.note, contains('дату'));
      expect(store.cachedSchedule('6312', date2), isNull);
    },
  );

  test(
    'неподходящий бюджет запроса релиза сохраняет ранее принятую версию',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('release.latest', '1.0.2');
      final releases = ReleaseUpdates(
        prefs,
        installed: '1.0.1',
        maxResponseBytes: 8,
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({
              'tag_name': 'v1.0.3',
              'draft': false,
              'prerelease': false,
            }),
            200,
          ),
        ),
      );
      addTearDown(releases.dispose);
      await releases.check();
      expect(releases.available, '1.0.2');
      expect(prefs.containsKey('release.checked'), isFalse);
    },
  );
}
