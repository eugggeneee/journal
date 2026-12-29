import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/schedule/schedule_validation.dart';

LessonSlot slot(int number, List<String> subjects) => LessonSlot(
  number: number,
  entries: [
    for (final subject in subjects)
      LessonEntry(subject: subject, room: '', teacher: ''),
  ],
);

void main() {
  test(
    'published empty, noncontiguous and multiple subgroup slots are valid',
    () {
      expect(validScheduleSlots([]), isTrue);
      expect(
        validScheduleSlots([
          slot(kMaxPairs, ['Физика']),
          slot(1, ['Математика', 'Математика']),
        ]),
        isTrue,
      );
    },
  );

  test('each malformed slot and duplicate is rejected without coercion', () {
    for (final slots in [
      [
        slot(0, ['Физика']),
      ],
      [
        slot(-1, ['Физика']),
      ],
      [
        slot(kMaxPairs + 1, ['Физика']),
      ],
      [
        slot(1, ['Физика']),
        slot(1, ['Математика']),
      ],
      [slot(1, [])],
      [
        slot(1, ['']),
      ],
      [
        slot(1, ['Физика', ' \t\n']),
      ],
    ]) {
      expect(validScheduleSlots(slots), isFalse);
    }
  });
}
