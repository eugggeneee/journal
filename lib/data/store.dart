import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/dates.dart';
import '../logic/bells.dart';
import '../logic/limits.dart';
import '../logic/release_updates.dart';
import 'models.dart';
import 'journal_encoder.dart';
import 'task_index.dart';

part 'journal_backup.dart';
part 'widget_store_v2.dart';

/// Всё состояние приложения + сохранение на устройстве.
class AppStore extends ChangeNotifier {
  AppStore._(this._prefs) : _widgetEpoch = _prefs.getInt('widgetEpoch') ?? 0;
  // Keep this instance bound to its original data, even after prefs.reload()
  // in another engine. Old jobs must not adopt a newer disclosure policy.
  int _widgetEpoch;
  bool _backgroundStore = false;
  int get widgetEpoch => _widgetEpoch;
  bool get currentWidgetEpoch =>
      _widgetEpoch == (_prefs.getInt('widgetEpoch') ?? 0);

  // SharedPreferences updates its Dart cache before native persistence.
  // Keep the intended device gate and await its durable writes before sync.
  bool? _widgetPersonalOverride, _widgetRoomsOverride;
  final _widgetPolicyWrites = <Future<void>>{};
  bool _widgetPolicyFailed = false;

  void _trackWidgetPolicyWrite(Future<bool> operation) {
    late final Future<void> tracked;
    tracked = operation
        .then<void>(
          (ok) {
            if (!ok) _widgetPolicyFailed = true;
          },
          onError: (Object _) {
            _widgetPolicyFailed = true;
          },
        )
        .whenComplete(() => _widgetPolicyWrites.remove(tracked));
    _widgetPolicyWrites.add(tracked);
  }

  void _invalidateWidgets() {
    final persisted = _prefs.getInt('widgetEpoch') ?? 0;
    _widgetEpoch = (_widgetEpoch > persisted ? _widgetEpoch : persisted) + 1;
    _trackWidgetPolicyWrite(_prefs.setInt('widgetEpoch', _widgetEpoch));
    _trackWidgetPolicyWrite(_prefs.remove('widgetV2Background'));
  }

  Future<bool> _settleWidgetPolicy() async {
    while (_widgetPolicyWrites.isNotEmpty) {
      await Future.wait(_widgetPolicyWrites.toList());
    }
    if (!_widgetPolicyFailed) return currentWidgetEpoch;
    // Retry the latest intended gate, never an old failed value.
    _widgetPolicyFailed = false;
    _trackWidgetPolicyWrite(_prefs.setInt('widgetEpoch', _widgetEpoch));
    _trackWidgetPolicyWrite(
      _prefs.setBool('widgetV2Personal', widgetV2Personal),
    );
    _trackWidgetPolicyWrite(_prefs.setBool('widgetV2Rooms', widgetV2Rooms));
    _trackWidgetPolicyWrite(_prefs.remove('widgetV2Background'));
    while (_widgetPolicyWrites.isNotEmpty) {
      await Future.wait(_widgetPolicyWrites.toList());
    }
    return !_widgetPolicyFailed && currentWidgetEpoch;
  }

  final SharedPreferences _prefs;
  late final releases = ReleaseUpdates(_prefs);

  static const _kData = 'data_v1';
  static const _kSched = 'sched_v1';
  static const _kBackupId = 'journal';
  static const maxCached = 400;
  static const maxBackupInputBytes = 8 * 1024 * 1024;

  /// Порог в байтах одинаков для файла и скопированного текста. Не создаём
  /// вторую полную копию строки только для подсчёта её размера в UTF-8.
  static bool exceedsBackupInputLimit(String text) {
    if (text.length > maxBackupInputBytes) return true;
    var bytes = 0;
    for (final rune in text.runes) {
      bytes += rune <= 0x7f
          ? 1
          : rune <= 0x7ff
          ? 2
          : rune <= 0xffff
          ? 3
          : 4;
      if (bytes > maxBackupInputBytes) return true;
    }
    return false;
  }

  // Разрешения и видимость на заблокированном экране относятся к устройству.
  bool get lessonAlerts => _prefs.getBool('lessonAlerts') ?? false;
  bool get taskAlerts => _prefs.getBool('taskAlerts') ?? false;
  bool get checkSchedule => _prefs.getBool('checkSchedule') ?? false;
  bool get quietHours => _prefs.getBool('quietHours') ?? false;
  bool get quietSkip => _prefs.getBool('quietSkip') ?? false;
  bool get quietPersonal => _prefs.getBool('quietPersonal') ?? false;
  bool get digestAlerts => _prefs.getBool('digestAlerts') ?? false;
  bool get newTaskAlerts => _prefs.getBool('newTaskAlerts') ?? false;
  bool get personalTasks => _prefs.getBool('personalTasks') ?? true;
  bool get personalMarks => _prefs.getBool('personalMarks') ?? true;
  bool get hasAlerts =>
      lessonAlerts ||
      endAlerts ||
      taskAlerts ||
      digestAlerts ||
      newTaskAlerts ||
      personal.isNotEmpty;
  int get watchGeneration => _prefs.getInt('watchGeneration') ?? 0;
  late final personal = <String, int>{
    for (final item in _prefs.getStringList('personalAlerts') ?? <String>[])
      if (item.contains('|') && int.tryParse(item.split('|').first) != null)
        item.substring(item.indexOf('|') + 1): int.parse(item.split('|').first),
  };

  void setPersonal(String key, int? rule) {
    if (rule == null) {
      personal.remove(key);
    } else {
      personal[key] = rule;
    }
    _savePersonal();
    notifyListeners();
  }

  void _savePersonal() {
    unawaited(
      _prefs.setStringList('personalAlerts', [
        for (final entry in personal.entries) '${entry.value}|${entry.key}',
      ]),
    );
  }

  static bool _isPersonalAlert(String? route) =>
      route != null && (route.startsWith('task/') || route.startsWith('mark/'));

  bool get hasLegacyAlertSkips =>
      (_prefs.getStringList('skippedAlerts') ?? const <String>[]).any(
        (item) => !item.startsWith('route/'),
      );

  bool skipped(int id, DateTime at, {String? route}) {
    final stamp = at.millisecondsSinceEpoch;
    final items = _prefs.getStringList('skippedAlerts') ?? const <String>[];
    return items.contains(
      _isPersonalAlert(route) ? 'route/$route/$stamp' : '$id/$stamp',
    );
  }

  /// Переносит отмены только по точному старому номеру и времени.
  /// Вызывается при построении очереди, в том числе из build. Не рассылаем
  /// уведомления об изменении: текущая очередь уже учитывает перенос.
  void migrateLegacyPersonalAlertSkips(
    Map<int, ({DateTime at, String route})> active,
  ) {
    if (active.isEmpty) return;
    final items = (_prefs.getStringList('skippedAlerts') ?? const <String>[])
        .toSet();
    var changed = false;
    for (final entry in active.entries) {
      final stamp = entry.value.at.millisecondsSinceEpoch;
      if (!items.remove('${entry.key}/$stamp')) continue;
      items.add('route/${entry.value.route}/$stamp');
      changed = true;
    }
    if (changed) {
      unawaited(_prefs.setStringList('skippedAlerts', items.toList()));
    }
  }

  void skipAlert(int id, DateTime at, {String? route}) {
    final now = journalNow().millisecondsSinceEpoch;
    final stamp = at.millisecondsSinceEpoch;
    final items = (_prefs.getStringList('skippedAlerts') ?? const <String>[])
        .where(
          (s) => (int.tryParse(s.substring(s.lastIndexOf('/') + 1)) ?? 0) > now,
        )
        .toSet();
    // Личное напоминание принадлежит записи, а не номеру запроса ОС:
    // при коллизии хеша номер может измениться после удаления другого правила.
    items.add(_isPersonalAlert(route) ? 'route/$route/$stamp' : '$id/$stamp');
    unawaited(_prefs.setStringList('skippedAlerts', items.toList()));
    notifyListeners();
  }

  void disableAlerts() {
    personal.clear();
    unawaited(_prefs.remove('personalAlerts'));
    unawaited(_prefs.remove('skippedAlerts'));
    setAlerts(
      lessons: false,
      tasks: false,
      end: false,
      digest: false,
      newTasks: false,
    );
  }

  bool get firstOnly => _prefs.getBool('firstOnly') ?? true;
  bool get endAlerts => _prefs.getBool('endAlerts') ?? false;
  bool get morningAlerts => _prefs.getBool('morningAlerts') ?? false;
  int get morningHour => (_prefs.getInt('morningHour') ?? 8).clamp(6, 10);
  bool get alertDetails => _prefs.getBool('alertDetails') ?? false;
  int get alertLead => (_prefs.getInt('alertLead') ?? 30).clamp(1, 60);
  int get alertHour => (_prefs.getInt('alertHour') ?? 19).clamp(0, 23);

  void setAlerts({
    bool? lessons,
    bool? tasks,
    bool? details,
    int? lead,
    int? hour,
    bool? first,
    bool? end,
    bool? morning,
    int? morningTime,
    bool? digest,
    bool? newTasks,
    bool? individualTasks,
    bool? individualMarks,
    bool? check,
    bool? quiet,
    bool? skipNight,
    bool? respectNight,
  }) {
    if (check != null && check != checkSchedule) {
      unawaited(
        _prefs.setInt('watchGeneration', journalNow().microsecondsSinceEpoch),
      );
      unawaited(_prefs.setBool('checkSchedule', check));
      _unpublished.clear();
    }
    if (digest != null) unawaited(_prefs.setBool('digestAlerts', digest));
    if (newTasks != null) unawaited(_prefs.setBool('newTaskAlerts', newTasks));
    if (individualTasks != null)
      unawaited(_prefs.setBool('personalTasks', individualTasks));
    if (individualMarks != null)
      unawaited(_prefs.setBool('personalMarks', individualMarks));
    if (quiet != null) unawaited(_prefs.setBool('quietHours', quiet));
    if (skipNight != null) unawaited(_prefs.setBool('quietSkip', skipNight));
    if (respectNight != null)
      unawaited(_prefs.setBool('quietPersonal', respectNight));
    if (first != null) unawaited(_prefs.setBool('firstOnly', first));
    if (end != null) unawaited(_prefs.setBool('endAlerts', end));
    if (morning != null) unawaited(_prefs.setBool('morningAlerts', morning));
    if (morningTime != null)
      unawaited(_prefs.setInt('morningHour', morningTime.clamp(6, 10)));
    if (lessons != null) unawaited(_prefs.setBool('lessonAlerts', lessons));
    if (tasks != null) unawaited(_prefs.setBool('taskAlerts', tasks));
    if (details != null) unawaited(_prefs.setBool('alertDetails', details));
    if (lead != null) unawaited(_prefs.setInt('alertLead', lead.clamp(1, 60)));
    if (hour != null) unawaited(_prefs.setInt('alertHour', hour.clamp(0, 23)));
    notifyListeners();
  }

  Settings settings = Settings();
  List<Grade> grades = [];
  List<Absence> absences = [];
  List<DayMark> marks = [];
  List<Task> tasks = [];
  int _absenceVersion = 0;
  Timer? _cacheSaveTimer;
  bool _cacheDirty = false;
  bool _cacheWriting = false;
  bool _cacheLastStored = true;
  Completer<void>? _cacheWriteDone;
  bool _restoringFile = false;
  bool _fileWriting = false;
  int _recordRevision = 0;
  bool _cacheFlushQueued = false;
  bool _cacheDisposed = false;
  final Map<String, DaySchedule> _cache = {}; // 'группа|yyyy-MM-dd'
  bool get hasGroup => settings.group.isNotEmpty;
  int get absencesVersion => _absenceVersion;

  static Future<AppStore> load({bool background = false}) async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.containsKey(_restoreUndo)) {
      if (background || !await _undoRestore(prefs)) {
        return AppStore._(prefs).._recoveryRequired = true;
      }
    }
    for (final obsolete in ['publishedAlerts', 'changeAlerts']) {
      if (prefs.containsKey(obsolete)) await prefs.remove(obsolete);
    }
    if (!background) await _migrateDesktopWidgets(prefs);
    final s = AppStore._(prefs).._backgroundStore = background;
    await s._readData();
    s._readCache();
    s._trimSchedules();
    return s;
  }

  // ───────────────────────── чтение ─────────────────────────

  bool _recoveryRequired = false;
  bool _protectedOriginal = false;
  bool get recoveryRequired => _recoveryRequired;
  bool get originalProtected => _protectedOriginal;

  Future<void> _readData() async {
    final raw = _prefs.getString(_kData);
    if (raw == null) return;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map ||
          decoded['settings'] is! Map ||
          decoded['grades'] is! List ||
          decoded['absences'] is! List ||
          (decoded['version'] == 3 &&
              (decoded['marks'] is! List || decoded['tasks'] is! List)) ||
          (decoded['version'] is int && decoded['version'] > 3)) {
        throw const FormatException();
      }
      _applyBackup(decoded, strict: true);
    } catch (_) {
      _recoveryRequired = true;
      // Никогда не заменяем предыдущий повреждённый экземпляр.
      if (_prefs.getKeys().any(
        (key) => key.startsWith('data_v1_recovery') && _prefs.get(key) == raw,
      )) {
        await _prefs.reload();
        _protectedOriginal = _prefs.getKeys().any(
          (key) => key.startsWith('data_v1_recovery') && _prefs.get(key) == raw,
        );
        if (_protectedOriginal) return;
      }
      var key = 'data_v1_recovery';
      if (_prefs.containsKey(key))
        key = '${key}_${journalNow().microsecondsSinceEpoch}';
      try {
        if (!_prefs.containsKey(key))
          _protectedOriginal = await _prefs.setString(key, raw);
      } catch (_) {
        _protectedOriginal = false;
      }
    }
  }

  void _applyBackup(Object? decoded, {bool strict = false}) {
    final j = Map<String, dynamic>.from(decoded as Map);
    List<T> records<T>(String key, T? Function(Object?) parse) {
      final raw = (j[key] as List?) ?? const [];
      if (strict && j['version'] == 3) {
        for (final item in raw) {
          if (item is! Map) throw FormatException(key);
          void integer(String field, int min, int max) {
            final value = item[field];
            if (value is! int || value < min || value > max)
              throw FormatException(key);
          }

          if (key == 'grades') {
            integer('v', 1, 10);
          } else {
            // Ручной пропуск допускает восьмую пару вне сетки сайта.
            integer('l', 0, key == 'absences' ? 8 : 7);
            if (key == 'absences') integer('h', 1, 2);
          }
        }
      }
      final result = raw.map(parse).whereType<T>().toList();
      if (strict && result.length != raw.length) throw FormatException(key);
      return result;
    }

    // Сначала разбираем всю копию: ошибка в последнем разделе не меняет предыдущие.
    final restoredSettings = Settings.fromJson(j['settings'], strict: strict);
    final restoredGrades = records('grades', Grade.tryFromJson);
    final restoredAbsences = records('absences', Absence.tryFromJson);
    final restoredMarks = records('marks', DayMark.tryFromJson);
    final restoredTasks = records('tasks', Task.tryFromJson);
    if (strict) {
      _uniqueBackupKeys(restoredGrades.map((record) => record.id));
      _uniqueBackupKeys(restoredAbsences.map((record) => record.id));
      _uniqueBackupKeys(restoredMarks.map((record) => record.id));
      _uniqueBackupKeys(restoredTasks.map((record) => record.id));
      // У пропусков без номера пары допустимы несколько записей за день.
      _uniqueBackupKeys(
        restoredAbsences
            .where((record) => record.lesson > 0)
            .map((record) => (dateOnly(record.date), record.lesson)),
      );
      _uniqueBackupKeys(
        restoredMarks.map((record) => (dateOnly(record.date), record.lesson)),
      );
    }
    settings = restoredSettings;
    grades = restoredGrades;
    absences = restoredAbsences;
    _absenceVersion = absences.isEmpty ? 0 : 1;
    marks = restoredMarks;
    tasks = restoredTasks;
    _taskIndex = null;
  }

  static void _uniqueBackupKeys<T>(Iterable<T> keys) {
    final seen = <T>{};
    for (final key in keys) {
      if (!seen.add(key)) throw const _DuplicateBackupRecords();
    }
  }

  void _readCache() {
    final raw = _prefs.getString(_kSched);
    if (raw == null) return;
    try {
      for (final e in (jsonDecode(raw) as List)) {
        final s = DaySchedule.tryFromJson(e);
        if (s != null) _cache['${s.group}|${ymd(s.date)}'] = s;
      }
    } catch (_) {}
  }

  // ───────────────────────── запись ─────────────────────────

  Map<String, dynamic> exportMap() => {
    'app': _kBackupId,
    'version': 3,
    'settings': settings.toJson(),
    'grades': grades.map((g) => g.toJson()).toList(),
    'absences': absences.map((a) => a.toJson()).toList(),
    'marks': marks.map((m) => m.toJson()).toList(),
    'tasks': tasks.map((t) => t.toJson()).toList(),
  };

  final _encoder = JournalEncoder();
  bool _dataDirty = false;
  Future<bool>? _writingData;
  bool _saveFailed = false;
  bool get saveFailed => _saveFailed;

  void _saveData() {
    _dataDirty = true;
    unawaited(flushData());
  }

  /// Пока платформа пишет, собираем правки в следующий актуальный снимок.
  /// Отказ не запускает бесконечный повтор и не откатывает новые правки.
  Future<bool> flushData() {
    if (_recoveryRequired || _fileWriting) return Future.value(false);
    if (!_dataDirty && _writingData == null) return Future.value(true);
    return _writingData ??= _writeSnapshots();
  }

  Future<bool> _writeSnapshots() async {
    bool stored;
    do {
      _dataDirty = false;
      try {
        final value = _encoder.snapshot(
          settings,
          grades,
          absences,
          marks,
          tasks,
        );
        final text = value is String ? value : await value;
        stored = await _prefs.setString(_kData, text);
      } catch (_) {
        stored = false;
      }
    } while (_dataDirty);
    _dataDirty = !stored;
    _writingData = null;
    if (_saveFailed != !stored) {
      _saveFailed = !stored;
      if (!_cacheDisposed) notifyListeners();
    }
    return stored;
  }

  /// Ставит последнюю копию кэша в очередь записи SharedPreferences.
  /// Вызывается также перед уходом в фон. Журнал и настройки не ждут таймер.
  void flushScheduleCache() {
    _cacheSaveTimer?.cancel();
    _cacheSaveTimer = null;
    if (!_cacheDirty || _restoringFile) return;
    if (_cacheWriting) {
      _cacheFlushQueued = true;
      return;
    }
    _cacheWriting = true;
    _cacheWriteDone = Completer<void>();
    _cacheDirty = false;
    final snapshot = jsonEncode(_cache.values.map((s) => s.toJson()).toList());
    unawaited(
      _prefs
          .setString(_kSched, snapshot)
          .then<void>(
            _finishCacheWrite,
            onError: (Object _) => _finishCacheWrite(false),
          ),
    );
  }

  void _finishCacheWrite(bool stored) {
    _cacheLastStored = stored;
    _cacheWriting = false;
    _cacheWriteDone?.complete();
    _cacheWriteDone = null;
    if (!stored) _cacheDirty = true;
    if (_cacheFlushQueued) {
      _cacheFlushQueued = false;
      // Writes cannot complete out of order. An old failure never reinstates
      // its snapshot: the next write always reads the latest in-memory cache.
      flushScheduleCache();
    }
  }

  bool get widgetPublicationReady =>
      !_backgroundStore &&
      !_cacheDisposed &&
      !_restoringFile &&
      !_fileWriting &&
      !_dataDirty &&
      _writingData == null &&
      !_cacheDirty &&
      !_cacheWriting &&
      _widgetPolicyWrites.isEmpty &&
      !_widgetPolicyFailed &&
      currentWidgetEpoch;

  /// The foreground publication tick must follow durable journal/cache
  /// writes. Otherwise a background engine starting after that tick could
  /// legitimately win with an older disk snapshot.
  Future<bool> prepareWidgetPublication() async {
    if (_backgroundStore) return false;
    for (var pass = 0; pass < 6; pass++) {
      if (_cacheDisposed || _restoringFile || _fileWriting) return false;
      final records = _recordRevision;
      final epoch = _widgetEpoch;
      if (!await _settleWidgetPolicy()) return false;
      if (_cacheDisposed || _restoringFile || _fileWriting) return false;
      // Recovery never publishes the damaged original: an empty projection
      // still has to replace any older native widget.
      if (_recoveryRequired) return currentWidgetEpoch;
      if (!await flushData()) return false;
      flushScheduleCache();
      await _cacheWriteDone?.future;
      if (!_cacheLastStored) return false;
      if (_cacheDisposed || _restoringFile || _fileWriting) return false;
      if (records == _recordRevision &&
          epoch == _widgetEpoch &&
          !_dataDirty &&
          _writingData == null &&
          !_cacheDirty &&
          !_cacheWriting &&
          _widgetPolicyWrites.isEmpty &&
          !_widgetPolicyFailed &&
          currentWidgetEpoch) {
        return true;
      }
    }
    // Continuous edits/pending writes are retried by WidgetSync, not spun on.
    return false;
  }

  @override
  void dispose() {
    flushScheduleCache();
    _cacheDisposed = true;
    super.dispose();
  }

  void _notifyRestored() => notifyListeners();
  void _notifyWidgetPolicy() => notifyListeners();

  void _changed() {
    _recordRevision++;
    _saveData();
    notifyListeners();
  }

  // ───────────────────────── кэш расписания ─────────────────────────

  // Только положительный ответ об отсутствии публикации. Не записываем
  // фиктивное пустое расписание, которое перекрыло бы следующую загрузку.
  final Map<String, DateTime> _unpublished = {};

  DateTime? missingPublication(String group, DateTime day) =>
      _unpublished['$group|${ymd(day)}'];

  void recordPublicationCheck(String group, DateTime day, DateTime? missingAt) {
    if (_cacheDisposed || group != settings.group) return;
    final key = '$group|${ymd(day)}';
    final last = _unpublished[key];
    if (missingAt == null) {
      if (_unpublished.remove(key) == null) return;
    } else {
      if (_cache.containsKey(key) || (last != null && !missingAt.isAfter(last)))
        return;
      _unpublished[key] = missingAt;
      if (_unpublished.length > maxCached)
        _unpublished.remove(_unpublished.keys.first);
    }
    notifyListeners();
  }

  DaySchedule? cachedSchedule(String group, DateTime date) =>
      _cache['$group|${ymd(date)}'];

  // Only foreground navigation changes eviction order. The next cache write
  // persists the order together with the data that could evict an older day.
  DaySchedule? visitSchedule(String group, DateTime date) {
    final key = '$group|${ymd(date)}';
    final cached = _cache.remove(key);
    if (cached != null) _cache[key] = cached;
    return cached;
  }

  Iterable<DaySchedule> schedulesFor(String group) =>
      _cache.values.where((s) => s.group == group);

  void _trimSchedules() {
    final overflow = _cache.length - maxCached;
    if (overflow <= 0) return;
    final entries = _cache.entries.toList();
    for (var i = 0; i < overflow; i++) {
      _cache.remove(entries[i].key);
    }
  }

  void putSchedule(
    DaySchedule s, {
    bool deferCacheWrite = false,
    bool memoryOnly = false,
  }) {
    if (_cacheDisposed) return;
    _unpublished.remove('${s.group}|${ymd(s.date)}');
    final key = '${s.group}|${ymd(s.date)}';
    _cache.remove(key);
    _cache[key] = s;
    _trimSchedules();
    if (memoryOnly) return;
    _cacheDirty = true;
    if (deferCacheWrite) {
      // Fixed window: a stream of results cannot postpone the save forever.
      _cacheSaveTimer ??= Timer(
        const Duration(milliseconds: 240),
        flushScheduleCache,
      );
    } else {
      flushScheduleCache();
    }
    // Even before disk IO, opening the same day shows in-memory data at once.
    notifyListeners();
  }

  // ───────────────────────── отметки ─────────────────────────

  void saveGrade(Grade g) {
    final i = grades.indexWhere((x) => x.id == g.id);
    if (i >= 0) {
      grades[i] = g;
    } else {
      grades.add(g);
    }
    _changed();
  }

  void deleteGrade(String id) {
    grades.removeWhere((g) => g.id == id);
    _changed();
  }

  List<Grade> gradesOf(String subject) =>
      grades.where((g) => g.subject == subject).toList();

  /// Предмет последней по дате отметки — удобная подсказка при добавлении новой.
  String? get lastGradeSubject {
    if (grades.isEmpty) return null;
    final sorted = [...grades]
      ..sort((a, b) {
        final c = a.date.compareTo(b.date);
        return c != 0 ? c : compareGradeIds(a.id, b.id);
      });
    return sorted.last.subject;
  }

  // ───────────────────────── задания ─────────────────────────

  void saveTask(Task t) {
    final i = tasks.indexWhere((x) => x.id == t.id);
    if (i >= 0) {
      tasks[i] = t;
    } else {
      tasks.add(t);
    }
    _changed();
  }

  VoidCallback deleteTask(String id) {
    final i = tasks.indexWhere((t) => t.id == id);
    if (i < 0) return () {};
    final task = tasks.removeAt(i);
    final key = 'task/$id';
    final rule = personal.remove(key);
    if (rule != null) _savePersonal();
    _changed();
    return () {
      if (tasks.any((t) => t.id == id)) return;
      tasks.insert(i.clamp(0, tasks.length), task);
      if (rule != null) {
        personal[key] = rule;
        _savePersonal();
      }
      _changed();
    };
  }

  Future<bool> clearRecords(String category) {
    switch (category) {
      case 'grades':
        grades.clear();
      case 'absences':
        absences.clear();
        _absenceVersion++;
      case 'marks':
        marks.clear();
        personal.removeWhere((k, _) => k.startsWith('mark/'));
        _savePersonal();
      case 'tasks':
        tasks.clear();
        personal.removeWhere((k, _) => k.startsWith('task/'));
        _savePersonal();
      default:
        throw ArgumentError.value(category);
    }
    _invalidateWidgets();
    _changed();
    return flushData();
  }

  void toggleTask(String id) {
    final i = tasks.indexWhere((t) => t.id == id);
    if (i < 0) return;
    tasks[i] = tasks[i].copyWith(done: !tasks[i].done);
    _changed();
  }

  TaskIndex? _taskIndex;
  TaskIndex get taskIndex {
    final index = _taskIndex;
    if (index != null && index.matches(tasks)) return index;
    return _taskIndex = TaskIndex(tasks);
  }

  List<Task> tasksForLesson(DateTime date, int lesson) =>
      taskIndex.forLesson(date, lesson);

  List<Task> get openTasks => taskIndex.open;

  // ───────────────────────── пропуски ─────────────────────────

  /// Один пропуск на пару в день: повторное добавление заменяет предыдущий.
  void _putAbsence(Absence a) {
    if (a.lesson > 0) {
      absences.removeWhere(
        (x) => x.id != a.id && x.lesson == a.lesson && sameDay(x.date, a.date),
      );
    }
    final i = absences.indexWhere((x) => x.id == a.id);
    if (i >= 0) {
      absences[i] = a;
    } else {
      absences.add(a);
    }
  }

  void saveAbsence(Absence a) {
    _putAbsence(a);
    _absenceVersion++;
    _changed();
  }

  /// Сохраняет сразу несколько пропусков (одним обновлением интерфейса).
  void saveAbsences(Iterable<Absence> list) {
    for (final a in list) {
      _putAbsence(a);
    }
    _absenceVersion++;
    _changed();
  }

  void deleteAbsence(String id) {
    absences.removeWhere((a) => a.id == id);
    _absenceVersion++;
    _changed();
  }

  /// Удаляет пропуски дня; если [lessons] задан — только эти пары.
  void clearAbsencesOn(DateTime date, {Set<int>? lessons}) {
    absences.removeWhere(
      (a) =>
          sameDay(a.date, date) &&
          (lessons == null || lessons.contains(a.lesson)),
    );
    _absenceVersion++;
    _changed();
  }

  /// Снимок дня и его восстановление — основа для «Отменить» в любой операции с пропусками.
  List<Absence> snapshotDay(DateTime date) => absencesOn(date);

  void restoreDay(DateTime date, List<Absence> snapshot) {
    restoreDays({date: snapshot});
  }

  /// Отмена переноса не публикует промежуточный снимок без исходной записи.
  void restoreDays(Map<DateTime, List<Absence>> snapshots) {
    absences.removeWhere(
      (a) => snapshots.keys.any((day) => sameDay(a.date, day)),
    );
    absences.addAll(snapshots.values.expand((day) => day));
    _absenceVersion++;
    _changed();
  }

  Absence? absenceFor(DateTime date, int lesson) {
    if (lesson <= 0) return null;
    for (final a in absences) {
      if (a.lesson == lesson && sameDay(a.date, date)) return a;
    }
    return null;
  }

  List<Absence> absencesOn(DateTime date) =>
      absences.where((a) => sameDay(a.date, date)).toList();

  // ───────────────────────── пометки к дате ─────────────────────────

  /// Одна пометка на пару (или на весь день) в день: новая заменяет прежнюю.
  void _putMark(DayMark m) {
    marks.removeWhere(
      (x) => x.id != m.id && x.lesson == m.lesson && sameDay(x.date, m.date),
    );
    final i = marks.indexWhere((x) => x.id == m.id);
    if (i >= 0) {
      marks[i] = m;
    } else {
      marks.add(m);
    }
  }

  void saveMark(DayMark m) {
    _putMark(m);
    _changed();
  }

  void deleteMark(String id) {
    marks.removeWhere((m) => m.id == id);
    _changed();
  }

  List<DayMark> marksOn(DateTime date) {
    final list = marks.where((m) => sameDay(m.date, date)).toList()
      ..sort((a, b) => a.lesson.compareTo(b.lesson));
    return list;
  }

  DayMark? markFor(DateTime date, int lesson) {
    for (final m in marks) {
      if (m.lesson == lesson && sameDay(m.date, date)) return m;
    }
    return null;
  }

  /// Снимок пометок дня и его восстановление — для «Отменить».
  List<DayMark> snapshotMarks(DateTime date) => marksOn(date);

  void restoreMarks(DateTime date, List<DayMark> snapshot) {
    marks.removeWhere((m) => sameDay(m.date, date));
    marks.addAll(snapshot);
    _changed();
  }

  // ───────────────────────── звонки ─────────────────────────

  /// Какие звонки действуют в этот день: день с пометкой «Сокращённый день» идёт по своему расписанию звонков,
  /// остальные дни по будням или субботе. Пометку достаточно поставить, звонки подставятся сами.
  String bellKeyOn(DateTime date) =>
      markFor(date, 0)?.label == kShortDayMark ? kBellShort : bellKeyFor(date);

  /// Расписание звонков, действующее в этот день.
  BellProfile bellProfileFor(DateTime date) => settings.bell(bellKeyOn(date));

  /// Время конкретной пары в этот день (null — не задано).
  BellSlot? bellFor(DateTime date, int lesson) => bellProfileFor(date)[lesson];

  void setBellProfile(String key, BellProfile profile) {
    if (!kBellKeys.contains(key)) return;
    if (!onboarded) settings.confirmedBells.remove(key);
    if (profile.isEmpty && profile.lunchAfter == 0) {
      settings.bells.remove(key);
    } else {
      settings.bells[key] = profile;
    }
    _changed();
  }

  // ───────────────────────── лимиты и семестры ─────────────────────────

  /// Текущий семестр (на сегодня или на указанную дату).
  Semester semesterOn([DateTime? now]) =>
      semesterFor(now ?? journalNow(), settings.semesterSplits);

  int _semesterChange = 0;

  /// Отметки от начала первого семестра до дня перехода включительно.
  List<Grade> semesterResetCandidates(DateTime from) {
    final day = dateOnly(from);
    if (!canEndSemester(day, settings.semesterSplits)) return [];
    final start = semesterOn(day).start;
    return grades.where((grade) {
      final date = dateOnly(grade.date);
      return !date.isBefore(start) && !date.isAfter(day);
    }).toList();
  }

  /// Меняет границу периода без удаления записей (в том числе при отмене возврата).
  bool endFirstSemester(DateTime from) => finishFirstSemester(from) != null;

  /// Удаляются только просмотренные записи. Изменённая после выбора отметка
  /// с тем же ID — другой неизменяемый объект, её не затрагиваем.
  VoidCallback? finishFirstSemester(
    DateTime from, {
    Set<Grade> reset = const {},
  }) {
    final day = dateOnly(from);
    if (!canEndSemester(day, settings.semesterSplits)) return null;
    final originalSettings = settings;
    final year = semesterOn(day).year;
    final split = ymd(day);
    final token = ++_semesterChange;
    final removed = <(int, Grade)>[];
    if (reset.isNotEmpty) {
      final allowed = semesterResetCandidates(day)
          .where(reset.contains)
          .toSet();
      var i = 0;
      grades.removeWhere((grade) {
        final index = i++;
        if (!allowed.contains(grade)) return false;
        removed.add((index, grade));
        return true;
      });
    }
    settings.semesterSplits['$year'] = split;
    _changed();
    // Отмена действует только на этот переход; импорт или новый переход
    // не получают старые записи из предыдущего состояния журнала.
    return () {
      if (_semesterChange != token ||
          !identical(settings, originalSettings) ||
          settings.semesterSplits['$year'] != split)
        return;
      if (removed.isNotEmpty) {
        final existing = grades.map((g) => g.id).toSet();
        final restored = <Grade>[];
        var i = 0;
        for (final (index, grade) in removed) {
          if (!existing.add(grade.id)) continue;
          while (restored.length < index && i < grades.length) {
            restored.add(grades[i++]);
          }
          restored.add(grade);
        }
        grades = restored..addAll(grades.skip(i));
      }
      reopenFirstSemester(year);
    };
  }

  /// Возвращает границу семестра; ранее удалённые записи не восстанавливает.
  void reopenFirstSemester(int year) {
    if (settings.semesterSplits.remove('$year') != null) {
      _semesterChange++;
      _changed();
    }
  }

  int dismissedLevel(String key) => settings.dismissed[key] ?? 0;

  /// Скрывает предупреждение периода [key] до уровня [level] включительно.
  /// Записи о прошлых периодах стираются — месяц или семестр сменился, счётчик начинается заново.
  void dismissLimit(String key, int level) {
    final kind = key.substring(0, 2);
    settings.dismissed.removeWhere((k, _) => k.startsWith(kind) && k != key);
    if ((settings.dismissed[key] ?? 0) >= level) return;
    settings.dismissed[key] = level;
    _changed();
  }

  void undoDismissLimit(String key, int previous) {
    if (previous <= 0) {
      settings.dismissed.remove(key);
    } else {
      settings.dismissed[key] = previous;
    }
    _changed();
  }

  // ───────────────────────── настройки ─────────────────────────

  void setGroup(String group) {
    final g = group.trim();
    if (g.isEmpty || g == settings.group) return;
    _invalidateWidgets();
    unawaited(
      _prefs.setInt('watchGeneration', journalNow().microsecondsSinceEpoch),
    );
    personal.removeWhere((key, rule) => rule < 0 || key.startsWith('pair/'));
    _savePersonal();
    settings.group = g;
    _unpublished.clear();
    _changed();
  }

  bool get onboarded => settings.onboarded;

  bool get bellsReady => kBellKeys.every(
    (key) =>
        settings.confirmedBells.contains(key) &&
        !settings.bell(key).isEmpty &&
        settings.bell(key).problem == null,
  );

  bool confirmBells(String key) {
    if (!kBellKeys.contains(key)) return false;
    final profile = settings.bell(key);
    if (profile.isEmpty || profile.problem != null) return false;
    settings.confirmedBells.add(key);
    _changed();
    return true;
  }

  void setFollowThemeIcon(bool value) {
    if (settings.followThemeIcon == value) return;
    settings.followThemeIcon = value;
    _changed();
  }

  void finishOnboarding() {
    if (settings.onboarded || !hasGroup || !bellsReady) return;
    settings.onboarded = true;
    _changed();
  }

  void setOled(bool value) {
    if (settings.oled == value) return;
    settings.oled = value;
    _changed();
  }

  void setThemeMode(int v) {
    if (v == settings.themeMode || v < 0 || v > 2) return;
    settings.themeMode = v;
    _changed();
  }

  /// Цветовая тема: 'auto' (по системе) или id из палитры приложения.
  void setThemeColor(String id) {
    final v = id.trim();
    if (v.isEmpty || v == settings.themeColor) return;
    settings.themeColor = v;
    _changed();
  }

  void setAbsenceHours(int v) {
    final h = v == 1 ? 1 : 2;
    if (h == settings.absenceHours) return;
    settings.absenceHours = h;
    _changed();
  }

  void setHaptics(bool v) {
    if (v == settings.haptics) return;
    settings.haptics = v;
    _changed();
  }

  /// Анимации: 0 — выразительные, 1 — спокойные, 2 — выключены.
  void setMotion(int v) {
    if (v == settings.motion || v < 0 || v > 2) return;
    settings.motion = v;
    _changed();
  }

  void setTransparency(int v) {
    if (v == settings.transparency || v < 0 || v > 2) return;
    settings.transparency = v;
    _changed();
  }

  void setTransparencyBottomNav(bool v) {
    if (settings.transparencyBottomNav == v) return;
    settings.transparencyBottomNav = v;
    _changed();
  }

  void setTransparencyTopBars(bool v) {
    if (settings.transparencyTopBars == v) return;
    settings.transparencyTopBars = v;
    _changed();
  }

  void setDayCardFolded(bool v) {
    if (v == settings.dayCardFolded) return;
    settings.dayCardFolded = v;
    _changed();
  }

  void setWeekView(bool v) {
    if (v == settings.weekView) return;
    settings.weekView = v;
    _changed();
  }

  /// Цель по предмету (1…10); null снимает цель.
  void setGoal(String subject, int? goal) {
    if (goal == null || goal < 1 || goal > 10) {
      if (settings.goals.remove(subject) == null) return;
    } else {
      if (settings.goals[subject] == goal) return;
      settings.goals[subject] = goal;
    }
    _changed();
  }

  /// Порядок и видимость блоков главной.
  void setHomeLayout(List<String> order, List<String> hidden) {
    settings.homeOrder = normalizeHomeOrder(order);
    settings.homeHidden = hidden.where(kHomeBlocks.contains).toSet().toList();
    _changed();
  }

  void setAutoRefresh(bool v) {
    if (v == settings.autoRefresh) return;
    settings.autoRefresh = v;
    _changed();
  }

  void addExtraSubject(String name) {
    final n = name.trim();
    if (n.isEmpty || settings.extraSubjects.contains(n)) return;
    settings.extraSubjects.add(n);
    _changed();
  }

  // ───────────────────────── предметы ─────────────────────────

  /// Все известные предметы: из расписания, отметок, пропусков и добавленные вручную.
  List<String> knownSubjects() {
    final set = <String>{};
    for (final s in schedulesFor(settings.group)) {
      for (final slot in s.slots) {
        for (final e in slot.entries) {
          set.add(e.subject);
        }
      }
    }
    for (final g in grades) {
      if (g.subject.isNotEmpty) set.add(g.subject);
    }
    for (final a in absences) {
      if (a.subject.isNotEmpty) set.add(a.subject);
    }
    set.addAll(settings.extraSubjects);
    return set.toList()..sort();
  }

  // ───────────────────────── резервная копия ─────────────────────────

  String exportJson() {
    final payload = exportMap();
    final pretty = const JsonEncoder.withIndent('  ').convert(payload);
    if (!exceedsBackupInputLimit(pretty)) return pretty;
    final compact = jsonEncode(payload);
    if (exceedsBackupInputLimit(compact))
      throw const FormatException('Копия больше 8 МиБ');
    return compact;
  }

  /// Возвращает ошибку либо null, когда копия применена в памяти.
  /// Запись через SharedPreferences остаётся асинхронной.
  String? importJson(String text) {
    if (exceedsBackupInputLimit(text)) return 'Копия больше 8 МиБ.';
    try {
      final decoded = jsonDecode(text.trim());
      if (decoded is! Map || (decoded['app'] != _kBackupId)) {
        return 'Это не резервная копия приложения';
      }
      final version = decoded['version'];
      if (version is! int || version < 1 || version > 3)
        return 'Неподдерживаемая версия резервной копии';
      final requiredLists = [
        'grades',
        'absences',
        if (version >= 2) 'marks',
        if (version >= 3) 'tasks',
      ];
      if (decoded['settings'] is! Map ||
          requiredLists.any((key) => decoded[key] is! List)) {
        return 'В резервной копии отсутствуют данные';
      }
      if (_recoveryRequired && !_protectedOriginal)
        return 'Сначала сохраните оригинал. Освободите место и перезапустите Journal.';
      _applyBackup(decoded, strict: true);
      _invalidateWidgets();
      _recoveryRequired = false;
      _unpublished.clear();
      personal.clear();
      unawaited(_prefs.remove('personalAlerts'));
      unawaited(_prefs.remove('skippedAlerts'));
      unawaited(
        _prefs.setInt('watchGeneration', journalNow().microsecondsSinceEpoch),
      );
      _changed();
      return null;
    } on _DuplicateBackupRecords {
      return 'В копии есть повторяющиеся записи. Текущие данные не изменены.';
    } catch (_) {
      return 'Не удалось прочитать данные. Проверьте, что скопирован весь текст.';
    }
  }
}

class _DuplicateBackupRecords implements Exception {
  const _DuplicateBackupRecords();
}
