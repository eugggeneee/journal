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

const checkPeriod = Duration(minutes: 15);
bool inCheckWindow(DateTime now) {
  final hour = minskClock(now).hour;
  return hour >= 10 && hour < 15;
}

DateTime nextCheck(DateTime now, DateTime? last) {
  final local = minskClock(now);
  final open = minskInstant(local, 600);
  if (now.isBefore(open)) return open;
  final due = last == null || last.isAfter(now) ? now : last.add(checkPeriod);
  final target = due.isBefore(now) ? now : due;
  return target.isBefore(minskInstant(local, 900))
      ? target
      : minskInstant(local, 2040);
}

// В каталоге нет года. Используем только номер дня и месяца, никогда
// не переходим по ссылке из ответа. Год проверяется по заголовку страницы.
List<DateTime> checkDays(DateTime now, String catalogue) {
  final today = dateOnly(minskClock(now));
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
    this.deliver,
    this.stillCurrent,
  }) : _client = client ?? http.Client(),
       _database = database;
  final AppStore store;
  final DateTime Function() clock;
  final bool background;
  final Future<void> Function(CheckEvent)? deliver;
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
    version: 3,
    onUpgrade: (db, old, _) async {
      await _cycles(db);
      if (old < 3) {
        await db.execute('ALTER TABLE probes ADD COLUMN automatic INTEGER');
        await db.execute('ALTER TABLE probes ADD COLUMN lag INTEGER');
        await db.execute('ALTER TABLE events ADD COLUMN detected INTEGER');
        await db.execute('ALTER TABLE events ADD COLUMN requested INTEGER');
      }
    },
    onCreate: create,
  );
  static Future<void> _cycles(Database db) async {
    await db.execute(
      '''CREATE TABLE IF NOT EXISTS cycles (
      g TEXT PRIMARY KEY, generation INTEGER, attempted INTEGER, started INTEGER)''',
    );
  }

  static Future<void> create(Database db, int version) async {
    await _cycles(db);
    await db.execute('''CREATE TABLE days (
      g TEXT, d TEXT, generation INTEGER, attempted INTEGER, success INTEGER,
      status TEXT, snapshot TEXT, etag TEXT, modified TEXT, failures INTEGER,
      retry INTEGER, PRIMARY KEY(g,d))''');
    await db.execute(
      '''CREATE TABLE events (
      id INTEGER PRIMARY KEY AUTOINCREMENT, g TEXT, d TEXT, at INTEGER,
      changed INTEGER, amount INTEGER, pending INTEGER, detected INTEGER, requested INTEGER)''',
    );
    await db.execute(
      'CREATE TABLE probes (g TEXT, at INTEGER, elapsed INTEGER, background INTEGER, status TEXT, automatic INTEGER, lag INTEGER)',
    );
  }

  void dispose() {
    _closed = true;
    _client.close();
  }

  Future<List<CheckRecord>> records() async {
    final data = await (await _db).query(
      'days',
      where: 'g=?',
      whereArgs: [_group],
      orderBy: 'attempted DESC',
      limit: 2,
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
    final old = store.cachedSchedule(_group, s.date);
    if (old != null && !old.fetchedAt.isBefore(s.fetchedAt)) return;
    store.putSchedule(s, memoryOnly: background);
  }

  Future<void> restore() async {
    for (final row in await (await _db).query(
      'days',
      columns: ['snapshot'],
      where: 'g=? AND d>=?',
      whereArgs: [_group, ymd(addDays(minskClock(clock()), -1))],
    )) {
      _apply(_snapshot(row['snapshot']));
    }
  }

  Future<void> _send(Database db) async {
    if (!enabled || deliver == null) return;
    final group = _group;
    await db.transaction((tx) async {
      final rows = await tx.query(
        'events',
        where: 'g=? AND pending=? AND at>=?',
        whereArgs: [
          group,
          store.watchGeneration,
          clock().subtract(const Duration(hours: 3)).millisecondsSinceEpoch,
        ],
      );
      for (final r in rows) {
        if (!enabled ||
            group != _group ||
            !(await stillCurrent?.call() ?? true))
          return;
        final e = _event(r);
        int? requested;
        if (e.changed ? store.changeAlerts : store.publishedAlerts) {
          try {
            await deliver!(e);
            requested = clock().millisecondsSinceEpoch;
          } catch (_) {
            // Следующая проверка повторит доставку. Ошибка одной записи
            // не должна останавливать загрузку расписания или затронуть другие дни.
            continue;
          }
        }
        await tx.update(
          'events',
          {'pending': 0, 'requested': requested},
          where: 'id=?',
          whereArgs: [e.id],
        );
      }
    });
  }

  Future<void> run({bool manual = false}) async {
    if (!store.hasGroup || _closed || (!manual && !enabled)) return;
    final db = await _db;
    final group = _group;
    final now = clock();
    final cutoff = now.subtract(const Duration(days: 30));
    await db.delete('days', where: 'd<?', whereArgs: [ymd(cutoff)]);
    for (final table in ['events', 'probes']) {
      await db.delete(
        table,
        where: 'at<?',
        whereArgs: [cutoff.millisecondsSinceEpoch],
      );
    }
    await restore();
    await _send(db);
    // Отдельные движки приложения не делят память. Фиксируем начало
    // обхода в SQLite до каталога и не запускаем ещё один при пробуждении.
    final generation = store.watchGeneration;
    final start = await db.transaction((tx) async {
      final time = clock();
      if (group != _group ||
          _closed ||
          (!manual && (!enabled || !inCheckWindow(time))))
        return false;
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
    String catalogue = '';
    try {
      final r = await boundedGet(
        _client,
        Uri.https('bseumtc.by', '/raspisanie'),
        timeout: const Duration(seconds: 3),
        maxBytes: 128 * 1024,
        accept: 'text/plain',
        strictPath: true,
      );
      if (r.statusCode == 200)
        catalogue = utf8.decode(r.bytes, allowMalformed: true);
    } catch (_) {
      // Даже при недоступном каталоге проверяем известные адреса.
    }
    final known = await db.query(
      'days',
      columns: ['d'],
      where: 'g=? AND snapshot IS NOT NULL AND d>=?',
      whereArgs: [group, ymd(minskClock(now))],
    );
    final documents = known
        .map(
          (r) => ScheduleService.urlFor(parseYmd(r['d'] as String)!).toString(),
        )
        .join('\n');
    for (final day in checkDays(now, '$catalogue\n$documents')) {
      if (_closed ||
          group != _group ||
          generation != store.watchGeneration ||
          (!manual && (!enabled || !inCheckWindow(clock()))))
        break;
      await check(day, automatic: !manual);
    }
  }

  Future<DayState> check(DateTime date, {bool automatic = false}) {
    final key = '$_group|${ymd(date)}';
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
    final state = await db.transaction((tx) async {
      final row = (await tx.query(
        'days',
        where: 'g=? AND d=?',
        whereArgs: key,
      )).firstOrNull;
      final snap = _snapshot(row?['snapshot']);
      final local = store.cachedSchedule(group, day);
      final old =
          local != null &&
              (snap == null || local.fetchedAt.isAfter(snap.fetchedAt))
          ? local
          : snap;
      DayState saved(String? note) => DayState(
        old != null ? DayStatus.ok : DayStatus.notPublished,
        schedule: old,
        fromCache: old != null,
        note: note,
        showNote: note != null,
      );
      final now = clock();
      final ms = now.millisecondsSinceEpoch;
      final gap = ms - ((row?['attempted'] as int?) ?? 0);
      if (!valid() || (automatic && !inCheckWindow(now))) return saved(null);
      if (row?['generation'] == generation &&
          gap >= 0 &&
          (gap < (automatic ? 900000 : 4000) ||
              ((automatic || row?['status'] == 'Сайт просит подождать') &&
                  ((row?['retry'] as int?) ?? 0) > ms)))
        return saved(switch (row?['status']) {
          'Актуально' || 'Опубликовано' || 'Есть изменения' => null,
          final String label => label,
          _ => null,
        });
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
      if (!valid() || !(await stillCurrent?.call() ?? true)) return saved(null);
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
      final absent =
          status == 404 ||
          (res.status == FetchStatus.ok &&
              res.dateVerified &&
              slots?.isEmpty == true);
      final previous = row?['generation'] == generation;
      final changed =
          good &&
          snap != null &&
          compareScheduleSlots(snap.slots, slots).isNotEmpty;
      // Сначала известные дни формируют тихую базу. Новая дата может
      // появиться в каталоге впервые уже после включения наблюдения.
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
          ((previous && row?['success'] != null) ||
              (row == null && pastBaseline));
      final fresh = good
          ? recordVerifiedSchedule(
              DaySchedule(
                date: day,
                group: group,
                slots: slots,
                fetchedAt: clock(),
              ),
              snap ?? local,
            )
          : null;
      final label = changed
          ? 'Есть изменения'
          : published
          ? 'Опубликовано'
          : good
          ? 'Актуально'
          : absent && old == null
          ? 'Ещё не опубликовано'
          : status == 429
          ? 'Сайт просит подождать'
          : res.status == FetchStatus.offline
          ? 'Нет связи'
          : 'Не удалось подтвердить расписание';
      final failures = good || (absent && old == null)
          ? 0
          : ((row?['failures'] as int?) ?? 0) + 1;
      int retry = 0;
      if (status == 429) {
        final raw = meta['retry-after'] ?? '';
        retry = ms + 1000 * (int.tryParse(raw) ?? 900).clamp(1, 86400);
        try {
          retry = HttpDate.parse(raw).millisecondsSinceEpoch;
        } catch (_) {}
      } else if (failures >= 2) {
        retry = ms + 900000 * (1 << failures.clamp(1, 3));
      }
      await tx.insert('days', {
        'g': group,
        'd': ymd(day),
        'generation': generation,
        'attempted': ms,
        'status': label,
        'success': good || (absent && old == null)
            ? clock().millisecondsSinceEpoch
            : previous
            ? row!['success']
            : null,
        'snapshot': fresh != null
            ? jsonEncode(fresh.toJson())
            : row?['snapshot'] ??
                  (old == null ? null : jsonEncode(old.toJson())),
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
            ? (ms - minskInstant(minskClock(now), 600).millisecondsSinceEpoch) %
                  checkPeriod.inMilliseconds
            : null,
        'status': label,
      });
      if (enabled &&
          ((previous && changed) || published) &&
          dayDiff(day, minskClock(now)) >= 0) {
        await tx.update(
          'events',
          {'pending': 0},
          where: 'g=? AND d=?',
          whereArgs: key,
        );
        await tx.insert('events', {
          'g': group,
          'd': ymd(day),
          'at': ms,
          'changed': changed ? 1 : 0,
          'amount': changed
              ? compareScheduleSlots(snap.slots, slots).length
              : slots.length,
          'pending': automatic ? generation : 0,
          'detected': clock().millisecondsSinceEpoch,
        });
      }
      if (fresh != null) return DayState(DayStatus.ok, schedule: fresh);
      if (old != null)
        return saved('$label · сохранено в ${hhmm(old.fetchedAt)}');
      return DayState(
        absent
            ? DayStatus.notPublished
            : res.status == FetchStatus.offline
            ? DayStatus.offline
            : DayStatus.error,
        note: label,
      );
    });
    if (valid()) {
      _apply(state.schedule);
      await _send(db);
    }
    return state;
  }
}
