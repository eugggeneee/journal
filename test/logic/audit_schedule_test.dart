import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

class Source extends ScheduleService {
  int calls = 0;
  FetchResult answer = const FetchResult(FetchStatus.offline);
  @override
  Future<FetchResult> fetch(DateTime date, String group) async {
    calls++;
    return answer;
  }

  @override
  Future<FetchResult> download(DateTime date) async {
    calls++;
    if (calls == 1) throw TimeoutException('first');
    return FetchResult(
      FetchStatus.ok,
      page: ParsedPage(
        rows: [
          ParsedRow(
            calls == 2 ? '0000' : '1234',
            1,
            const LessonEntry(subject: 'Тест', room: '', teacher: ''),
          ),
        ],
        headerDates: {
          if (calls != 2)
            '${two(date.day)}.${two(date.month)}.${two(date.year % 100)}',
        },
        hasText: true,
      ),
    );
  }
}

void main() {
  final day = DateTime(2030, 12, 9);
  test('посещение архива защищает его при вытеснении и перезапуске', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.setGroup('1234');
    final source = Source();
    final repo = ScheduleRepo(store, service: source, clock: () => day);
    DateTime date(int i) =>
        day.subtract(Duration(days: AppStore.maxCached - i));
    void add(int i) => store.putSchedule(
      DaySchedule(date: date(i), group: '1234', slots: [], fetchedAt: day),
      deferCacheWrite: true,
    );
    for (int i = 0; i < AppStore.maxCached; i++) {
      add(i);
    }
    expect((await repo.load(date(0))).fromCache, isTrue);
    expect(source.calls, 0);
    add(AppStore.maxCached);
    store.flushScheduleCache();
    final restored = await AppStore.load();
    expect(restored.cachedSchedule('1234', date(0)), isNotNull);
    expect(restored.cachedSchedule('1234', date(1)), isNull);
  });

  test('выбор группы пропускает сбой и день без даты', () async {
    final source = Source();
    expect((await source.listGroups()).groups, ['1234']);
    expect(source.calls, 3);
  });
  test('нет даты, смешанный заголовок и прошлый год отклонены', () {
    for (final dates in [
      <String>{},
      {'09.12.30', '10.12.30'},
      {'09.12.29'},
    ]) {
      expect(
        ScheduleService.pageMatchesDate(
          ParsedPage(rows: [], headerDates: dates, hasText: true),
          day,
        ),
        isFalse,
      );
    }
  });
  test(
    'будущий кэш не блокирует сеть, ошибочные строки не заменяют снимок',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.setGroup('1234');
      final source = Source();
      final repo = ScheduleRepo(store, service: source, clock: () => day);
      LessonSlot slot(int n) => LessonSlot(
        number: n,
        entries: const [LessonEntry(subject: 'Тест', room: '', teacher: '')],
      );
      source.answer = FetchResult(
        FetchStatus.ok,
        slots: [slot(1)],
        dateVerified: false,
      );
      expect((await repo.load(day)).schedule, isNull);
      final original = DaySchedule(
        date: day,
        group: '1234',
        slots: [slot(1)],
        fetchedAt: day.add(const Duration(minutes: 3)),
      );
      store.putSchedule(original);
      for (final n in [0, 8]) {
        source.answer = FetchResult(FetchStatus.ok, slots: [slot(1), slot(n)]);
        expect((await repo.load(day)).schedule, same(original));
      }
      expect(source.calls, 3);
      expect(store.cachedSchedule('1234', day), same(original));
    },
  );
}
