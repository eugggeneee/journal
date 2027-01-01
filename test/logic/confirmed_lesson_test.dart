import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/schedule/confirmed_lesson.dart';

void main() {
  final day = DateTime(2026, 12, 23);
  const a = LessonEntry(subject: 'История', room: '301', teacher: 'А');
  const b = LessonEntry(subject: 'Физика', room: '304', teacher: 'Б');
  const pair = LessonSlot(number: 2, entries: [a, b]);
  const bell = BellSlot(start: 620, end: 700, breakStart: 650, breakEnd: 660);
  const good = BellProfile(slots: {2: bell});
  LessonSlot? actual(
    int minute, {
    int lag = 0,
    String group = 'A',
    DateTime? cachedDay,
    List<LessonSlot> slots = const [pair],
    BellProfile profile = good,
  }) {
    final instant = minskInstant(day, minute);
    return confirmedLesson(
      instant: instant,
      group: group,
      bells: profile,
      schedule: DaySchedule(
        date: cachedDay ?? day,
        group: 'A',
        slots: slots,
        fetchedAt: instant.subtract(Duration(minutes: lag)),
      ),
    );
  }

  test('true at the verified bell, never during the break/after end; exact subgroups', () {
    for (var m = 0; m < 1440; m++) {
      final expected = m >= 620 && m < 650 || m >= 660 && m < 700;
      expect(
        actual(m),
        expected ? same(pair) : isNull,
        reason: 'Minsk minute $m',
      );
    }
    expect(actual(630)!.subjects, ['История', 'Физика']);
  });
  test(
    'wrong group/date, old/future data, missing/overlap and malformed slots',
    () {
      expect(actual(630, lag: 19), same(pair));
      expect(actual(630, lag: 20), isNull);
      expect(actual(630, lag: -1), isNull);
      expect(actual(630, group: 'B'), isNull);
      expect(actual(630, cachedDay: addDays(day, 1)), isNull);
      expect(actual(630, slots: []), isNull);
      expect(actual(630, slots: [pair, pair]), isNull);
      expect(actual(630, profile: const BellProfile()), isNull);
      expect(
        actual(
          630,
          profile: const BellProfile(
            slots: {2: BellSlot(start: 670, end: 600)},
          ),
        ),
        isNull,
      );
      expect(
        actual(
          630,
          profile: const BellProfile(
            slots: {2: BellSlot(start: 620, end: 700, breakStart: 640)},
          ),
        ),
        isNull,
      );
      const other = LessonSlot(number: 3, entries: [b]);
      expect(
        actual(
          630,
          slots: [pair, other],
          profile: const BellProfile(
            slots: {2: bell, 3: BellSlot(start: 600, end: 640)},
          ),
        ),
        isNull,
      );
      expect(
        actual(630, slots: [const LessonSlot(number: 2, entries: [])]),
        isNull,
      );
    },
  );
}
