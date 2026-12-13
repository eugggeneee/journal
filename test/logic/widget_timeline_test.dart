import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/widget_timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2026, 11, 18);
  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings.group = '0000';
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
          2: BellSlot(start: 610, end: 710),
        },
      ),
    );
    store.putSchedule(
      DaySchedule(
        date: day,
        group: '0000',
        fetchedAt: day,
        slots: [
          for (int n = 1; n <= 2; n++)
            LessonSlot(
              number: n,
              entries: [
                LessonEntry(
                  subject: 'Предмет $n',
                  room: 'Аудитория $n',
                  teacher: 'Фамилия',
                ),
              ],
            ),
        ],
      ),
    );
  });
  tearDown(() => store.dispose());
  test('Перерыв, перемена и конец дня не требуют запуска приложения', () {
    final frames = widgetTimeline(store, day);
    WidgetCards at(int minute) =>
        frames.lastWhere(
              (f) =>
                  (f['at'] as int) <=
                  day.add(Duration(minutes: minute)).millisecondsSinceEpoch,
            )['cards']
            as WidgetCards;
    expect(at(499)['now']!.first, 'До первой пары');
    expect(at(500)['now']![1], '09:05');
    expect(at(545)['now']!.first, 'Перемена');
    expect(at(555)['now']!.first, 'Предмет 1');
    expect(at(600)['next']![1], 'Аудитория 2');
    expect(at(710)['now']!.first, 'Пары окончены');
    expect(at(1440)['now']!.first, 'Нет данных');
    expect(at(5760), isEmpty);
  });
  test('Скрытые данные не попадают в общий файл', () {
    store.tasks.add(
      Task(id: 'идентификатор', text: 'Личное задание', due: day),
    );
    store.setWidgets(rooms: false);
    final raw = jsonEncode(widgetTimeline(store, day));
    for (final text in [
      'Личное задание',
      'идентификатор',
      'Фамилия',
      'Аудитория',
    ]) {
      expect(raw, isNot(contains(text)));
    }
    store.setWidgets(personal: true);
    expect(jsonEncode(widgetTimeline(store, day)), contains('Личное задание'));
  });
}
