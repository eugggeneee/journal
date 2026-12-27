import '../data/models.dart';
import 'grade_balance.dart';

class SubjectStat {
  SubjectStat(this.subject, this.grades);
  final String subject;
  final List<Grade> grades; // по возрастанию даты

  int get count => grades.length;
  double get average => GradeBalance.of(grades).average!;
  Grade get last => grades.last;

  /// Как последняя отметка изменила средний балл (null, если отметка одна).
  double? get lastImpact {
    if (grades.length < 2) return null;
    final before = grades.sublist(0, grades.length - 1);
    final prev = GradeBalance.of(before).average!;
    return average - prev;
  }
}

class GradeStats {
  GradeStats._(this.count, this.average, this.subjects, this.distribution);
  final int count;
  final double? average;
  final List<SubjectStat> subjects;

  /// Сколько отметок каждого достоинства: индекс 0 — «1», индекс 9 — «10».
  final List<int> distribution;

  static GradeStats of(List<Grade> grades) {
    final dist = List<int>.filled(10, 0);
    if (grades.isEmpty) return GradeStats._(0, null, const [], dist);
    final sorted = [...grades]
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : compareGradeIds(a.id, b.id);
      });
    final by = <String, List<Grade>>{};
    for (final g in sorted) {
      by.putIfAbsent(g.subject, () => []).add(g);
      dist[(g.value - 1).clamp(0, 9).toInt()]++;
    }
    final subjects = [for (final e in by.entries) SubjectStat(e.key, e.value)];
    return GradeStats._(
      sorted.length,
      GradeBalance.of(grades).average,
      subjects,
      dist,
    );
  }
}

class AbsenceStats {
  AbsenceStats._(
    this.totalHours,
    this.excusedHours,
    this.bySubjectHours,
    this.bySubjectCount,
    this.lastBySubject,
  );
  final int totalHours;
  final int excusedHours;
  int get unexcusedHours => totalHours - excusedHours;
  final Map<String, int> bySubjectHours;

  /// Сколько записей о пропусках по каждому предмету.
  final Map<String, int> bySubjectCount;

  /// Дата последнего пропуска по каждому предмету.
  final Map<String, DateTime> lastBySubject;

  static AbsenceStats of(List<Absence> list) {
    var total = 0, excused = 0;
    final subject = <String, int>{};
    final count = <String, int>{};
    final last = <String, DateTime>{};
    for (final a in list) {
      total += a.hours;
      if (a.excused) excused += a.hours;
      subject[a.subject] = (subject[a.subject] ?? 0) + a.hours;
      count[a.subject] = (count[a.subject] ?? 0) + 1;
      final prev = last[a.subject];
      if (prev == null || a.date.isAfter(prev)) last[a.subject] = a.date;
    }
    return AbsenceStats._(total, excused, subject, count, last);
  }
}
