import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/widget_refresh.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'Кнопка виджета передаёт только текущую или следующую минскую дату',
    () {
      final now = DateTime.utc(2026, 12, 31, 20, 58);
      WidgetRefreshRequest? parse(String date, [String id = 'test-A9']) =>
          WidgetRefreshRequest.parse({'day': date, 'requestId': id}, now);
      expect(parse('2026-12-31')?.key, 'widgetRefreshResult:2026-12-31');
      expect(parse('2027-01-01')?.result('updated'), {
        'requestId': 'test-A9',
        'day': '2027-01-01',
        'status': 'updated',
      });
      expect(parse('2027-01-02'), isNull);
      expect(parse('2026-12-30'), isNull);
      expect(parse('2026-12-32'), isNull);
      expect(parse('2026-12-31', '../bad'), isNull);
    },
  );

  test('Ошибка, отсутствие и подтверждение не подменяют друг друга', () {
    expect(
      widgetRefreshStatus(const DayState(DayStatus.ok), changed: true),
      'updated',
    );
    expect(
      widgetRefreshStatus(const DayState(DayStatus.ok), changed: false),
      'unchanged',
    );
    expect(
      widgetRefreshStatus(
        const DayState(DayStatus.notPublished),
        changed: false,
      ),
      'unavailable',
    );
    expect(
      widgetRefreshStatus(
        const DayState(DayStatus.ok, fromCache: true, showNote: true),
        changed: false,
      ),
      'error',
    );
    expect(
      widgetRefreshStatus(const DayState(DayStatus.offline), changed: false),
      'error',
    );
  });

  test('Устаревший запрос не начинает новый сетевой обмен', () {
    final now = DateTime(2026, 12, 31, 12);
    final input = {
      'day': '2026-12-31',
      'requestId': 'a9',
      'requestedAt': now
          .subtract(const Duration(seconds: 61))
          .millisecondsSinceEpoch,
    };
    expect(WidgetRefreshRequest.parse(input, now), isNull);
    input['requestedAt'] = now.millisecondsSinceEpoch;
    expect(WidgetRefreshRequest.parse(input, now), isNotNull);
  });

  test(
    'Контейнер WidgetKit получает календарь, звонки и никаких записей',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final day = DateTime(2026, 12, 31);
      final fetched = DateTime(2026, 12, 31, 10);
      final empty = iosWidgetRefreshConfig(store, fetched);
      expect(empty['group'], isNull);
      expect(empty['days'], isEmpty);

      store.settings.group = '0000';
      store.settings.onboarded = true;
      store.setBellProfile(
        kBellWeek,
        const BellProfile(slots: {1: BellSlot(start: 510, end: 600)}),
      );
      store.putSchedule(
        DaySchedule(
          date: day,
          group: '0000',
          fetchedAt: fetched,
          slots: const [],
        ),
      );
      final config = iosWidgetRefreshConfig(store, fetched);
      expect(config.keys.toSet(), {
        'schema',
        'epoch',
        'group',
        'rooms',
        'times',
        'more',
        'highlight',
        'days',
      });
      final days = config['days'] as List<Map<String, Object?>>;
      expect(days.map((day) => day['date']), [
        '2026-12-31',
        '2027-01-01',
        '2027-01-02',
        '2027-01-03',
        '2027-01-04',
      ]);
      expect(days.first['bells'], isNotEmpty);
      expect(days.first['baseFetchMs'], fetched.millisecondsSinceEpoch);
      expect(
        days.first['dayEndMs'],
        DateTime.utc(2026, 12, 31, 21).millisecondsSinceEpoch,
      );
    },
  );
}
