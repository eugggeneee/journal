import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../bounded_http.dart';
import 'schedule_changes.dart';
import 'schedule_parser.dart';
import 'schedule_service.dart';

const _openMinute = 7 * 60;
const _closeMinute = 22 * 60;
const _notPublished = 'Ещё не опубликовано';
const _noGroup = 'Группа не найдена';
const checkPeriod = Duration(minutes: 15);
const _collegeHost = 'bseumtc.by';
const _hostPauseLabel = 'Сайт просит подождать';
bool inCheckWindow(DateTime now) {
  final local = minskClock(now);
  final minute = local.hour * 60 + local.minute;
  return minute >= _openMinute && minute < _closeMinute;
}

DateTime nextCheck(DateTime now, DateTime? last) {
  final local = minskClock(now);
  final open = minskInstant(local, _openMinute);
  if (now.isBefore(open)) return open;
  final due = last == null || last.isAfter(now) ? now : last.add(checkPeriod);
  final target = due.isBefore(now) ? now : due;
  return target.isBefore(minskInstant(local, _closeMinute))
      ? target
      : minskInstant(local, 1440 + _openMinute);
}

/// The weekend watch is independent of the catalogue, including unpublished
/// Saturday or Monday entries. Each date keeps its own baseline and event.
List<DateTime>? _weekendTargets(DateTime today) => switch (today.weekday) {
  DateTime.thursday => [
    today,
    addDays(today, 1),
    addDays(today, 2),
    addDays(today, 4),
  ],
  DateTime.friday => [today, addDays(today, 1), addDays(today, 3)],
  DateTime.saturday => [today, addDays(today, 2)],
  _ => null,
};

/// Offline preview for settings. Only Sunday–Wednesday can vary by the
/// catalogue passed to [checkDays]; the Thursday–Saturday plan is fixed.
List<DateTime> checkTargetDays(DateTime now) => checkDays(now, '');

// В каталоге нет года. Используем только номер дня и месяца, никогда
// не переходим по ссылке из ответа. Год проверяется по заголовку страницы.
List<DateTime> checkDays(DateTime now, String catalogue) {
  final today = dateOnly(minskClock(now));
  final fixed = _weekendTargets(today);
  if (fixed != null) return fixed;
  final dates = catalogue
      .split('\n')
      .map((line) => line.split(';').last.trim().replaceAll(' ', '%20'))
      .toSet();
  bool listed(DateTime day) =>
      dates.contains(ScheduleService.urlFor(day).toString());
  final days = <DateTime>[];
  for (int n = 0; n <= 6 && days.length < 2; n++) {
    final day = addDays(today, n);
    if (day.weekday == DateTime.sunday && !listed(day)) continue;
    if (day.weekday == DateTime.saturday && n > 0 && !listed(day)) continue;
    days.add(day);
  }
  return days;
}

typedef _DayProbe = ({
  Map<String, Object?>? row,
  DaySchedule? snapshot,
  DaySchedule? cached,
  DateTime started,
  int lease,
});

typedef CheckEvent = ({int id, DateTime day, bool changed, int count});
typedef CheckRecord = ({
  DateTime attempt,
  DateTime? success,
  String status,
  DateTime day,
});

class ScheduleCheckCoordinator {
  ScheduleCheckCoordinator(
    this.store, {
    http.Client? client,
    Database? database,
    this.clock = journalNow,
    this.background = false,
    this.stillCurrent,
  }) : _client = client ?? http.Client(),
       _database = database;
  final AppStore store;
  final DateTime Function() clock;
  final bool background;
  final Future<bool> Function()? stillCurrent;
  final http.Client _client;
  late final _service = ScheduleService(
    client: _client,
    requestTimeout: const Duration(seconds: 6),
  );
  Database? _database;
  bool _closed = false;
  final _running = <String, Future<DayState>>{};
  bool get enabled =>
      !_closed && store.checkSchedule && store.hasGroup && store.onboarded;
  String get _group => store.settings.group;
  Future<Database> get _db async => _database ??= await openDatabase(
    '${await getDatabasesPath()}/journal_checks.db',
    version: schemaVersion,
    onUpgrade: upgrade,
    onCreate: create,
  );
  static const schemaVersion = 6;

  static Future<void> upgrade(Database db, int old, int _) async {
    await _cycles(db);
    await _hostPauses(db);
    await _dayClaims(db);
    if (old < 3) {
      await db.execute('ALTER TABLE probes ADD COLUMN automatic INTEGER');
      await db.execute('ALTER TABLE probes ADD COLUMN lag INTEGER');
      await db.execute('ALTER TABLE events ADD COLUMN detected INTEGER');
      await db.execute('ALTER TABLE events ADD COLUMN requested INTEGER');
    }
    if (old < 5) {
      await db.execute('ALTER TABLE events ADD COLUMN claimed_until INTEGER');
    }
    if (old < 6) {
      // Preserve the history while retiring any delivery leases from beta.11.
      await db.update('events', {'pending': 0, 'claimed_until': null});
    }
  }

  static Future<void> _cycles(Database db) async {
    await db.execute(
      '''CREATE TABLE IF NOT EXISTS cycles (
      g TEXT PRIMARY KEY, generation INTEGER, attempted INTEGER, started INTEGER)''',
    );
  }

  static Future<void> _hostPauses(DatabaseExecutor db) =>
      db.execute('''CREATE TABLE IF NOT EXISTS host_pauses (
    host TEXT PRIMARY KEY, retry_at INTEGER NOT NULL)''');

  static Future<void> _dayClaims(DatabaseExecutor db) =>
      db.execute('''CREATE TABLE IF NOT EXISTS day_claims (
    g TEXT, d TEXT, generation INTEGER, lease INTEGER,
    PRIMARY KEY (g, d))''');

  static Future<void> create(Database db, int version) async {
    await _cycles(db);
    await _hostPauses(db);
    await _dayClaims(db);
    await db.execute('''CREATE TABLE days (
      g TEXT, d TEXT, generation INTEGER, attempted INTEGER, success INTEGER,
      status TEXT, snapshot TEXT, etag TEXT, modified TEXT, failures INTEGER,
      retry INTEGER, PRIMARY KEY(g,d))''');
    await db.execute(
      '''CREATE TABLE events (
      id INTEGER PRIMARY KEY AUTOINCREMENT, g TEXT, d TEXT, at INTEGER,
      changed INTEGER, amount INTEGER, pending INTEGER, detected INTEGER, requested INTEGER, claimed_until INTEGER)''',
    );
    await db.execute(
      'CREATE TABLE probes (g TEXT, at INTEGER, elapsed INTEGER, background INTEGER, status TEXT, automatic INTEGER, lag INTEGER)',
    );
  }

  void dispose() {
    _closed = true;
    _client.close();
  }

  Future<List<CheckRecord>> records({Iterable<DateTime>? days}) async {
    final keys = days?.map(ymd).toSet().toList(growable: false);
    if (keys?.isEmpty == true) return [];
    final data = await (await _db).query(
      'days',
      where: keys == null
          ? 'g=?'
          : 'g=? AND d IN (${List.filled(keys.length, '?').join(',')})',
      whereArgs: [_group, ...?keys],
      orderBy: 'attempted DESC, d ASC',
      limit: keys == null ? 4 : null,
    );
    return [
      for (final r in data)
        (
          attempt: DateTime.fromMillisecondsSinceEpoch(r['attempted'] as int),
          success: r['success'] == null
              ? null
              : DateTime.fromMillisecondsSinceEpoch(r['success'] as int),
          day: parseYmd(r['d'] as String)!,
          status: r['status'] as String,
        ),
    ];
  }

  Future<List<CheckEvent>> history() async => [
    for (final r in await (await _db).query(
      'events',
      where: 'g=? AND at>=?',
      whereArgs: [
        _group,
        clock().subtract(const Duration(days: 30)).millisecondsSinceEpoch,
      ],
      orderBy: 'id DESC',
      limit: 100,
    ))
      _event(r),
  ];
  Future<void> clearHistory() async {
    final db = await _db;
    await db.delete('events', where: 'g=?', whereArgs: [_group]);
    await db.delete('probes', where: 'g=?', whereArgs: [_group]);
  }

  Future<String> report() async {
    final db = await _db;
    final group = _group;
    final cutoff = clock()
        .subtract(const Duration(days: 30))
        .millisecondsSinceEpoch;
    final probes = await db.query(
      'probes',
      columns: ['at', 'elapsed', 'background', 'automatic', 'lag', 'status'],
      where: 'g=? AND at>=?',
      whereArgs: [group, cutoff],
      orderBy: 'at DESC',
      limit: 1500,
    );
    final events = await db.query(
      'events',
      columns: ['detected', 'requested'],
      where: 'g=? AND at>=? AND detected IS NOT NULL',
      whereArgs: [group, cutoff],
    );
    return jsonEncode({
      'platform': Platform.operatingSystem,
      'checks': probes,
      'events': events,
    });
  }

  CheckEvent _event(Map<String, Object?> r) => (
    id: r['id'] as int,
    day: parseYmd(r['d'] as String)!,
    changed: r['changed'] == 1,
    count: r['amount'] as int,
  );
  DaySchedule? _snapshot(Object? s) {
    if (s is! String) return null;
    try {
      return DaySchedule.tryFromJson(jsonDecode(s));
    } on FormatException {
      return null;
    }
  }

  void _apply(DaySchedule? s) {
    if (s == null || _closed || _group != s.group) return;
    final now = clock();
    // A wall-clock rewind makes timestamps from the previous clock era
    // unsuitable for freshness ordering. Retain the old cache for offline
    // display but never let it supersede a verified current snapshot.
    if (s.fetchedAt.isAfter(now)) return;
    final old = store.cachedSchedule(_group, s.date);
    if (old != null &&
        !old.fetchedAt.isAfter(now) &&
        !old.fetchedAt.isBefore(s.fetchedAt)) {
      return;
    }
    store.putSchedule(s, memoryOnly: background);
  }

  Future<void> restore() async {
    for (final row in await (await _db).query(
      'days',
      columns: ['snapshot', 'status', 'd', 'attempted', 'generation'],
      where: 'g=? AND d>=?',
      whereArgs: [_group, ymd(addDays(minskClock(clock()), -1))],
    )) {
      _apply(_snapshot(row['snapshot']));
      final date = parseYmd(row['d'] as String);
      if (date != null &&
          row['generation'] == store.watchGeneration &&
          row['status'] == _notPublished &&
          row['attempted'] is int) {
        store.recordPublicationCheck(
          _group,
          date,
          DateTime.fromMillisecondsSinceEpoch(row['attempted'] as int),
        );
      }
    }
  }

  /// Restore the exact two-week widget window and its committed status
  /// evidence, including manual refreshes performed by another engine.
  /// Unlike a speculative request result, these facts come from SQLite's
  /// completed day transaction for the same group/generation.
  Future<Map<String, DayState>> restoreWidgetDays(
    DateTime first,
    int count,
  ) async {
    final group = _group;
    final generation = store.watchGeneration;
    final epoch = store.widgetEpoch;
    bool current() =>
        !_closed &&
        group == _group &&
        generation == store.watchGeneration &&
        epoch == store.widgetEpoch;
    if (!current() || group.isEmpty || count <= 0) return {};
    final rows = await (await _db).query(
      'days',
      columns: ['snapshot', 'status', 'd', 'attempted', 'generation'],
      where: 'g=? AND d>=? AND d<?',
      whereArgs: [group, ymd(first), ymd(addDays(first, count))],
    );
    final facts = <String, DayState>{};
    for (final row in rows) {
      if (!current()) return {};
      final day = parseYmd(row['d'] as String);
      if (day == null) continue;
      final snapshot = _snapshot(row['snapshot']);
      if (snapshot != null &&
          snapshot.group == group &&
          sameDay(snapshot.date, day)) {
        _apply(snapshot);
      }
      if (!current()) return {};
      if (row['generation'] != generation || row['attempted'] is! int) {
        continue;
      }
      final attempted = DateTime.fromMillisecondsSinceEpoch(
        row['attempted'] as int,
      );
      final cached = store.cachedSchedule(group, day);
      // A later foreground fetch or a wall-clock rewind must not resurrect
      // an older failed/negative observation over a verified replacement.
      final now = clock();
      if (attempted.isAfter(now) ||
          (cached != null &&
              !cached.fetchedAt.isAfter(now) &&
              cached.fetchedAt.isAfter(attempted) &&
              !const [
                'Актуально',
                'Опубликовано',
                'Есть изменения',
              ].contains(row['status']))) {
        continue;
      }
      final status = row['status'];
      if (status == _notPublished && cached == null) {
        store.recordPublicationCheck(group, day, attempted);
        facts[ymd(day)] = unpublishedDay(day, attempted);
      } else if (status == _noGroup && cached == null) {
        facts[ymd(day)] = const DayState(DayStatus.noGroup);
      } else if (status == 'Нет связи') {
        facts[ymd(day)] = DayState(
          DayStatus.offline,
          fromCache: cached != null,
          note: cached == null ? null : 'cached',
        );
      } else if (status == _hostPauseLabel ||
          status == 'Не удалось подтвердить расписание') {
        facts[ymd(day)] = DayState(
          DayStatus.error,
          fromCache: cached != null,
          note: cached == null ? null : 'cached',
        );
      } else if (const [
            'Актуально',
            'Опубликовано',
            'Есть изменения',
          ].contains(status) &&
          cached != null) {
        facts[ymd(day)] = const DayState(DayStatus.ok);
      }
    }
    return current() ? facts : {};
  }

  Future<bool> _hostPaused(DatabaseExecutor db, DateTime at) async {
    final result = await db.query(
      'host_pauses',
      columns: ['retry_at'],
      where: 'host=?',
      whereArgs: [_collegeHost],
      limit: 1,
    );
    final until = result.firstOrNull?['retry_at'] as int?;
    return until != null && until > at.millisecondsSinceEpoch;
  }

  /// Rate limits are issued by the source, not a calendar date/group. Do
  /// not try another URL when the host throttles a date or the catalogue.
  int? _pauseUntil(int status, Map<String, String> headers, DateTime now) {
    final raw = headers['retry-after']?.trim();
    if (status != 429 && status != 403 && !(status == 503 && raw != null)) {
      return null;
    }
    final ms = now.millisecondsSinceEpoch;
    // Do not mistake a malformed/past value for permission to hammer the host.
    final fallback = status == 403 ? const Duration(hours: 1) : checkPeriod;
    if (raw == null || raw.isEmpty) return ms + fallback.inMilliseconds;
    final seconds = int.tryParse(raw);
    if (seconds != null && seconds >= 0) {
      return ms +
          const Duration(seconds: 60).inMilliseconds +
          ((seconds - 60).clamp(0, 86340) * 1000);
    }
    try {
      final delay = HttpDate.parse(raw).difference(now);
      return delay > Duration.zero
          ? ms + delay.inMilliseconds.clamp(60000, 86400000)
          : ms + fallback.inMilliseconds;
    } catch (_) {
      return ms + fallback.inMilliseconds;
    }
  }

  Future<void> _recordHostPause(Database db, int until) =>
      db.transaction((tx) => _writeHostPause(tx, until));

  Future<void> _writeHostPause(DatabaseExecutor db, int until) async {
    await db.rawInsert(
      '''INSERT INTO host_pauses(host, retry_at) VALUES(?, ?)
      ON CONFLICT(host) DO UPDATE SET retry_at =
      MAX(host_pauses.retry_at, excluded.retry_at)''',
      [_collegeHost, until],
    );
  }

  Future<void> run({bool manual = false}) async {
    if (!store.hasGroup || _closed || (!manual && !enabled)) return;
    final db = await _db;
    final group = _group;
    final now = clock();
    final cutoff = now.subtract(const Duration(days: 30));
    await db.delete('days', where: 'd<?', whereArgs: [ymd(cutoff)]);
    await db.delete(
      'day_claims',
      where: 'lease<=?',
      whereArgs: [now.millisecondsSinceEpoch],
    );
    for (final table in ['events', 'probes']) {
      await db.delete(
        table,
        where: 'at<?',
        whereArgs: [cutoff.millisecondsSinceEpoch],
      );
    }
    await restore();
    // Отдельные движки приложения не делят память. Фиксируем начало
    // обхода в SQLite до каталога и не запускаем ещё один при пробуждении.
    final generation = store.watchGeneration;
    final start = await db.transaction((tx) async {
      final time = clock();
      if (group != _group ||
          _closed ||
          (!manual && (!enabled || !inCheckWindow(time))) ||
          await _hostPaused(tx, time)) {
        return false;
      }
      final row = (await tx.query(
        'cycles',
        where: 'g=? AND generation=?',
        whereArgs: [group, generation],
      )).firstOrNull;
      final ms = time.millisecondsSinceEpoch;
      if (row != null) {
        final gap = ms - (row['attempted'] as int);
        if (gap >= 0 && gap < (manual ? 4000 : checkPeriod.inMilliseconds))
          return false;
      }
      await tx.insert('cycles', {
        'g': group,
        'generation': generation,
        'attempted': ms,
        'started': row?['started'] ?? ms,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    });
    if (!start ||
        _closed ||
        group != _group ||
        generation != store.watchGeneration ||
        (!manual && (!enabled || !inCheckWindow(clock()))))
      return;
    final today = dateOnly(minskClock(now));
    var days = _weekendTargets(today);
    if (days == null) {
      String catalogue = '';
      try {
        Map<String, String> response = {};
        final r = await boundedGet(
          _client,
          Uri.https(_collegeHost, '/raspisanie'),
          timeout: const Duration(seconds: 3),
          maxBytes: 128 * 1024,
          accept: 'text/plain',
          strictPath: true,
          responseHeaders: (headers) => response = headers,
        );
        final until = _pauseUntil(r.statusCode, response, clock());
        if (until != null) {
          await _recordHostPause(db, until);
          return;
        }
        if (r.statusCode == 200) {
          catalogue = utf8.decode(r.bytes, allowMalformed: true);
        }
      } catch (_) {
        // Даже при недоступном каталоге проверяем известные адреса.
      }
      final known = await db.query(
        'days',
        columns: ['d'],
        where: 'g=? AND snapshot IS NOT NULL AND d>=?',
        whereArgs: [group, ymd(today)],
      );
      final documents = known
          .map(
            (r) =>
                ScheduleService.urlFor(parseYmd(r['d'] as String)!).toString(),
          )
          .join('\n');
      days = checkDays(now, '$catalogue\n$documents');
    }
    // A single cycle does not fan out simultaneous requests to the college:
    // each confirmed date can emit its own event as soon as its check finishes.
    for (final day in days) {
      if (_closed ||
          group != _group ||
          generation != store.watchGeneration ||
          (!manual && (!enabled || !inCheckWindow(clock()))) ||
          await _hostPaused(db, clock())) {
        break;
      }
      await check(day, automatic: !manual);
    }
  }

  Future<DayState> check(DateTime date, {bool automatic = false}) {
    final key = '$_group|${store.watchGeneration}|${ymd(date)}';
    return _running.putIfAbsent(
      key,
      () => _check(dateOnly(date), automatic).whenComplete(() {
        _running.remove(key);
      }),
    );
  }

  Future<DayState> _check(DateTime day, bool automatic) async {
    final group = _group;
    final generation = store.watchGeneration;
    final key = [group, ymd(day)];
    final db = await _db;
    bool valid() =>
        !_closed &&
        group == _group &&
        generation == store.watchGeneration &&
        (!automatic || enabled);
    DayState saved(
      DaySchedule? old,
      String? note, {
      DayStatus noCache = DayStatus.notPublished,
    }) => DayState(
      old != null ? DayStatus.ok : noCache,
      schedule: old,
      fromCache: old != null,
      note: note,
      showNote: note != null,
    );
    final claim = await db.transaction<({_DayProbe? request, DayState? state})>(
      (tx) async {
        final row = (await tx.query(
          'days',
          where: 'g=? AND d=?',
          whereArgs: key,
        )).firstOrNull;
        final stored = _snapshot(row?['snapshot']);
        final snap =
            stored != null && stored.group == group && sameDay(stored.date, day)
            ? stored
            : null;
        final local = store.cachedSchedule(group, day);
        final old =
            local != null &&
                (snap == null || local.fetchedAt.isAfter(snap.fetchedAt))
            ? local
            : snap;
        ({_DayProbe? request, DayState? state}) stop(
          String? note, {
          DayStatus noCache = DayStatus.notPublished,
        }) => (request: null, state: saved(old, note, noCache: noCache));
        final now = clock();
        final ms = now.millisecondsSinceEpoch;
        final gap = ms - ((row?['attempted'] as int?) ?? 0);
        if (!valid() || (automatic && !inCheckWindow(now))) return stop(null);
        if (await _hostPaused(tx, now)) {
          return stop(_hostPauseLabel, noCache: DayStatus.error);
        }
        if (row?['generation'] == generation &&
            gap >= 0 &&
            (gap < (automatic ? checkPeriod.inMilliseconds : 4000) ||
                ((automatic || row?['status'] == _hostPauseLabel) &&
                    ((row?['retry'] as int?) ?? 0) > ms))) {
          if (old == null) {
            if (row?['status'] == _notPublished) {
              return (
                request: null,
                state: unpublishedDay(
                  day,
                  DateTime.fromMillisecondsSinceEpoch(row!['attempted'] as int),
                ),
              );
            }
            if (row?['status'] == _noGroup)
              return stop(null, noCache: DayStatus.noGroup);
            if (row?['status'] == 'Нет связи')
              return stop('Нет связи', noCache: DayStatus.offline);
            return stop(row?['status'] as String?, noCache: DayStatus.error);
          }
          return stop(switch (row?['status']) {
            'Актуально' || 'Опубликовано' || 'Есть изменения' => null,
            final String label => label,
            _ => null,
          });
        }
        final other = (await tx.query(
          'day_claims',
          where: 'g=? AND d=? AND generation=? AND lease>?',
          whereArgs: [...key, generation, ms],
        )).firstOrNull;
        if (other != null) {
          return stop('Расписание уже проверяется', noCache: DayStatus.error);
        }
        final lease = ms + const Duration(seconds: 25).inMilliseconds;
        await tx.insert('day_claims', {
          'g': group,
          'd': ymd(day),
          'generation': generation,
          'lease': lease,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        return (
          request: (
            row: row,
            snapshot: snap,
            cached: old,
            started: now,
            lease: lease,
          ),
          state: null,
        );
      },
    );
    if (claim.state case final state?) return state;
    final probe = claim.request!;
    final row = probe.row;
    final snap = probe.snapshot;
    final old = probe.cached;
    final now = probe.started;
    final ms = now.millisecondsSinceEpoch;
    final claimKey = [...key, generation, probe.lease];
    const claimWhere = 'g=? AND d=? AND generation=? AND lease=?';
    late final DayState state;
    bool committed = false;
    bool absent = false;
    try {
      if (!valid() || !(await stillCurrent?.call() ?? true)) {
        return saved(old, null);
      }
      final headers = <String, String>{
        'Cache-Control': 'no-cache',
        if (snap != null && row?['etag'] != null)
          'If-None-Match': row!['etag'] as String,
        if (snap != null && row?['modified'] != null)
          'If-Modified-Since': row!['modified'] as String,
      };
      int status = 0;
      Map<String, String> meta = {};
      void response(int code, Map<String, String> h) {
        status = code;
        meta = h;
      }

      final watch = Stopwatch()..start();
      var res = await _service.checkedDownload(day, headers, response);
      if (status == 304 &&
          snap == null &&
          valid() &&
          (!automatic || inCheckWindow(clock()))) {
        status = 0;
        res = await _service.checkedDownload(day, {}, response);
      }
      final hostRetry = _pauseUntil(status, meta, clock());
      if (hostRetry != null) await _recordHostPause(db, hostRetry);
      if (!valid() || !(await stillCurrent?.call() ?? true)) {
        return saved(old, null);
      }
      final slots = status == 304
          ? snap?.slots
          : res.status == FetchStatus.ok && res.dateVerified && res.page != null
          ? ScheduleParser.slotsFor(res.page!, group)
          : null;
      final good =
          slots != null &&
          slots.isNotEmpty &&
          slots.every(
            (s) => s.number >= 1 && s.number <= 7 && s.entries.isNotEmpty,
          );
      absent = status == 404;
      final missingGroup =
          res.status == FetchStatus.ok &&
          res.dateVerified &&
          slots?.isEmpty == true;
      final confirmedEmpty = (absent || missingGroup) && old == null;
      final previous = row?['generation'] == generation;
      final differences = good && snap != null
          ? compareScheduleSlots(snap.slots, slots)
          : const <LessonChange>[];
      final changed = differences.isNotEmpty;
      // Сеть и парсер уже завершены. Фиксируем результат только если
      // запрос не устарел и другой isolate не перехватил истёкший lease.
      state = await db.transaction((tx) async {
        final owns = (await tx.query(
          'day_claims',
          where: claimWhere,
          whereArgs: claimKey,
        )).isNotEmpty;
        if (!valid() || !owns) return saved(old, null);
        committed = true;
        final cycle = (await tx.query(
          'cycles',
          where: 'g=? AND generation=?',
          whereArgs: [group, generation],
        )).firstOrNull;
        final pastBaseline =
            cycle != null && cycle['attempted'] != cycle['started'];
        final published =
            good &&
            snap == null &&
            old == null &&
            ((automatic &&
                    dayDiff(day, minskClock(now)) > 0 &&
                    (_weekendTargets(dateOnly(minskClock(now)))
                            ?.any((target) => sameDay(target, day)) ??
                        false)) ||
                (previous && row?['success'] != null) ||
                (row == null && pastBaseline));
        final fresh = good
            ? recordVerifiedSchedule(
                DaySchedule(
                  date: day,
                  group: group,
                  slots: slots,
                  fetchedAt: clock(),
                ),
                snap,
              )
            : null;
        final label = changed
            ? 'Есть изменения'
            : published
            ? 'Опубликовано'
            : good
            ? 'Актуально'
            : confirmedEmpty
            ? (missingGroup ? _noGroup : _notPublished)
            : hostRetry != null
            ? _hostPauseLabel
            : res.status == FetchStatus.offline
            ? 'Нет связи'
            : 'Не удалось подтвердить расписание';
        final failures = good || confirmedEmpty
            ? 0
            : ((row?['failures'] as int?) ?? 0) + 1;
        final retry =
            hostRetry ??
            (failures >= 2
                ? ms + checkPeriod.inMilliseconds * (1 << failures.clamp(1, 3))
                : 0);
        await tx.insert('days', {
          'g': group,
          'd': ymd(day),
          'generation': generation,
          'attempted': ms,
          'status': label,
          'success': good || confirmedEmpty
              ? clock().millisecondsSinceEpoch
              : previous
              ? row!['success']
              : null,
          // The last UI cache may still render offline, but only the
          // date-verified coordinator fetch can seed a notification baseline.
          'snapshot': fresh != null
              ? jsonEncode(fresh.toJson())
              : snap != null
              ? row!['snapshot']
              : null,
          'etag': good && status != 304 ? meta['etag'] : row?['etag'],
          'modified': good && status != 304
              ? meta['last-modified']
              : row?['modified'],
          'failures': failures,
          'retry': retry,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
        await tx.insert('probes', {
          'g': group,
          'at': ms,
          'elapsed': watch.elapsedMilliseconds,
          'background': background ? 1 : 0,
          'automatic': automatic ? 1 : 0,
          'lag': automatic
              ? (ms -
                        minskInstant(
                          minskClock(now),
                          _openMinute,
                        ).millisecondsSinceEpoch) %
                    checkPeriod.inMilliseconds
              : null,
          'status': label,
        });
        if (enabled &&
            fresh != null &&
            ((previous && changed) || published) &&
            dayDiff(day, minskClock(now)) >= 0) {
          await tx.insert('events', {
            'g': group,
            'd': ymd(day),
            'at': ms,
            'changed': changed ? 1 : 0,
            'amount': changed ? differences.length : fresh.slots.length,
            'pending': 0,
            'detected': clock().millisecondsSinceEpoch,
          });
        }
        if (fresh != null) return DayState(DayStatus.ok, schedule: fresh);
        if (old != null)
          return saved(old, '$label · сохранено в ${hhmm(old.fetchedAt)}');
        if (absent) return unpublishedDay(day, now);
        if (missingGroup) return const DayState(DayStatus.noGroup);
        return DayState(
          res.status == FetchStatus.offline
              ? DayStatus.offline
              : DayStatus.error,
          note: label,
        );
      });
    } finally {
      await db.delete('day_claims', where: claimWhere, whereArgs: claimKey);
    }
    if (valid() && committed) {
      store.recordPublicationCheck(
        group,
        day,
        absent &&
                old == null &&
                state.schedule == null &&
                (state.status == DayStatus.notPublished ||
                    state.status == DayStatus.dayOff ||
                    state.status == DayStatus.archiveUnavailable)
            ? now
            : null,
      );
      _apply(state.schedule);
    }
    return state;
  }
}
