import 'models.dart';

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

  late final _open = _source.where((t) => !t.done).toList()
    ..sort((a, b) {
      final order = a.due.compareTo(b.due);
      return order != 0 ? order : a.id.compareTo(b.id);
    });

  List<Task> get open => List.of(_open);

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
