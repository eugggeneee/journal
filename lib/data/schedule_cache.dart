import '../core/dates.dart';
import 'models.dart';

/// In-memory schedule ordering and positive publication observations.
/// Persistence, change notifications and widget synchronization remain with
/// AppStore; the cache never manufactures empty lessons for unpublished days.
class ScheduleCache {
  ScheduleCache(this.capacity);

  final int capacity;
  final _days = <String, DaySchedule>{};
  final _missing = <String, DateTime>{};

  static String _key(String group, DateTime day) => '$group|${ymd(day)}';

  Iterable<DaySchedule> get values => _days.values;

  // Hydration preserves the original serialized insertion order, including
  // replacement of duplicate keys in legacy data. Trim once after hydration.
  void seed(DaySchedule day) => _days[_key(day.group, day.date)] = day;

  // The backup parser already validates and bounds the complete snapshot.
  void restore(Iterable<DaySchedule> days) {
    _days.clear();
    for (final day in days) {
      seed(day);
    }
  }

  void trim() {
    final overflow = _days.length - capacity;
    if (overflow <= 0) return;
    _days.keys.take(overflow).toList().forEach(_days.remove);
  }

  DaySchedule? read(String group, DateTime day) => _days[_key(group, day)];

  DaySchedule? visit(String group, DateTime day) {
    final key = _key(group, day);
    final cached = _days.remove(key);
    if (cached != null) _days[key] = cached;
    return cached;
  }

  Iterable<DaySchedule> forGroup(String group) =>
      values.where((day) => day.group == group);

  void put(DaySchedule day) {
    final key = _key(day.group, day.date);
    _missing.remove(key);
    _days.remove(key);
    _days[key] = day;
    trim();
  }

  DateTime? missingPublication(String group, DateTime day) =>
      _missing[_key(group, day)];

  /// Returns true only when the observation changes; callers can avoid
  /// redundant notifications. A published day always wins.
  bool recordPublicationCheck(String group, DateTime day, DateTime? missingAt) {
    final key = _key(group, day);
    final last = _missing[key];
    if (missingAt == null) return _missing.remove(key) != null;
    if (_days.containsKey(key) || (last != null && !missingAt.isAfter(last))) {
      return false;
    }
    _missing[key] = missingAt;
    if (_missing.length > capacity) _missing.remove(_missing.keys.first);
    return true;
  }

  void clearMissing() => _missing.clear();
}
