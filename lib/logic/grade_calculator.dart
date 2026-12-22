import 'dart:math' as math;

import 'grade_balance.dart';

enum GradeCalculationRule { professional, general, finalOkr }

/// Прогноз по целым отметкам 1…10; округляется только отображаемый результат.
class GradeCalculator {
  const GradeCalculator._({
    required this.currentAverage,
    required this.maximumAverage,
    required this.minimumTens,
    required this.plans,
  });

  final double? currentAverage;
  final double maximumAverage;

  /// Минимум будущих *текущих* десяток при десятках за все запланированные
  /// ОКР и заданной курсовой. Может превышать размер выбранного сценария.
  /// 0 — дополнительные текущие не нужны; null — цель недостижима.
  final int? minimumTens;
  final List<GradePlan> plans;

  static const maxFutureCount = 999;

  /// Принимает десятичную запятую и точку, не пропускает округление или знаки.
  static int? parseTarget(String raw) {
    final parts = RegExp(r'^([0-9]{1,2})(?:[,.]([0-9]{1,2}))?$')
        .firstMatch(raw.trim());
    if (parts == null) return null;
    final value =
        int.parse(parts[1]!) * 100 +
        int.parse((parts[2] ?? '').padRight(2, '0'));
    return value >= 100 && value <= 1000 ? value : null;
  }

  /// Среднее только реально внесённых отметок, без предположений о курсовой.
  /// Для конкретной будущей итоговой ОКР история не определяет результат.
  static double? recordedAverage(
    GradeBalance balance, {
    required GradeCalculationRule rule,
  }) => switch (rule) {
    GradeCalculationRule.professional => balance.average,
    GradeCalculationRule.general => balance.unweighted.average,
    GradeCalculationRule.finalOkr => null,
  };

  static GradeCalculator solve(
    Iterable<int> recorded, {
    required int targetHundredths,
    required int futureCount,
    int futureOkrCount = 0,
    GradeCalculationRule rule = GradeCalculationRule.professional,
    int? courseMark,
  }) => fromBalance(
    GradeBalance.current(recorded),
    targetHundredths: targetHundredths,
    futureCount: futureCount,
    futureOkrCount: futureOkrCount,
    rule: rule,
    courseMark: courseMark,
  );

  /// Выбирает до трёх различных наборов для *точной* цели. Текущие и ОКР
  /// сохраняют свои метки даже при одинаковом весе в простом среднем.
  /// [courseMark] — отдельная известная/предполагаемая отметка (не текущая).
  static GradeCalculator fromBalance(
    GradeBalance balance, {
    required int targetHundredths,
    required int futureCount,
    int futureOkrCount = 0,
    GradeCalculationRule rule = GradeCalculationRule.professional,
    int? courseMark,
  }) {
    RangeError.checkValueInInterval(targetHundredths, 100, 1000, 'target');
    RangeError.checkValueInInterval(
      futureCount,
      0,
      maxFutureCount,
      'futureCount',
    );
    RangeError.checkValueInInterval(
      futureOkrCount,
      0,
      maxFutureCount,
      'futureOkrCount',
    );
    if (futureCount + futureOkrCount == 0) {
      throw ArgumentError('Укажите хотя бы одну будущую отметку.');
    }
    if (courseMark != null) {
      RangeError.checkValueInInterval(courseMark, 1, 10, 'courseMark');
      if (rule != GradeCalculationRule.professional) {
        throw ArgumentError(
          'Курсовая учитывается отдельно только для профессионального предмета.',
        );
      }
    }
    if (rule == GradeCalculationRule.finalOkr &&
        (futureCount != 0 || futureOkrCount != 1)) {
      throw ArgumentError(
        'В этом режиме рассчитывается одна предстоящая итоговая ОКР.',
      );
    }

    final weighted = rule == GradeCalculationRule.professional;
    final basis = switch (rule) {
      GradeCalculationRule.professional =>
        courseMark == null
            ? balance
            : balance.plus(okrPoints: courseMark, newOkr: 1),
      GradeCalculationRule.general => balance.unweighted,
      GradeCalculationRule.finalOkr => GradeBalance.current(const []),
    };
    final perfectOkr = weighted
        ? basis.plus(okrPoints: 10 * futureOkrCount, newOkr: futureOkrCount)
        : basis.plus(
            currentPoints: 10 * futureOkrCount,
            newCurrent: futureOkrCount,
          );
    final perfect = perfectOkr.plus(
      currentPoints: 10 * futureCount,
      newCurrent: futureCount,
    );
    // При фиксированных количествах знаменатель не меняется. Если текущих
    // нет, ОКР образуют всё среднее; иначе в проф. режиме вес одной ОКР
    // равен числу текущих в числителе несокращённой дроби.
    final weight = weighted ? math.max(1, perfect.currentCount) : 1;
    final equation = _PlanEquation(
      perfect.numerator - 10 * futureCount - weight * 10 * futureOkrCount,
      weight,
      perfect.denominator,
    );
    return GradeCalculator._(
      currentAverage: recordedAverage(balance, rule: rule),
      maximumAverage: perfect.average!,
      minimumTens: _minimumCurrentTens(perfectOkr, targetHundredths),
      plans: List.unmodifiable(
        equation.solve(futureCount, futureOkrCount, targetHundredths),
      ),
    );
  }
}

int? _minimumCurrentTens(GradeBalance b, int target) {
  if (b.meets(target)) return 0;
  final currentTarget = b.requiredCurrentHundredths(target);
  final missing = currentTarget * b.currentCount - 100 * b.currentSum;
  final step = 1000 - currentTarget;
  if (step < 0 || (step == 0 && missing > 0)) return null;
  return missing <= 0 ? 1 : _ceil(missing, step);
}

int _ceil(int numerator, int denominator) => numerator <= 0
    ? numerator ~/ denominator
    : (numerator + denominator - 1) ~/ denominator;

/// Среднее = (fixed + сумма будущих текущих + okrWeight × сумма будущих ОКР)
/// / denominator. Решаем неравенство целыми числами, без перебора оценок.
class _PlanEquation {
  const _PlanEquation(this.fixed, this.okrWeight, this.denominator);
  final int fixed, okrWeight, denominator;

  List<GradePlan> solve(int current, int okr, int target) {
    final threshold = _ceil(target * denominator, 100) - fixed;
    final low = math.max(okr, _ceil(threshold - 10 * current, okrWeight));
    final high = 10 * okr;
    if (low > high) return const [];
    // Сначала равномерная нагрузка между типами. Соседние допустимые суммы
    // ОКР показывают обмен: меньше на ОКР → больше нужно на текущих, и наоборот.
    final center = _ceil(
      threshold * okr,
      current + okrWeight * okr,
    ).clamp(low, high);
    final sums = <int>[center];
    for (final offset in [-1, 1, 2, -2]) {
      final next = center + offset;
      if (next >= low && next <= high && sums.length < 3) sums.add(next);
    }
    final plans = <GradePlan>[];
    void add(List<int> cg, List<int> og, int cp, int op) {
      plans.add(
        GradePlan._(
          groups: _groups(cg),
          okrGroups: _groups(og),
          average: (fixed + cp + okrWeight * op) / denominator,
        ),
      );
    }

    int needed(int op) => math.max(current, threshold - okrWeight * op);
    for (final op in sums) {
      final cp = needed(op);
      add(_balanced(current, cp), _balanced(okr, op), cp, op);
    }

    // Если допустимых сумм ОКР мало, варьируем состав одного набора либо
    // добавляем небольшой запас на текущих. Не возвращаем перестановки.
    for (final op in sums) {
      if (plans.length == 3) break;
      final cp = needed(op);
      final cg = _balanced(current, cp), og = _balanced(okr, op);
      final altCurrent = _alternative(cg);
      if (altCurrent != null) add(altCurrent, og, cp, op);
      if (plans.length == 3) break;
      final altOkr = _alternative(og);
      if (altOkr != null) add(cg, altOkr, cp, op);
      if (plans.length == 3) break;
      // Сохраняем наборы прежнего калькулятора текущих, в т.ч. вариант с
      // двумя дополнительными баллами после альтернативы с той же суммой.
      for (final extra in altCurrent == null ? [1, 2] : [2, 1]) {
        if (cp + extra > 10 * current) continue;
        add(_balanced(current, cp + extra), og, cp + extra, op);
        if (plans.length == 3) break;
      }
    }
    return plans;
  }
}

List<int> _balanced(int count, int points) {
  final counts = List<int>.filled(11, 0);
  if (count == 0) return counts;
  final low = points ~/ count, remainder = points % count;
  counts[low] = count - remainder;
  if (remainder > 0) counts[low + 1] = remainder;
  return counts;
}

List<int>? _alternative(List<int> counts) {
  for (var raise = 9; raise >= 1; raise--) {
    for (var lower = 2; lower <= raise; lower++) {
      if (counts[raise] == 0 ||
          counts[lower] == 0 ||
          (raise == lower && counts[raise] < 2))
        continue;
      final next = [...counts];
      next[raise]--;
      next[lower]--;
      next[raise + 1]++;
      next[lower - 1]++;
      return next;
    }
  }
  return null;
}

typedef GradeGroup = ({int grade, int count});

List<GradeGroup> _groups(List<int> counts) => List.unmodifiable([
  for (var g = 10; g >= 1; g--)
    if (counts[g] > 0) (grade: g, count: counts[g]),
]);

class GradePlan {
  const GradePlan._({
    required this.groups,
    required this.okrGroups,
    required this.average,
  });
  final List<GradeGroup> groups, okrGroups;
  final double average;
}
