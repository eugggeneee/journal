import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/grade_balance.dart';
import 'package:journal/logic/grade_calculator.dart';

// Deliberately independent of the production balance/solver arithmetic. Each
// multiset is generated from actual grade values (no aggregate-only plans).
typedef _Past = ({List<int> current, List<int> okr});
typedef _Ratio = ({int num, int den});
int _sum(Iterable<int> vals) => vals.fold(0, (a, b) => a + b);

_Ratio _score(_Past past, int current, int points, int okr, int examPoints) {
  final n = past.current.length + current;
  final m = past.okr.length + okr;
  final c = _sum(past.current) + points;
  final e = _sum(past.okr) + examPoints;
  if (n == 0) return (num: e, den: m);
  return (num: e * n + c, den: (m + 1) * n);
}

bool _passes(_Ratio r, int goal) => r.den != 0 && 100 * r.num >= goal * r.den;

GradeBalance _asBalance(_Past past) => GradeBalance.of([
  for (final (kind, vals) in [('', past.current), (Grade.okrKind, past.okr)])
    for (final (index, value) in vals.indexed)
      Grade(
        id: '$kind/$index',
        value: value,
        kind: kind,
        subject: 'Алгебра',
        date: DateTime(2026, 9, 1),
      ),
]);

List<List<int>> _multisets(int n, [int lo = 1]) => n == 0
    ? [<int>[]]
    : [
        for (var i = lo; i <= 10; i++)
          for (final tail in _multisets(n - 1, i)) [i, ...tail],
      ];

int? _minimumTens(_Past past, int exams, int goal) {
  final x = _score(past, 0, 0, exams, exams * 10);
  if (_passes(x, goal)) return 0;
  // No finite number can exceed the limit with a perfect current component.
  final perfect = (
    num: _sum(past.okr) + 10 * exams + 10,
    den: past.okr.length + exams + 1,
  );
  if (!_passes(perfect, goal)) return null;
  if (perfect.num * 100 == goal * perfect.den &&
      past.current.any((v) => v < 10))
    return null;
  for (var n = 1; n <= 20000; n++) {
    if (_passes(_score(past, n, 10 * n, exams, exams * 10), goal)) return n;
  }
  throw StateError('Test fixture exceeded independent search bound');
}

void main() {
  test('перебор планов по категориям даёт те же достижимые цели и минимум десяток', () {
    const histories = <_Past>[
      (current: [], okr: []),
      (current: [2, 8, 8], okr: []),
      (current: [], okr: [3]),
      (current: [], okr: [8, 3]),
      (current: [5, 6, 6], okr: [9]),
      (current: [4, 8], okr: [2, 10, 7]),
      (current: [10], okr: [10]),
    ];
    const sizes = [
      (0, 1),
      (0, 2),
      (0, 3),
      (1, 0),
      (2, 0),
      (1, 1),
      (1, 2),
      (2, 1),
      (2, 2),
      (3, 1),
    ];
    // Include decimal targets just either side of two exact repeating displays.
    final targets = {
      100,
      101,
      249,
      250,
      499,
      500,
      699,
      700,
      701,
      766,
      767,
      787,
      788,
      866,
      867,
      949,
      950,
      951,
      999,
      1000,
      for (var t = 100; t <= 1000; t += 41) t,
    };
    final multisets = {for (var n = 0; n <= 3; n++) n: _multisets(n)};
    for (final h in histories) {
      final b = _asBalance(h);
      for (final (rule, course) in const [
        (GradeCalculationRule.professional, null),
        (GradeCalculationRule.professional, 6),
        (GradeCalculationRule.general, null),
      ]) {
        final general = rule == GradeCalculationRule.general;
        final asHistory = general
            ? (current: [...h.current, ...h.okr], okr: <int>[])
            : (current: h.current, okr: [...h.okr, if (course != null) course]);
        _Ratio score(int c, int cp, int e, int ep) => general
            ? _score(asHistory, c + e, cp + ep, 0, 0)
            : _score(asHistory, c, cp, e, ep);
        int? minimum(int e, int goal) => general
            ? _minimumTens(
                (
                  current: [...asHistory.current, ...List.filled(e, 10)],
                  okr: <int>[],
                ),
                0,
                goal,
              )
            : _minimumTens(asHistory, e, goal);
        for (final (c, e) in sizes) {
          final outcomes = [
            for (final cs in multisets[c]!)
              for (final es in multisets[e]!) score(c, _sum(cs), e, _sum(es)),
          ];
          final m = score(c, 10 * c, e, 10 * e);
          for (final t in targets) {
            final reason =
                '$rule/$course: $h; future current=$c, OKR=$e; goal=$t';
            final solved = GradeCalculator.fromBalance(
              b,
              targetHundredths: t,
              futureCount: c,
              futureOkrCount: e,
              rule: rule,
              courseMark: course,
            );
            expect(
              solved.maximumAverage,
              closeTo(m.num / m.den, 1e-12),
              reason: reason,
            );
            expect(solved.minimumTens, minimum(e, t), reason: reason);
            expect(
              solved.plans.length,
              outcomes.where((r) => _passes(r, t)).take(3).length,
              reason: reason,
            );
            final seen = <String>{};
            for (final p in solved.plans) {
              List<int> expand(List<({int grade, int count})> groups) {
                expect(
                  groups.every(
                    (g) => g.grade >= 1 && g.grade <= 10 && g.count > 0,
                  ),
                  isTrue,
                  reason: reason,
                );
                return [
                  for (final g in groups) ...List.filled(g.count, g.grade),
                ]..sort();
              }

              final cs = expand(p.groups), es = expand(p.okrGroups);
              expect(cs, hasLength(c), reason: reason);
              expect(es, hasLength(e), reason: reason);
              expect(seen.add('$cs;$es'), isTrue, reason: reason);
              final actual = score(c, _sum(cs), e, _sum(es));
              expect(_passes(actual, t), isTrue, reason: reason);
              expect(
                p.average,
                closeTo(actual.num / actual.den, 1e-12),
                reason: reason,
              );
            }
          }
        }
      }
    }
  });

  test(
    'оба типа имеют независимые границы; пустой или неверный план невозможен',
    () {
      final b = _asBalance((current: [5, 6, 6], okr: [9]));
      for (final (c, e, t) in [
        (0, 0, 700),
        (-1, 1, 700),
        (1, -1, 700),
        (1000, 1, 700),
        (1, 1000, 700),
        (1, 1, 99),
        (1, 1, 1001),
      ]) {
        expect(
          () => GradeCalculator.fromBalance(
            b,
            targetHundredths: t,
            futureCount: c,
            futureOkrCount: e,
          ),
          throwsArgumentError,
          reason: '$c/$e/$t',
        );
      }
      for (final (c, e) in [(999, 0), (0, 999), (999, 999)]) {
        final result = GradeCalculator.fromBalance(
          b,
          targetHundredths: 956,
          futureCount: c,
          futureOkrCount: e,
        );
        final maximum = _score(
          (current: [5, 6, 6], okr: [9]),
          c,
          c * 10,
          e,
          e * 10,
        );
        expect(
          result.maximumAverage,
          closeTo(maximum.num / maximum.den, 1e-12),
        );
        expect(result.plans.isNotEmpty, _passes(maximum, 956));
      }
    },
  );
  test('окончательная ОКР не смешивается с предыдущими отметками и будущими текущими', () {
    final b = _asBalance((current: [1, 2, 1], okr: [3, 10]));
    for (final t in [100, 750, 900, 999, 1000]) {
      final x = GradeCalculator.fromBalance(
        b,
        targetHundredths: t,
        futureCount: 0,
        futureOkrCount: 1,
        rule: GradeCalculationRule.finalOkr,
      );
      expect(x.currentAverage, isNull);
      expect(x.maximumAverage, 10);
      expect(x.minimumTens, 0);
      expect(
        x.plans,
        hasLength(
          [
            for (var value = 1; value <= 10; value++)
              if (100 * value >= t) value,
          ].take(3).length,
        ),
      );
      for (final p in x.plans) {
        expect(p.groups, isEmpty);
        expect(p.okrGroups.single.count, 1);
        expect(p.okrGroups.single.grade, p.average);
        expect(100 * p.okrGroups.single.grade, greaterThanOrEqualTo(t));
      }
    }
    for (final (rule, c, e, course) in const [
      (GradeCalculationRule.finalOkr, 1, 1, null),
      (GradeCalculationRule.finalOkr, 0, 2, null),
      (GradeCalculationRule.finalOkr, 1, 0, null),
      (GradeCalculationRule.finalOkr, 0, 1, 8),
      (GradeCalculationRule.general, 0, 1, 8),
      (GradeCalculationRule.professional, 0, 1, 0),
      (GradeCalculationRule.professional, 0, 1, 11),
    ]) {
      expect(
        () => GradeCalculator.fromBalance(
          b,
          targetHundredths: 800,
          futureCount: c,
          futureOkrCount: e,
          rule: rule,
          courseMark: course,
        ),
        throwsArgumentError,
      );
    }
  });
}
