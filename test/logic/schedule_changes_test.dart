import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_changes.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _a = LessonEntry(subject: 'Математика', room: '302', teacher: 'А. Бета');
const _b = LessonEntry(subject: 'Математика', room: '214', teacher: 'А. Бета');
const _c = LessonEntry(subject: 'Математика', room: '214', teacher: 'В. Гамма');

LessonSlot _pair(int number, List<LessonEntry> entries) =>
    LessonSlot(number: number, entries: entries);

final _date = DateTime(2030, 12, 9); // Monday.
const _group = '6312';

DaySchedule _schedule(
  List<LessonSlot> slots, {
  int minute = 0,
  String group = _group,
  DateTime? date,
}) => DaySchedule(
  date: date ?? _date,
  group: group,
  slots: slots,
  fetchedAt: _date.add(Duration(minutes: minute)),
);

class _Service extends ScheduleService {
  late FetchResult next;

  @override
  Future<FetchResult> fetch(DateTime date, String group) async => next;
}

void main() {
  test('per-pair diff is sorted and compares full subgroup rows', () {
    final old = [
      _pair(3, [_a]),
      _pair(1, [_a, _b]),
      _pair(2, [_a]),
    ];
    final current = [
      _pair(4, [_a]),
      _pair(2, [_c]),
      _pair(1, [_b, _a]),
    ];
    final diff = compareScheduleSlots(old, current);
    expect(diff.map((item) => item.number), [2, 3, 4]);
    expect(diff[0].before?.entries.single, _a);
    expect(diff[0].after?.entries.single, _c);
    expect(diff[1].after, isNull);
    expect(diff[2].before, isNull);
    const layoutOnly = LessonEntry(
      subject: ' МАТЕМАТИКА ',
      room: ' 302',
      teacher: 'А.  Бета',
    );
    expect(
      compareScheduleSlots(
        [
          _pair(1, [_a]),
        ],
        [
          _pair(1, [layoutOnly]),
        ],
      ),
      isEmpty,
    );
  });

  test('separates date/group and refuses an older snapshot', () {
    final initial = _schedule([
      _pair(1, [_a]),
    ], minute: 1);
    expect(recordVerifiedSchedule(initial, null).previousSlots, isNull);
    expect(
      recordVerifiedSchedule(
        _schedule(
          [
            _pair(1, [_b]),
          ],
          group: '6313',
          minute: 2,
        ),
        initial,
      ).previousSlots,
      isNull,
    );
    expect(
      recordVerifiedSchedule(
        _schedule(
          [
            _pair(1, [_b]),
          ],
          date: _date.add(const Duration(days: 1)),
          minute: 2,
        ),
        initial,
      ).previousSlots,
      isNull,
    );
    expect(
      recordVerifiedSchedule(
        _schedule([
          _pair(1, [_b]),
        ]),
        initial,
      ),
      same(initial),
    );
  });

  test(
    'valid empty baseline differs from missing; migration is compatible',
    () {
      final empty = _schedule(const []);
      final addition = recordVerifiedSchedule(
        _schedule([
          _pair(1, [_b]),
        ], minute: 1),
        empty,
      );
      expect(addition.previousSlots, isEmpty);
      expect(
        compareScheduleSlots(
          addition.previousSlots!,
          addition.slots,
        ).single.before,
        isNull,
      );
      final legacy = addition.toJson()..remove('previousSlots');
      expect(DaySchedule.tryFromJson(legacy)?.previousSlots, isNull);
      final corrupt = addition.toJson()..['previousSlots'] = [false];
      final valid = DaySchedule.tryFromJson(corrupt);
      expect(valid?.slots.single.entries.single, _b);
      expect(valid?.previousSlots, isNull);
    },
  );

  test(
    'repository only compares verified success and persists last difference',
    () async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup(_group);
      final service = _Service();
      final repo = ScheduleRepo(store, service: service);

      Future<DayState> read(FetchResult result) {
        service.next = result;
        return repo.load(_date, force: true);
      }

      final unverifiedFirst = await read(
        FetchResult(
          FetchStatus.ok,
          slots: [
            _pair(1, [_c]),
          ],
          dateVerified: false,
        ),
      );
      expect(unverifiedFirst.schedule?.previousSlots, isNull);
      expect(store.cachedSchedule(_group, _date), isNull);

      final first = await read(
        FetchResult(
          FetchStatus.ok,
          slots: [
            _pair(1, [_a]),
          ],
        ),
      );
      expect(first.schedule?.previousSlots, isNull);
      final updated = await read(
        FetchResult(
          FetchStatus.ok,
          slots: [
            _pair(1, [_b]),
          ],
        ),
      );
      expect(updated.schedule?.slots.single.entries.single, _b);
      expect(updated.schedule?.previousSlots?.single.entries.single, _a);
      final identicalRead = await read(
        FetchResult(
          FetchStatus.ok,
          slots: [
            _pair(1, [_b]),
          ],
        ),
      );
      expect(identicalRead.schedule?.previousSlots?.single.entries.single, _a);
      for (final result in [
        const FetchResult(FetchStatus.offline),
        const FetchResult(FetchStatus.notPublished),
        const FetchResult(FetchStatus.noGroup),
        const FetchResult(FetchStatus.error),
        FetchResult(
          FetchStatus.ok,
          slots: [
            _pair(1, [_c]),
          ],
          dateVerified: false,
        ),
      ]) {
        final fallback = await read(result);
        expect(fallback.schedule?.slots.single.entries.single, _b);
        expect(fallback.schedule?.previousSlots?.single.entries.single, _a);
      }

      await Future<void>.delayed(Duration.zero);
      store.flushScheduleCache();
      await Future<void>.delayed(Duration.zero);
      final reopened = await AppStore.load();
      addTearDown(reopened.dispose);
      final saved = reopened.cachedSchedule(_group, _date)!;
      expect(saved.slots.single.entries.single, _b);
      expect(saved.previousSlots?.single.entries.single, _a);

      final removed = await read(const FetchResult(FetchStatus.ok, slots: []));
      expect(removed.schedule?.slots, isEmpty);
      expect(removed.schedule?.previousSlots?.single.entries.single, _b);
      final emptyAgain = await read(
        const FetchResult(FetchStatus.ok, slots: []),
      );
      expect(emptyAgain.schedule?.previousSlots?.single.entries.single, _b);
    },
  );
}
