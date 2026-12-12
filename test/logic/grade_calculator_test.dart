import 'package:flutter_test/flutter_test.dart';
import 'package:journal/logic/grade_calculator.dart';

void main() {
  final marks = [...List.filled(14, 9), ...List.filled(11, 8)];

  List<int> values(GradePlan plan) => [
    for (final g in plan.groups) ...List.filled(g.count, g.grade),
  ];

  test('decimal input is exact and bounded', () {
    for (final (raw, parsed) in [
      ('8,60', 860),
      ('8.6', 860),
      ('1', 100),
      ('10,00', 1000),
      ('10,01', null),
      ('8,651', null),
      ('0,99', null),
      ('8,', null),
      ('Ⅷ', null),
      ('-8', null),
    ]) {
      expect(GradeCalculator.parseTarget(raw), parsed, reason: raw);
    }
  });

  test('approved example yields three distinct alternatives and means', () {
    final result = GradeCalculator.solve(
      marks,
      targetHundredths: 860,
      futureCount: 4,
    );
    expect(result.currentAverage, 8.56);
    expect(result.plans.map(values), [
      [9, 9, 9, 9],
      [10, 9, 9, 8],
      [10, 10, 9, 9],
    ]);
    expect(result.plans.first.average, closeTo(8.62069, .00001));
    expect(result.plans.last.average, closeTo(8.68966, .00001));
  });

  test('limits never suggest reaching the threshold by rounding', () {
    final result = GradeCalculator.solve(
      marks,
      targetHundredths: 876,
      futureCount: 4,
    );
    // 254/29 displays 8,76, but is strictly less than 8,76.
    expect(result.maximumAverage.toStringAsFixed(2), '8.76');
    expect(result.plans, isEmpty);
    expect(result.minimumTens, 5);
  });

  test('unreachable target computes exact minimum and perfect-score limit', () {
    final unreachable = GradeCalculator.solve(
      marks,
      targetHundredths: 900,
      futureCount: 4,
    );
    expect(unreachable.plans, isEmpty);
    expect(unreachable.minimumTens, 11);
    final possible = GradeCalculator.solve(
      marks,
      targetHundredths: 900,
      futureCount: 11,
    );
    expect(possible.plans.map(values), [List.filled(11, 10)]);
    expect(possible.plans.single.average, 9);
    final perfect = GradeCalculator.solve(
      [9, 10],
      targetHundredths: 1000,
      futureCount: 999,
    );
    expect(perfect.minimumTens, isNull);
    expect(perfect.plans, isEmpty);
  });

  test('empty, entered scope and single remaining mark', () {
    final empty = GradeCalculator.solve(
      [],
      targetHundredths: 900,
      futureCount: 1,
    );
    expect(empty.currentAverage, isNull);
    expect(empty.plans.map(values), [
      [9],
      [10],
    ]);
    final alreadyReached = GradeCalculator.solve(
      [10, 10, 10],
      targetHundredths: 900,
      futureCount: 1,
    );
    expect(alreadyReached.minimumTens, 0);
    expect(values(alreadyReached.plans.first), [6]);
  });

  test(
    'small enumerations never lose feasible options or return a permutation',
    () {
      for (final previous in [
        <int>[],
        [1],
        [10],
        [4, 6, 8],
        marks,
      ]) {
        final sum = previous.fold<int>(0, (a, v) => a + v);
        for (var n = 1; n <= 4; n++) {
          final combinations = <List<int>>[];
          void collect(List<int> prefix, int start) {
            if (prefix.length == n) {
              combinations.add(prefix);
            } else {
              for (var g = start; g <= 10; g++) {
                collect([...prefix, g], g);
              }
            }
          }

          collect([], 1);
          for (var target = 100; target <= 1000; target += 13) {
            final threshold = target * (previous.length + n);
            final possible = combinations
                .where(
                  (v) =>
                      (sum + v.fold<int>(0, (a, g) => a + g)) * 100 >=
                      threshold,
                )
                .length;
            final solved = GradeCalculator.solve(
              previous,
              targetHundredths: target,
              futureCount: n,
            );
            expect(solved.plans.length, possible.clamp(0, 3));
            final counts = <String>{};
            for (final plan in solved.plans) {
              final v = values(plan);
              expect(v, hasLength(n));
              expect(
                (sum + v.fold<int>(0, (a, g) => a + g)) * 100,
                greaterThanOrEqualTo(threshold),
              );
              expect(counts.add(v.join(',')), isTrue);
            }
          }
        }
      }
    },
  );
}
