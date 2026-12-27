import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/logic/widget_refresh.dart';

void main() {
  test('граница минуты устройства учитывает миллисекунды и микросекунды', () {
    final before = DateTime.utc(2026, 12, 27, 20, 59, 59, 999, 999);
    expect(nextDeviceMinuteTick(before), const Duration(microseconds: 1));
    final millis = DateTime.utc(2026, 12, 27, 20, 59, 59, 999);
    expect(
      nextDeviceMinuteTick(millis.toLocal()),
      const Duration(milliseconds: 1),
    );
    final after = before.add(const Duration(microseconds: 1));
    expect(nextDeviceMinuteTick(after), const Duration(seconds: 5));
    expect(sameInstantMinute(before, millis.toLocal()), isTrue);
    expect(sameInstantMinute(before, after), isFalse);
    final college = minskClock(before);
    expect(college.millisecond, 999);
    expect(college.microsecond, 999);
    expect(ymd(studyDay(after)), '2026-12-28');
  });

  test('общие с Kotlin и Swift границы времени колледжа', () {
    final cases = File('test/fixtures/study_clock.csv').readAsLinesSync();
    expect(cases, hasLength(48));
    for (final line in cases) {
      final item = line.split(',');
      final instant = DateTime.fromMillisecondsSinceEpoch(int.parse(item[0]));
      final day = studyDay(instant);
      expect(ymd(day), item[1]);
      expect(ymd(addDays(day, 1)), item[2]);
      expect(minskInstant(day, int.parse(item[3])), instant);
    }
  });

  test('Полночь колледжа не зависит от смещения устройства и DST', () {
    for (final date in [
      '2026-01-15',
      '2026-07-15',
      '2026-03-29',
      '2026-10-25',
      '2026-03-08',
      '2026-11-01',
    ]) {
      final day = DateTime.parse(date);
      final midnight = DateTime.utc(day.year, day.month, day.day - 1, 21);
      final before = midnight.subtract(const Duration(seconds: 1));
      expect(ymd(studyDay(before.toLocal())), ymd(addDays(day, -1)));
      expect(ymd(studyDay(midnight.toLocal())), date);
      expect(untilStudyMidnight(before.toLocal()), const Duration(seconds: 1));
      expect(
        minskInstant(day, 500).toUtc(),
        midnight.add(const Duration(minutes: 500)),
      );
      final input = {'day': ymd(addDays(day, 1)), 'requestId': 'one'};
      expect(WidgetRefreshRequest.parse(input, before.toLocal()), isNull);
      expect(WidgetRefreshRequest.parse(input, midnight.toLocal()), isNotNull);
    }
  });
}
