part of 'store.dart';

// A document is portable; the existing compact on-device storage stays readable
// across an upgrade. Never import arbitrary SharedPreferences keys.
const _journalHeader = 'JOURNAL/1\n';
const _restoreUndo = 'journal.restore.undo.v1';
const _flagFields = {
  'lessonAlerts',
  'taskAlerts',
  'checkSchedule',
  'quietHours',
  'quietSkip',
  'quietPersonal',
  'digestAlerts',
  'newTaskAlerts',
  'personalTasks',
  'personalMarks',
  'firstOnly',
  'endAlerts',
  'morningAlerts',
};
const _numberFields = {
  'morningHour': (6, 10),
  'alertLead': (1, 60),
  'alertHour': (0, 23),
};
const _portableFields = {
  ..._flagFields,
  'morningHour',
  'alertLead',
  'alertHour',
};
// Read-only compatibility with earlier JOURNAL/1 documents and pending
// rollback records. These retired keys never enter current state or exports.
const _retiredFileFlags = {
  'widgetMore',
  'widgetArt',
  'widgetTimes',
  'widgetHighlight',
  'widgetDigitsOnly',
};
const _retiredFileTheme = 'widgetTheme';
const _retiredUndoKeys = {
  ..._retiredFileFlags,
  _retiredFileTheme,
  'widgetV2Background',
  'backgroundWidgets',
  'widgetEpoch',
};
// Drop only retired device data on upgrade, including the former cached
// publication. Never decode/copy those bytes into the current journal.
Future<void> _discardRetiredDeviceData(SharedPreferences prefs) async {
  const keys = {
    ..._retiredUndoKeys,
    'widgetV2Schema',
    'widgetV2Personal',
    'widgetV2Rooms',
    'widgetPrivate',
    'widgetRooms',
  };
  for (final key in prefs.getKeys()) {
    var retired = keys.contains(key);
    for (final prefix in ['widgetRefreshResult:', 'widgetV2RefreshResult:']) {
      if (!key.startsWith(prefix)) continue;
      final suffix = key.substring(prefix.length);
      final date = suffix.length == 10 ? parseYmd(suffix) : null;
      retired = date != null && ymd(date) == suffix;
      break;
    }
    if (retired) {
      try {
        await prefs.remove(key);
      } catch (_) {
        // Retry on a subsequent launch; never prevent access to academic data.
      }
    }
  }
}

const _restoreKeys = {
  ..._portableFields,
  AppStore._kData,
  AppStore._kSched,
  'personalAlerts',
  'skippedAlerts',
  'watchGeneration',
};

Future<void> _writeKey(
  SharedPreferences prefs,
  String key,
  Object? value,
) async {
  if (!_restoreKeys.contains(key))
    throw const FormatException('Unknown preference');
  final ok = await switch (value) {
    null => prefs.remove(key),
    bool v => prefs.setBool(key, v),
    int v => prefs.setInt(key, v),
    String v => prefs.setString(key, v),
    List v => prefs.setStringList(key, v.cast<String>()),
    _ => throw const FormatException('Invalid preference'),
  };
  if (!ok) throw StateError('Preference write failed');
}

Future<bool> _undoRestore(SharedPreferences prefs) async {
  try {
    final raw = jsonDecode(prefs.getString(_restoreUndo)!);
    if (raw is! Map<String, dynamic> ||
        !raw.keys.every(
          (key) => _restoreKeys.contains(key) || _retiredUndoKeys.contains(key),
        ))
      return false;
    for (final e in raw.entries) {
      if (_restoreKeys.contains(e.key)) await _writeKey(prefs, e.key, e.value);
    }
    if (!await prefs.remove(_restoreUndo)) throw StateError('Undo not cleared');
    return true;
  } catch (_) {
    // SharedPreferences can update its memory even if the native write fails.
    await prefs.reload();
    return false;
  }
}

bool _equalValue(Object? a, Object? b) {
  if (a is Map && b is Map) {
    return a.length == b.length &&
        a.keys.every((k) => b.containsKey(k) && _equalValue(a[k], b[k]));
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_equalValue(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

class _FileExtras {
  final Map<String, Object?> preferences;
  final List<DaySchedule> days;
  final Map<String, int> personal;
  final List<String> skipped;
  _FileExtras(this.preferences, this.days, this.personal, this.skipped);

  factory _FileExtras.read(Map data) {
    final fields = Map<String, Object?>.from(data['preferences'] as Map);
    for (final e in fields.entries) {
      final range = _numberFields[e.key];
      final v = e.value;
      if (_flagFields.contains(e.key) && v is bool) continue;
      if (range != null && v is int && v >= range.$1 && v <= range.$2) continue;
      if (_retiredFileFlags.contains(e.key) && v is bool) continue;
      if (e.key == _retiredFileTheme && v is String) continue;
      throw const FormatException('Настройки копии повреждены');
    }

    final schedules = data['schedules'] as List;
    if (schedules.length > AppStore.maxCached)
      throw const FormatException('Слишком много дней');
    final days = <DaySchedule>[];
    final unique = <String>{};
    for (final raw in schedules) {
      final day = DaySchedule.tryFromJson(raw);
      if (day == null ||
          day.group.isEmpty ||
          !_equalValue(day.toJson(), raw) ||
          !unique.add('${day.group}|${ymd(day.date)}'))
        throw const FormatException('Расписание');
      for (final slots in [day.slots, if (day.previousSlots case final p?) p]) {
        final numbers = <int>{};
        for (final slot in slots) {
          if (slot.number < 1 ||
              slot.number > kMaxPairs ||
              slot.entries.isEmpty ||
              !numbers.add(slot.number)) {
            throw const FormatException('Некорректная пара');
          }
        }
      }
      days.add(day);
    }
    final rules = Map<String, int>.from(data['personalReminders'] as Map);
    for (final e in rules.entries) {
      if (!(e.key.startsWith('task/') ||
              e.key.startsWith('mark/') ||
              e.key.startsWith('pair/')) ||
          e.key.length <= 5 ||
          (e.value < 0 && !{-15, -30, -60}.contains(e.value)) ||
          e.value > 8640000000000000)
        throw const FormatException('Некорректное напоминание');
    }
    final skipped = List<String>.from(data['skippedReminders'] as List);
    if (skipped.any((s) => !_validSkip(s)))
      throw const FormatException('Некорректная отмена');
    fields.removeWhere(
      (k, _) => _retiredFileFlags.contains(k) || k == _retiredFileTheme,
    );
    return _FileExtras(fields, days, rules, skipped);
  }
  static bool _validSkip(String key) {
    final slash = key.lastIndexOf('/');
    if (slash < 1 || int.tryParse(key.substring(slash + 1)) == null)
      return false;
    final id = key.substring(0, slash);
    return int.tryParse(id) != null ||
        id.startsWith('route/task/') ||
        id.startsWith('route/mark/');
  }
}

extension JournalFiles on AppStore {
  /// Only user-owned data. Operating-system permissions and pending jobs stay local.
  String exportJournal() {
    final now = journalNow().millisecondsSinceEpoch;
    final body = jsonEncode({
      'journal': exportMap(),
      'schedules': [for (final d in _cache.values) d.toJson()],
      'preferences': {
        for (final key in _portableFields)
          if (_prefs.containsKey(key)) key: _prefs.get(key),
      },
      'personalReminders': personal,
      'skippedReminders': [
        for (final s
            in _prefs.getStringList('skippedAlerts') ?? const <String>[])
          if (_FileExtras._validSkip(s) &&
              int.parse(s.substring(s.lastIndexOf('/') + 1)) > now)
            s,
      ],
    });
    final result = '$_journalHeader$body';
    if (AppStore.exceedsBackupInputLimit(result))
      throw const FormatException('Копия больше 8 МиБ');
    return result;
  }

  /// Parse and validate every section before touching a single preference.
  /// A durable before-image protects the old copy until all keys have been
  /// acknowledged and the undo marker is removed. Only foreground startup may
  /// replay it; a background engine must not race an active import.
  Future<String?> importJournal(String text) async {
    if (_restoringFile) return 'Восстановление уже выполняется.';
    if (_recoveryRequired && !_protectedOriginal)
      return 'Оригинал не сохранён. Освободите место и перезапустите Journal.';
    if (AppStore.exceedsBackupInputLimit(text)) return 'Копия больше 8 МиБ.';
    _FileExtras? extras;
    final candidate = AppStore._(_prefs);
    try {
      final input = text.startsWith('\ufeff') ? text.substring(1) : text;
      if (input.startsWith('JOURNAL/') && !input.startsWith(_journalHeader))
        return 'Неподдерживаемая версия файла .journal.';
      final complete = input.startsWith(_journalHeader);
      final parsed = jsonDecode(
        complete ? input.substring(_journalHeader.length) : input,
      );
      if (parsed is! Map) return 'Это не резервная копия приложения.';
      final records = complete ? parsed['journal'] : parsed;
      if (records is! Map || records['app'] != AppStore._kBackupId)
        return 'Это не резервная копия приложения.';
      final version = records['version'];
      if (version is! int || version < 1 || version > 3)
        return 'Неподдерживаемая версия резервной копии.';
      if (records['settings'] is! Map ||
          [
            'grades',
            'absences',
            if (version >= 2) 'marks',
            if (version >= 3) 'tasks',
          ].any((k) => records[k] is! List)) {
        return 'В резервной копии отсутствуют данные.';
      }
      candidate._applyBackup(records, strict: true);
      if (complete) {
        final settings = Map<String, dynamic>.from(records['settings'] as Map);
        settings.putIfAbsent('transparency', () => 1);
        settings.putIfAbsent('transparencyBottomNav', () => true);
        settings.putIfAbsent('transparencyTopBars', () => true);
        final canonical = {...records, 'settings': settings};
        if (!_equalValue(canonical, candidate.exportMap()))
          throw const FormatException();
        extras = _FileExtras.read(parsed);
      }
    } on _DuplicateBackupRecords {
      return 'В копии есть повторяющиеся записи. Текущие данные не изменены.';
    } catch (_) {
      return 'Не удалось прочитать данные. Проверьте целостность файла.';
    } finally {
      candidate.dispose();
    }
    _restoringFile = true;
    final revision = _recordRevision;
    bool armed = false;
    bool conflict() => revision != _recordRevision;
    try {
      if (!_recoveryRequired && !await flushData())
        return 'Сначала сохраните текущие изменения.';
      await _cacheWriteDone?.future;
      // No new journal snapshots may overwrite the restore. An edit arriving
      // during I/O wins: roll back the file and flush that newer local edit.
      if (conflict()) return 'Журнал изменился. Повторите восстановление.';
      _fileWriting = true;
      final writes = <String, Object?>{
        'watchGeneration': journalNow().microsecondsSinceEpoch,
        AppStore._kData: jsonEncode(candidate.exportMap()),
        'personalAlerts': extras == null
            ? null
            : [for (final e in extras.personal.entries) '${e.value}|${e.key}'],
        'skippedAlerts': extras?.skipped,
        if (extras != null) ...{
          AppStore._kSched: jsonEncode([
            for (final d in extras.days) d.toJson(),
          ]),
          for (final key in _portableFields) key: extras.preferences[key],
        },
      };
      writes.removeWhere((k, v) => _equalValue(_prefs.get(k), v));
      final before = {for (final k in writes.keys) k: _prefs.get(k)};
      if (!await _prefs.setString(_restoreUndo, jsonEncode(before)))
        throw StateError('Undo write failed');
      armed = true;
      for (final e in writes.entries) {
        if (conflict()) throw StateError('Concurrent edit');
        await _writeKey(_prefs, e.key, e.value);
      }
      if (conflict()) throw StateError('Concurrent edit');
      if (!await _prefs.remove(_restoreUndo)) throw StateError('Commit failed');
      // A late edit can also land while the OS clears the commit marker.
      if (conflict()) {
        if (!await _prefs.setString(_restoreUndo, jsonEncode(before))) {
          _recoveryRequired = true;
          _protectedOriginal = false;
          _notifyRestored();
          return 'Запись прервана. Перезапустите Journal и проверьте данные.';
        }
        throw StateError('Concurrent edit');
      }
      armed = false;
      settings = candidate.settings;
      grades = candidate.grades;
      marks = candidate.marks;
      absences = candidate.absences;
      tasks = candidate.tasks;
      _absenceVersion++;
      _taskIndex = null;
      personal
        ..clear()
        ..addAll(extras?.personal ?? const {});
      if (extras != null) {
        _cache.restore(extras.days);
        _cacheDirty = false;
      }
      _cache.clearMissing();
      _saveFailed = _recoveryRequired = _dataDirty = false;
      _notifyRestored();
      return null;
    } catch (_) {
      try {
        await _prefs.reload();
        if (armed && !await _undoRestore(_prefs)) {
          _recoveryRequired = true;
          _protectedOriginal = false;
          _notifyRestored();
          return 'Запись прервана. Освободите место и перезапустите Journal для восстановления оригинала.';
        }
      } catch (_) {
        return 'Не удалось обратиться к хранилищу. Перезапустите Journal.';
      }
      return conflict()
          ? 'Журнал изменился. Повторите импорт после сохранения правок.'
          : 'Не удалось сохранить копию. Текущие данные не изменены.';
    } finally {
      _fileWriting = _restoringFile = false;
      if (_dataDirty && conflict() && !_recoveryRequired) await flushData();
      if (_cacheDirty && !_recoveryRequired) flushScheduleCache();
    }
  }
}
