import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/logic/schedule/schedule_service.dart';

void main() {
  test('Дата Минска, границы 13:30 и 16:00 и смена года', () {
    for (final day in [
      DateTime(2027, 1, 1),
      DateTime(2026, 12, 5),
      DateTime(2026, 12, 7),
    ]) {
      final eve = addDays(day, -1);
      expect(
        publicationDeadline(day).toUtc(),
        DateTime.utc(eve.year, eve.month, eve.day, 13),
      );
      expect(
        unpublishedDay(day, minskInstant(eve, 809)).status,
        DayStatus.notPublished,
      );
      for (final minute in [810, 959]) {
        expect(
          unpublishedDay(day, minskInstant(eve, minute)).reason,
          RestReason.possible,
        );
      }
      final deadline = minskInstant(eve, 960);
      expect(
        unpublishedDay(day, deadline).reason,
        day.weekday == 6 ? RestReason.saturdayNoLessons : RestReason.deadline,
      );
      expect(defaultRestReason(day, hasSlots: false, now: deadline), isNull);
      expect(
        defaultRestReason(
          day,
          hasSlots: true,
          now: deadline,
          unpublished: true,
        ),
        isNull,
      );
      expect(
        unpublishedDay(day, minskInstant(day, 1440)).status,
        DayStatus.archiveUnavailable,
      );
      expect(
        crossedPublicationBoundary(day, minskInstant(eve, 959), deadline),
        isTrue,
      );
    }
  });
  test('Сохранённые пары важнее воскресенья', () {
    final sunday = DateTime(2026, 12, 6);
    expect(defaultRestReason(sunday, hasSlots: false), RestReason.sunday);
    expect(defaultRestReason(sunday, hasSlots: true), isNull);
  });
}
