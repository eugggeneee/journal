import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/grade_balance.dart';
import 'package:journal/logic/grade_calculator.dart';

GradeBalance balance(List<int> current, List<int> okr) => GradeBalance.of([
  for (final (kind, values) in [('', current), ('ОКР', okr)])
    for (final value in values)
      Grade(
        id: 'test',
        date: DateTime(2026),
        subject: 'Алгебра',
        value: value,
        kind: kind,
      ),
]);

List<int> expand(List<GradeGroup> groups) => [
  for (final g in groups) ...List.filled(g.count, g.grade),
];

void main() {
  test('отдельно меняем планируемые ОКР, не теряя уже внесённые', () {
    final b = balance([6, 8], [5]);
    GradeCalculator plan(int c, int e) => GradeCalculator.fromBalance(
      b,
      targetHundredths: 710,
      futureCount: c,
      futureOkrCount: e,
    );
    expect(plan(2, 0).plans, isEmpty);
    expect(plan(2, 0).minimumTens, 6);
    final onlyOkr = plan(0, 1);
    expect(onlyOkr.maximumAverage, closeTo(22 / 3, 1e-12));
    expect(onlyOkr.currentAverage, 6);
    expect(onlyOkr.plans.single.groups, isEmpty);
    expect(expand(onlyOkr.plans.single.okrGroups), [10]);
    expect(onlyOkr.minimumTens, 0);
    final mix = plan(2, 1);
    expect(mix.plans, hasLength(3));
    for (final p in mix.plans) {
      final c = expand(p.groups), e = expand(p.okrGroups);
      expect(c, hasLength(2));
      expect(e, hasLength(1));
      final sum = 14 + c.reduce((a, b) => a + b);
      final numerator = sum + 4 * (5 + e.single);
      expect(numerator * 100 >= 710 * 12, isTrue);
      expect(p.average, numerator / 12);
    }
    expect(b.count, 3);
  });

  test('курсовая — одиночный фиксированный компонент, не оценка за ОКР', () {
    final b = balance([7, 8], [5]);
    final r = GradeCalculator.fromBalance(
      b,
      targetHundredths: 650,
      futureCount: 0,
      futureOkrCount: 1,
      courseMark: 6,
    );
    expect(r.currentAverage, 6.25);
    expect(r.maximumAverage, (7.5 + 5 + 6 + 10) / 4);
    expect(
      r.plans.every((p) => p.groups.isEmpty && expand(p.okrGroups).single >= 8),
      isTrue,
    );
    expect(r.plans, hasLength(3));
    final threshold = GradeCalculator.fromBalance(
      b,
      targetHundredths: 651,
      futureCount: 0,
      futureOkrCount: 1,
    );
    expect(
      expand(threshold.plans.first.okrGroups).single,
      8,
    ); // (7,5+5+7)/3 = 6,5 < 6,51
  });

  test('общий предмет: все отметки включая ОКР имеют одинаковый вес', () {
    final b = balance([6, 8], [10]);
    final r = GradeCalculator.fromBalance(
      b,
      targetHundredths: 801,
      futureCount: 1,
      futureOkrCount: 1,
      rule: GradeCalculationRule.general,
    );
    expect(r.currentAverage, 8);
    expect(r.maximumAverage, 8.8);
    expect(r.minimumTens, 0);
    for (final p in r.plans) {
      final c = expand(p.groups).single, e = expand(p.okrGroups).single;
      expect((24 + c + e) * 100, greaterThanOrEqualTo(801 * 5));
      expect(p.average, (24 + c + e) / 5);
    }
    expect(r.plans, hasLength(3));
  });

  test('конкретная итоговая ОКР не смешивается со старыми ОКР и текущими', () {
    final b = balance([1, 1], [1]);
    final r = GradeCalculator.fromBalance(
      b,
      targetHundredths: 801,
      futureCount: 0,
      futureOkrCount: 1,
      rule: GradeCalculationRule.finalOkr,
    );
    expect(r.currentAverage, isNull);
    expect(r.maximumAverage, 10);
    expect(r.plans.map((p) => expand(p.okrGroups).single), [9, 10]);
    expect(r.plans.map((p) => p.average), [9, 10]);
    expect(r.plans.every((p) => p.groups.isEmpty), isTrue);
  });

  test('обе категории до 999 включительно, ноль по одной или отклонение пустого плана', () {
    final b = balance([], []);
    for (final (n, e) in [(0, 999), (999, 0), (999, 999)]) {
      final r = GradeCalculator.fromBalance(
        b,
        targetHundredths: 1000,
        futureCount: n,
        futureOkrCount: e,
      );
      expect(r.currentAverage, isNull);
      expect(r.plans.single.average, 10);
      expect(expand(r.plans.single.groups), List.filled(n, 10));
      expect(expand(r.plans.single.okrGroups), List.filled(e, 10));
    }
    for (final (n, e) in [(0, 0), (-1, 1), (1, -1), (1000, 1), (1, 1000)]) {
      expect(
        () => GradeCalculator.fromBalance(
          b,
          targetHundredths: 800,
          futureCount: n,
          futureOkrCount: e,
        ),
        throwsArgumentError,
      );
    }
    for (final rule in [
      GradeCalculationRule.general,
      GradeCalculationRule.finalOkr,
    ]) {
      expect(
        () => GradeCalculator.fromBalance(
          b,
          targetHundredths: 800,
          futureCount: 0,
          futureOkrCount: 1,
          rule: rule,
          courseMark: 8,
        ),
        throwsArgumentError,
      );
    }
    expect(
      () => GradeCalculator.fromBalance(
        b,
        targetHundredths: 800,
        futureCount: 1,
        futureOkrCount: 1,
        rule: GradeCalculationRule.finalOkr,
      ),
      throwsArgumentError,
    );
  });
}
