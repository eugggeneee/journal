import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CountingService extends ScheduleService {
  _CountingService({this.pending});

  final Completer<FetchResult>? pending;
  int calls = 0;

  @override
  Future<FetchResult> fetch(DateTime date, String group) async {
    calls++;
    if (pending != null) return pending!.future;
    return const FetchResult(FetchStatus.notPublished);
  }
}

void main() {
  late AppStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
  });

  test('воскресенье без кэша не создаёт сетевой запрос', () async {
    final service = _CountingService();
    final repo = ScheduleRepo(store, service: service);

    final state = await repo.load(DateTime(2030, 12, 8), force: true);

    expect(state.status, DayStatus.dayOff);
    expect(state.reason, RestReason.sunday);
    expect(service.calls, 0);
  });

  test(
    'Только подтверждённое отсутствие сохраняется для группы и даты',
    () async {
      final day = DateTime(2030, 12, 9);
      final checked = DateTime.utc(2030, 12, 8, 13);
      Future<DayState> result(FetchResult value) {
        final pending = Completer<FetchResult>()..complete(value);
        return ScheduleRepo(
          store,
          service: _CountingService(pending: pending),
          clock: () => checked,
        ).load(day);
      }

      const missing = FetchResult(FetchStatus.notPublished);
      for (final failure in [
        const FetchResult(FetchStatus.notPublished, dateVerified: false),
        const FetchResult(FetchStatus.offline),
        const FetchResult(FetchStatus.error),
        const FetchResult(FetchStatus.noGroup),
      ]) {
        expect((await result(missing)).reason, RestReason.deadline);
        expect(store.missingPublication('6312', day), checked);
        expect(store.cachedSchedule('6312', day), isNull);
        expect((await result(failure)).status, isNot(DayStatus.dayOff));
        expect(store.missingPublication('6312', day), isNull);
      }
      await result(missing);
      store.setGroup('6313');
      store.setGroup('6312');
      expect(store.missingPublication('6312', day), isNull);
    },
  );

  test('предзагрузка пропускает воскресенье', () async {
    final service = _CountingService();
    final repo = ScheduleRepo(store, service: service);

    await repo.prefetch(days: 6, force: true, respectSetting: false);

    expect(service.calls, 6);
  });

  test('force не создаёт второй запрос той же даты', () async {
    final pending = Completer<FetchResult>();
    final service = _CountingService(pending: pending);
    final repo = ScheduleRepo(store, service: service);
    final date = DateTime(2030, 12, 9);

    final first = repo.load(date);
    final forced = repo.load(date, force: true);
    expect(identical(first, forced), isTrue);
    pending.complete(const FetchResult(FetchStatus.notPublished));

    final states = await Future.wait([first, forced]);
    expect(states[0].status, DayStatus.notPublished);
    expect(states[1].status, DayStatus.notPublished);
    expect(service.calls, 1);
  });
}
