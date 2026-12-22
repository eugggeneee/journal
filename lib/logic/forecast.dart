import 'grade_balance.dart';

/// Прогноз среднего балла: что нужно получить, чтобы дотянуть до цели.
class Forecast {
  const Forecast._(this.reached, this.count, this.value);

  /// Цель уже достигнута: средний балл не ниже цели.
  final bool reached;

  /// Сколько отметок нужно получить (null, если цель недостижима за разумное число отметок или отметок ещё нет).
  final int? count;

  /// Какой отметкой (одинаковой): от 1 до 10.
  final int? value;

  bool get possible => reached || count != null;

  static const Forecast done = Forecast._(true, 0, null);
  static const Forecast none = Forecast._(false, null, null);

  /// Самый быстрый путь к цели: минимальное число одинаковых отметок и их достоинство.
  /// [values] — уже полученные отметки (1…10), [goal] — целевой средний балл (1…10), [maxCount] — предел.
  /// Расчёт целочисленный, без ошибок округления: (сумма + k·v) / (n + k) ≥ цель.
  factory Forecast.to(List<int> values, int goal, {int maxCount = 6}) =>
      Forecast.fromBalance(
        GradeBalance.current(values),
        goal,
        maxCount: maxCount,
      );

  factory Forecast.fromBalance(
    GradeBalance balance,
    int goal, {
    int maxCount = 6,
  }) {
    if (balance.count == 0 || goal < 1 || goal > 10) return none;
    if (balance.meets(goal * 100)) return done;
    final currentGoal = balance.requiredCurrentHundredths(goal * 100) ~/ 100;
    for (var k = 1; k <= maxCount; k++) {
      final need =
          currentGoal * (balance.currentCount + k) - balance.currentSum;
      final v = (need + k - 1) ~/ k;
      if (v <= 10) return Forecast._(false, k, v < 1 ? 1 : v);
    }
    return none;
  }
}

/// Быстрая подсказка по цели предполагает только будущие текущие отметки.
/// ОКР и их количество задаются отдельно в полном калькуляторе.
String forecastText(Forecast f, int goal) {
  if (f.reached) return 'Цель $goal достигнута';
  final k = f.count, v = f.value;
  if (k == null || v == null) return 'Ближайших текущих отметок недостаточно для цели $goal';
  if (k == 1) return 'До $goal нужна одна текущая отметка $v';
  final words = (k % 10 == 1 && k % 100 != 11)
      ? 'текущая отметка'
      : ((k % 10 >= 2 && k % 10 <= 4 && (k % 100 < 12 || k % 100 > 14))
            ? 'текущие отметки'
            : 'текущих отметок');
  return 'До $goal нужно $k $words по $v';
}
