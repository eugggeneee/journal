import '../core/dates.dart';
import 'models.dart';

typedef TaskPreview = ({
  int count,
  int overdue,
  int dueToday,
  int dueTomorrow,
  int beforeWindow,
  int later,
  Map<String, int> dueDays,
  List<Task> first,
});

/// Не меняет порядок исходных записей. Снимок хранит ссылки на неизменяемые
/// задания, поэтому замечает и замену записи без изменения длины списка.
class TaskIndex {
  TaskIndex(List<Task> tasks) : _source = List.of(tasks);
  final List<Task> _source;

  bool matches(List<Task> current) {
    if (current.length != _source.length) return false;
    for (var i = 0; i < current.length; i++) {
      if (!identical(_source[i], current[i])) return false;
    }
    return true;
  }

  static int _compare(Task a, Task b) {
    final order = a.due.compareTo(b.due);
    return order != 0 ? order : a.id.compareTo(b.id);
  }

  late final _open = _source.where((t) => !t.done).toList()..sort(_compare);
  List<Task> get open => List.of(_open);

  static const previewRows = 7;
  static const previewDays = 14;

  DateTime? _previewDay;
  late TaskPreview _preview;

  /// Home and the personal widget share the same bounded list and calendar
  /// counters. The full sort stays lazy for consumers of [open].
  TaskPreview preview(DateTime day) {
    if (_previewDay == day) return _preview;
    final tomorrow = addDays(day, 1);
    final first = <Task>[];
    // Match dayDiff's civil dates even across DST and UTC/local boundaries.
    // Home additionally compares the actual deadline with local midnight.
    int key(DateTime d) => d.year * 10000 + d.month * 100 + d.day;
    final start = key(day), next = key(tomorrow);
    final end = key(DateTime.utc(day.year, day.month, day.day + previewDays));
    final days = <int, int>{};
    var count = 0, overdue = 0, beforeWindow = 0, later = 0;
    for (final task in _source) {
      if (task.done) continue;
      count++;
      final due = task.due;
      if (due.isBefore(day)) overdue++;
      final date = key(due);
      if (date < start) {
        beforeWindow++;
      } else if (date >= end) {
        later++;
      } else {
        days[date] = (days[date] ?? 0) + 1;
      }

      // Most records cannot enter an already full preview. Binary search
      // bounds comparisons even for a newest-first journal.
      var low = 0, high = first.length;
      if (high == previewRows && _compare(task, first.last) >= 0) continue;
      while (low < high) {
        final mid = (low + high) ~/ 2;
        if (_compare(task, first[mid]) < 0) {
          high = mid;
        } else {
          low = mid + 1;
        }
      }
      if (first.length == previewRows) first.removeLast();
      first.insert(low, task);
    }
    final dueDays = <String, int>{};
    for (var i = 0; i < previewDays && dueDays.length < days.length; i++) {
      final d = DateTime.utc(day.year, day.month, day.day + i);
      final n = days[key(d)];
      if (n != null) dueDays[ymd(d)] = n;
    }
    _preview = (
      count: count,
      overdue: overdue,
      dueToday: days[start] ?? 0,
      dueTomorrow: days[next] ?? 0,
      beforeWindow: beforeWindow,
      later: later,
      dueDays: Map<String, int>.unmodifiable(dueDays),
      first: List<Task>.unmodifiable(first),
    );
    _previewDay = day;
    return _preview;
  }

  late final _lessons = _buildLessons();

  Map<(int, int, int, int), List<Task>> _buildLessons() {
    final result = <(int, int, int, int), List<Task>>{};
    for (final task in _source) {
      final d = task.date;
      if (d == null) continue;
      final key = (d.year, d.month, d.day, task.lesson);
      (result[key] ??= []).add(task);
    }
    return result;
  }

  List<Task> forLesson(DateTime day, int lesson) =>
      List.of(_lessons[(day.year, day.month, day.day, lesson)] ?? const []);

  int count(DateTime day, int lesson) =>
      _lessons[(day.year, day.month, day.day, lesson)]?.length ?? 0;
}
