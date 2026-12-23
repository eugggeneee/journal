import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/ui/settings/settings_pages.dart';

void main() {
  test('Все числа: 0, 1, 2–4, 5, 11–14 и десятки; пар, задач, часов, дней, отметок', () {
    for (final (base, index) in [
      (0, 2),
      (1, 0),
      (2, 1),
      (3, 1),
      (4, 1),
      (5, 2),
      (10, 2),
      (11, 2),
      (12, 2),
      (13, 2),
      (14, 2),
      (19, 2),
      (20, 2),
      (21, 0),
      (22, 1),
      (23, 1),
      (24, 1),
      (25, 2),
      (99, 2),
    ]) {
      for (final offset in [0, 100, 1000])
        for (final sign in [-1, 1]) {
          final n = (base + offset) * sign;
          for (final entry in <(String Function(int), List<String>)>[
            (pairsText, ['пара', 'пары', 'пар']),
            (tasksText, ['задание', 'задания', 'заданий']),
            (gradesText, ['отметка', 'отметки', 'отметок']),
            (hoursText, ['час', 'часа', 'часов']),
            (daysText, ['день', 'дня', 'дней']),
            (subjectsText, ['предмет', 'предмета', 'предметов']),
            (absencesText, ['пропуск', 'пропуска', 'пропусков']),
          ]) {
            expect(entry.$1(n), '$n ${entry.$2[index]}');
          }
        }
    }
    expect(hoursRemaining(21), 'остался 21 час');
    expect(hoursRemaining(11), 'осталось 11 часов');
    expect(hoursMissed(1), '1 час пропущен');
    expect(hoursMissed(22), '22 часа пропущено');
  });
  test('Числительное в дробях не определяется последней видимой цифрой', () {
    for (final (n, expected) in [
      (.5, '0,5 пары'),
      (1.0, '1 пара'),
      (1.01, '1,01 пары'),
      (2.5, '2,5 пары'),
      (11.9, '11,9 пары'),
      (-21.11, '-21,11 пары'),
    ]) {
      expect(pairsText(n), expected);
    }
    expect(() => pairsText(double.nan), throwsArgumentError);
    expect(() => pairsText(double.infinity), throwsArgumentError);
  });
  test('В настройках звонков отображается количество занятий, а не порядковый номер', () {
    for (int n = 1; n <= 7; n++) {
      final settings = Settings();
      settings.bells[kBellWeek] = BellProfile(
        slots: {
          for (int i = 1; i <= n; i++)
            i: BellSlot(start: 500 + i * 60, end: 555 + i * 60),
        },
      );
      expect(bellsSummary(settings), contains('будни: ${pairsText(n)}'));
    }
  });
}
