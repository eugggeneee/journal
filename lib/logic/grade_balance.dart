import '../data/models.dart';

/// Все текущие отметки вместе имеют вес одной ОКР. До показа числа не округляются.
class GradeBalance {
  const GradeBalance._(
    this.currentSum,
    this.currentCount,
    this.okrSum,
    this.okrCount,
  );
  final int currentSum, currentCount, okrSum, okrCount;

  factory GradeBalance.of(Iterable<Grade> grades) {
    var sum = 0, count = 0, exams = 0, examCount = 0;
    for (final g in grades) {
      if (g.isOkr) {
        exams += g.value;
        examCount++;
      } else {
        sum += g.value;
        count++;
      }
    }
    return GradeBalance._(sum, count, exams, examCount);
  }

  factory GradeBalance.current(Iterable<int> values) {
    var sum = 0, count = 0;
    for (final v in values) {
      RangeError.checkValueInInterval(v, 1, 10, 'mark');
      sum += v;
      count++;
    }
    return GradeBalance._(sum, count, 0, 0);
  }

  int get count => currentCount + okrCount;
  int get numerator =>
      currentCount == 0 ? okrSum : currentSum + currentCount * okrSum;
  int get denominator =>
      currentCount == 0 ? okrCount : currentCount * (1 + okrCount);
  double? get average => count == 0 ? null : numerator / denominator;
  bool meets(int targetHundredths) =>
      count > 0 && numerator * 100 >= targetHundredths * denominator;

  // При прогнозе меняется только среднее текущих; вклад каждой ОКР фиксирован.
  int requiredCurrentHundredths(int targetHundredths) =>
      targetHundredths * (1 + okrCount) - 100 * okrSum;

  /// Снимок для сценария: исходные отметки и журнал не меняются.
  GradeBalance plus({
    int currentPoints = 0,
    int newCurrent = 0,
    int okrPoints = 0,
    int newOkr = 0,
  }) {
    assert(
      newCurrent >= 0 &&
          currentPoints >= newCurrent &&
          currentPoints <= 10 * newCurrent,
    );
    assert(newOkr >= 0 && okrPoints >= newOkr && okrPoints <= 10 * newOkr);
    return GradeBalance._(
      currentSum + currentPoints,
      currentCount + newCurrent,
      okrSum + okrPoints,
      okrCount + newOkr,
    );
  }

  /// Для простого среднего у всех записанных отметок одинаковый вес.
  GradeBalance get unweighted =>
      GradeBalance._(currentSum + okrSum, count, 0, 0);
}
