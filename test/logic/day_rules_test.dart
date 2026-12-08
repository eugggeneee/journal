import 'package:flutter_test/flutter_test.dart';
import 'package:journal/logic/schedule/day_rules.dart';

void main() {
  group('defaultRestReason', () {
    final sunday = DateTime(2026, 12, 6);
    final saturday = DateTime(2026, 12, 5);

    test('воскресенье — выходной в прошлом, сегодня и будущем', () {
      expect(defaultRestReason(sunday, hasSlots: false, now: DateTime(2026, 12, 7)), RestReason.sunday);
      expect(defaultRestReason(sunday, hasSlots: false, now: DateTime(2026, 12, 6, 12)), RestReason.sunday);
      expect(defaultRestReason(sunday, hasSlots: false, now: DateTime(2026, 12, 1)), RestReason.sunday);
    });

    test('суббота в прошлом — выходной', () {
      expect(defaultRestReason(saturday, hasSlots: false, now: DateTime(2026, 12, 6)), RestReason.saturdayNoLessons);
    });

    test('суббота до пятницы 18:00 ещё не опубликована', () {
      expect(defaultRestReason(saturday, hasSlots: false, now: DateTime(2026, 12, 4, 17, 59)), isNull);
    });

    test('суббота с пятницы 18:00 — выходной', () {
      expect(
        defaultRestReason(saturday, hasSlots: false, now: DateTime(2026, 12, 4, 18)),
        RestReason.saturdayNoLessons,
      );
    });

    test('кэш с парами имеет приоритет над календарным правилом', () {
      expect(defaultRestReason(sunday, hasSlots: true, now: DateTime(2026, 12, 6)), isNull);
      expect(defaultRestReason(saturday, hasSlots: true, now: DateTime(2026, 12, 4, 19)), isNull);
    });

    test('будний день не становится выходным автоматически', () {
      expect(defaultRestReason(DateTime(2026, 12, 7), hasSlots: false, now: DateTime(2026, 12, 8)), isNull);
    });
  });
}
