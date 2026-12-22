import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/forecast.dart';
import 'package:journal/logic/grade_balance.dart';
import 'package:journal/logic/grade_calculator.dart';
import 'package:journal/logic/stats.dart';

void main() {
  Grade mark(String id, int value, [String kind = '']) => Grade(
    id: id,
    date: DateTime(2026, 12, 1),
    value: value,
    subject: 'Алгебра',
    kind: kind,
  );
  test('Текущие образуют один компонент, каждую ОКР считаем отдельно', () {
    final current = [mark('1', 4), mark('2', 8, 'Контрольная')];
    final first = mark('3', 10, Grade.okrKind);
    final second = mark('4', 5, ' окр ');
    expect(GradeBalance.of([]).average, isNull);
    expect(GradeBalance.of(current).average, 6);
    expect(GradeBalance.of([first, second]).average, 7.5);
    expect(GradeBalance.of([...current, first]).average, 8);
    final grades = [...current, first, second];
    final stats = GradeStats.of(grades.reversed.toList());
    expect(stats.average, 7);
    expect(stats.subjects.single.average, 7);
    expect(stats.subjects.single.lastImpact, -1);
    expect(stats.count, 4);
    expect(fmtApproxAvg(stats.average!), '≈ 7,00');
    expect(mark('5', 8, 'Обязательная контрольная работа').isOkr, isTrue);
    expect(Grade.tryFromJson(first.toJson())!.isOkr, isTrue);
    expect(mark('6', 8, 'Контрольная').isOkr, isFalse);
  });
  test('Опубликованное округление не влияет на формулу и прогноз', () {
    final b = GradeBalance.of([
      mark('1', 5),
      mark('2', 6),
      mark('3', 6),
      mark('4', 9, 'ОКР'),
    ]);
    expect(b.average, closeTo((17 / 3 + 9) / 2, 1e-12));
    final result = GradeCalculator.fromBalance(
      b,
      targetHundredths: 788,
      futureCount: 1,
    );
    expect(result.plans, isEmpty);
    expect(result.maximumAverage, 7.875);
    expect(result.minimumTens, 2);
    final forecast = Forecast.fromBalance(b, 8);
    expect(forecast.count, 2);
    expect(forecast.value, 9);
  });
  test('Только ОКР: первая текущая создаёт новый компонент, а не вес 0', () {
    final b = GradeBalance.of([mark('1', 4, 'ОКР')]);
    final can = GradeCalculator.fromBalance(
      b,
      targetHundredths: 700,
      futureCount: 1,
    );
    expect(can.plans.single.average, 7);
    expect(can.plans.single.groups.single.grade, 10);
    expect(can.minimumTens, 1);
    final cannot = GradeCalculator.fromBalance(
      b,
      targetHundredths: 701,
      futureCount: 999,
    );
    expect(cannot.plans, isEmpty);
    expect(cannot.minimumTens, isNull);
    expect(Forecast.fromBalance(b, 8).possible, isFalse);
    expect(
      GradeCalculator.fromBalance(
        b,
        targetHundredths: 400,
        futureCount: 1,
      ).minimumTens,
      0,
    );
  });
}
