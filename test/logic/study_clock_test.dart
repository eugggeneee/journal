import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/logic/widget_refresh.dart';

void main() {
  test('Полночь колледжа не зависит от смещения устройства и DST', () {
    for (final date in ['2026-01-15', '2026-07-15', '2026-03-29', '2026-10-25', '2026-03-08', '2026-11-01']) {
      final day = DateTime.parse(date);
      final midnight = DateTime.utc(day.year, day.month, day.day - 1, 21);
      final before = midnight.subtract(const Duration(seconds: 1));
      expect(ymd(studyDay(before.toLocal())), ymd(addDays(day, -1)));
      expect(ymd(studyDay(midnight.toLocal())), date);
      expect(untilStudyMidnight(before.toLocal()), const Duration(seconds: 1));
      expect(minskInstant(day, 500).toUtc(), midnight.add(const Duration(minutes: 500)));
      final input = {'day': ymd(addDays(day, 1)), 'requestId': 'one'};
      expect(WidgetRefreshRequest.parse(input, before.toLocal()), isNull);
      expect(WidgetRefreshRequest.parse(input, midnight.toLocal()), isNotNull);
    }
  });
}
