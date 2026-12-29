import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/schedule_cache.dart';

DaySchedule schedule(int day, {String group = '6312'}) => DaySchedule(
  date: DateTime(2026, 11, day),
  group: group,
  slots: const [],
  fetchedAt: DateTime(2026, 11, day),
);

void main() {
  test('hydration replaces duplicate days without changing eviction order', () {
    final cache = ScheduleCache(2);
    final first = schedule(1);
    final replacement = schedule(1);
    final second = schedule(2);
    final third = schedule(3);
    for (final day in [first, second, replacement, third]) {
      cache.seed(day);
    }
    expect(cache.values, [replacement, second, third]);
    cache.trim();
    expect(cache.values, [second, third]);
    expect(cache.read(first.group, first.date), isNull);
  });

  test(
    'only visit and put update order; records retain their exact identity',
    () {
      final cache = ScheduleCache(2);
      final first = schedule(1);
      final second = schedule(2);
      final third = schedule(3);
      cache
        ..put(first)
        ..put(second);
      expect(cache.read(first.group, first.date), same(first));
      expect(cache.values, [first, second]);
      expect(cache.visit(first.group, first.date), same(first));
      cache.put(third);
      expect(cache.values, [first, third]);
      expect(cache.read(second.group, second.date), isNull);
      expect(cache.visit('unknown', first.date), isNull);
      expect(cache.values, [first, third]);
    },
  );

  test('a positive publication suppresses stale missing observations', () {
    final cache = ScheduleCache(2);
    final first = schedule(1);
    final other = schedule(1, group: '6313');
    final observed = DateTime(2026, 11, 1, 8);
    expect(
      cache.recordPublicationCheck(first.group, first.date, observed),
      isTrue,
    );
    expect(
      cache.recordPublicationCheck(first.group, first.date, observed),
      isFalse,
    );
    expect(
      cache.recordPublicationCheck(
        first.group,
        first.date,
        observed.subtract(const Duration(minutes: 1)),
      ),
      isFalse,
    );
    expect(cache.missingPublication(first.group, first.date), observed);
    cache.put(first);
    expect(cache.missingPublication(first.group, first.date), isNull);
    expect(
      cache.recordPublicationCheck(first.group, first.date, observed),
      isFalse,
    );
    expect(
      cache.recordPublicationCheck(other.group, other.date, observed),
      isTrue,
    );
    expect(cache.recordPublicationCheck(other.group, other.date, null), isTrue);
    expect(
      cache.recordPublicationCheck(other.group, other.date, null),
      isFalse,
    );
  });

  test(
    'missing observations are independently bounded and never serialized',
    () {
      final cache = ScheduleCache(2);
      final observed = DateTime(2026, 11, 5);
      for (final day in [1, 2, 3]) {
        final current = schedule(day);
        expect(
          cache.recordPublicationCheck(current.group, current.date, observed),
          isTrue,
        );
      }
      expect(cache.missingPublication('6312', schedule(1).date), isNull);
      expect(cache.missingPublication('6312', schedule(2).date), observed);
      expect(cache.values, isEmpty);
      final restored = schedule(4, group: '6313');
      cache.restore([restored]);
      cache.clearMissing();
      expect(cache.forGroup('6313'), [restored]);
      expect(cache.forGroup('6312'), isEmpty);
      expect(cache.missingPublication('6312', schedule(2).date), isNull);
    },
  );

  test('seeded operation trace matches the former map semantics', () {
    const capacity = 4;
    final cache = ScheduleCache(capacity);
    final oldDays = <(String, int), DaySchedule>{};
    final oldMissing = <(String, int), DateTime>{};
    final random = Random(1977);
    (String, int) key(DaySchedule day) => (day.group, day.date.day);
    final groups = ['6312', '6313'];
    for (var frame = 0; frame < 1000; frame++) {
      final day = schedule(
        random.nextInt(8) + 1,
        group: groups[random.nextInt(groups.length)],
      );
      final k = key(day);
      final observation = DateTime(2026, 11, 1, random.nextInt(12));
      switch (random.nextInt(6)) {
        case 0:
          oldMissing.remove(k);
          oldDays.remove(k);
          oldDays[k] = day;
          if (oldDays.length > capacity) oldDays.remove(oldDays.keys.first);
          cache.put(day);
        case 1:
          final previous = oldDays.remove(k);
          if (previous != null) oldDays[k] = previous;
          expect(cache.visit(day.group, day.date), same(previous));
        case 2:
          expect(cache.read(day.group, day.date), same(oldDays[k]));
        case 3:
          final last = oldMissing[k];
          var changed = false;
          if (!oldDays.containsKey(k) &&
              (last == null || observation.isAfter(last))) {
            oldMissing[k] = observation;
            if (oldMissing.length > capacity) {
              oldMissing.remove(oldMissing.keys.first);
            }
            changed = true;
          }
          expect(
            cache.recordPublicationCheck(day.group, day.date, observation),
            changed,
          );
        case 4:
          expect(
            cache.recordPublicationCheck(day.group, day.date, null),
            oldMissing.remove(k) != null,
          );
        case 5:
          oldMissing.clear();
          cache.clearMissing();
      }
      expect(
        cache.values,
        orderedEquals(oldDays.values),
        reason: 'frame $frame',
      );
      for (final group in groups) {
        expect(
          cache.forGroup(group),
          oldDays.values.where((value) => value.group == group),
        );
        for (var d = 1; d <= 8; d++) {
          expect(
            cache.missingPublication(group, DateTime(2026, 11, d)),
            oldMissing[(group, d)],
          );
        }
      }
    }
  });
}
