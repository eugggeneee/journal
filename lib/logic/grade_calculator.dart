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

  /// Минимум новых десяток (0, если цель уже достигнута). Null: точные 10,00
  /// невозможны, если в журнале уже есть хоть одна отметка ниже 10.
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

  /// До трёх различных наборов (перестановки не считаются новыми).
  static GradeCalculator solve(
    Iterable<int> recorded, {
    required int targetHundredths,
    required int futureCount,
  }) {
    RangeError.checkValueInInterval(targetHundredths, 100, 1000, 'target');
    RangeError.checkValueInInterval(futureCount, 1, maxFutureCount, 'count');
    var n = 0;
    var sum = 0;
    for (final mark in recorded) {
      RangeError.checkValueInInterval(mark, 1, 10, 'mark');
      sum += mark;
      n++;
    }
    final total = n + futureCount;
    final maximum = futureCount * 10;
    final missing = targetHundredths * n - 100 * sum;
    final stepByTen = 1000 - targetHundredths;
    final minimumTens = missing <= 0
        ? 0
        : stepByTen == 0
        ? null
        : _ceil(missing, stepByTen);
    final needed = _ceil(
      targetHundredths * total - 100 * sum,
      100,
    ).clamp(futureCount, maximum + 1);
    final plans = <GradePlan>[];
    final seen = <String>{};

    List<int> balanced(int points) {
      final low = points ~/ futureCount;
      final highCount = points % futureCount;
      final counts = List<int>.filled(11, 0);
      counts[low] = futureCount - highCount;
      if (highCount > 0) counts[low + 1] = highCount;
      return counts;
    }

    void add(List<int> counts, int points) {
      if (plans.length == 3 || !seen.add(counts.join(','))) return;
      plans.add(
        GradePlan._(
          groups: List.unmodifiable([
            for (var grade = 10; grade >= 1; grade--)
              if (counts[grade] != 0) (grade: grade, count: counts[grade]),
          ]),
          average: (sum + points) / total,
        ),
      );
    }

    if (needed <= maximum) {
      final first = balanced(needed);
      add(first, needed);
      // Из равномерного решения переносим 1 балл между двумя отметками.
      // Достаточно перебрать достоинства, а не все позиции/перестановки.
      for (var raise = 9; raise >= 1 && plans.length == 1; raise--) {
        for (var lower = 10; lower >= 2 && plans.length == 1; lower--) {
          if (first[raise] == 0 ||
              first[lower] == 0 ||
              (raise == lower && first[raise] < 2)) {
            continue;
          }
          final next = [...first];
          next[raise]--;
          next[lower]--;
          next[raise + 1]++;
          next[lower - 1]++;
          add(next, needed);
        }
      }
      // Отдельно показываем вариант с небольшим запасом над целью.
      final alternate = plans.length > 1;
      if (!alternate && needed + 1 <= maximum) {
        add(balanced(needed + 1), needed + 1);
      }
      if (needed + 2 <= maximum) {
        add(balanced(needed + 2), needed + 2);
      } else if (alternate && needed + 1 <= maximum) {
        add(balanced(needed + 1), needed + 1);
      }
    }
    return GradeCalculator._(
      currentAverage: n == 0 ? null : sum / n,
      maximumAverage: (sum + maximum) / total,
      minimumTens: minimumTens,
      plans: List.unmodifiable(plans),
    );
  }
}

int _ceil(int numerator, int denominator) => numerator <= 0
    ? numerator ~/ denominator
    : (numerator + denominator - 1) ~/ denominator;

class GradePlan {
  const GradePlan._({required this.groups, required this.average});

  final List<({int grade, int count})> groups;
  final double average;
}
