import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show compute;

import 'package:http/http.dart' as http;

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../bounded_http.dart';
import 'cp1251.dart';
import 'day_rules.dart';

export 'day_rules.dart' show publicationDeadline, isAfterPublicationDeadline;
import 'schedule_changes.dart';
import 'schedule_parser.dart';

enum FetchStatus { ok, notPublished, noGroup, offline, error }

class FetchResult {
  const FetchResult(
    this.status, {
    this.slots,
    this.page,
    this.message,
    this.dateVerified = true,
  });
  final FetchStatus status;
  final List<LessonSlot>? slots;
  final ParsedPage? page;
  final String? message;
  final bool dateVerified;
}

class _PageRequest {
  _PageRequest(this.date);
  final DateTime date;
  final result = Completer<FetchResult>();
  bool prioritized = false;
}

ParsedPage _parseScheduleBytes(Uint8List bytes) =>
    ScheduleParser.parse(decodeHtmlBytes(bytes));

/// Сетевой слой: строит URL, скачивает страницу и разбирает её.
class ScheduleService {
  ScheduleService({
    http.Client? client,
    Duration requestTimeout = const Duration(seconds: 15),
    Duration freshPageFor = const Duration(seconds: 30),
    int maxResponseBytes = 512 * 1024,
  }) : _client = client ?? http.Client(),
       _timeout = requestTimeout,
       _freshPageFor = freshPageFor,
       _maxResponseBytes = maxResponseBytes;

  final http.Client _client;
  final Duration _timeout, _freshPageFor;
  final int _maxResponseBytes;
  final _clock = Stopwatch()..start();
  final _requests = <String, _PageRequest>{};
  final _waiting = Queue<_PageRequest>();
  final _recent = <String, (Duration, FetchResult)>{};
  int _running = 0;
  static const _parallel = 4;
  static const _maxWaiting = 48;
  static const _maxRecent = 12;
  // Typical college pages are ~5 KB; avoid isolate startup/copying for them.
  static const _largePage = 64 * 1024;

  static const base = 'https://bseumtc.by/schedule/public/rasp/';

  /// https://bseumtc.by/schedule/public/rasp/PODNAM%2030_10.htm
  static Uri urlFor(DateTime d) =>
      Uri.parse('${base}PODNAM%20${two(d.day)}_${two(d.month)}.htm');

  /// Страница должна относиться именно к запрошенной дате (в URL нет года).
  static bool pageMatchesDate(ParsedPage page, DateTime d) {
    if (page.headerDates.length != 1) return false;
    final expected = '${two(d.day)}.${two(d.month)}.${two(d.year % 100)}';
    return page.headerDates.contains(expected);
  }

  /// Whole page shared by group, teacher and group discovery. The pathname
  /// has no year, but validation and sharing must use the full calendar day.
  Future<FetchResult> download(DateTime date) {
    final day = dateOnly(date);
    final key = ymd(day);
    final existing = _requests[key];
    if (existing != null) return existing.result.future;

    final now = _clock.elapsed;
    _recent.removeWhere((_, entry) => now - entry.$1 >= _freshPageFor);
    final fresh = _recent[key];
    if (fresh != null) return Future.value(fresh.$2);

    if (_waiting.length >= _maxWaiting) {
      // Preserve the most recent request instead of piling up date changes.
      final dropped = _waiting.firstWhere(
        (request) => !request.prioritized,
        orElse: () => _waiting.last,
      );
      _waiting.remove(dropped);
      _requests.remove(ymd(dropped.date));
      dropped.result.complete(
        const FetchResult(
          FetchStatus.error,
          message: 'Слишком много запросов расписания',
        ),
      );
    }
    final request = _PageRequest(day);
    _requests[key] = request;
    _waiting.addLast(request);
    _drain();
    return request.result.future;
  }

  /// A manual refresh must never reuse a completed page; a running network
  /// request can still be joined instead of sent again.
  void invalidateDownload(DateTime date) => _recent.remove(ymd(date));

  void prioritize(DateTime date) {
    final request = _requests[ymd(date)];
    if (request != null && _waiting.remove(request)) {
      request.prioritized = true;
      _waiting.addFirst(request);
    }
  }

  void _drain() {
    while (_running < _parallel && _waiting.isNotEmpty) {
      _running++;
      unawaited(_perform(_waiting.removeFirst()));
    }
  }

  Future<void> _perform(_PageRequest request) async {
    final key = ymd(request.date);
    final result = await _download(request.date);
    _requests.remove(key);
    _running--;
    if (result.status == FetchStatus.ok &&
        result.dateVerified &&
        _freshPageFor > Duration.zero) {
      _recent[key] = (_clock.elapsed, result);
      if (_recent.length > _maxRecent) _recent.remove(_recent.keys.first);
    }
    request.result.complete(result);
    _drain();
  }

  Future<FetchResult> checkedDownload(
    DateTime date,
    Map<String, String> headers,
    void Function(int, Map<String, String>) received,
  ) => _download(date, headers: headers, received: received);

  Future<FetchResult> _download(
    DateTime date, {
    Map<String, String> headers = const {},
    void Function(int, Map<String, String>)? received,
  }) async {
    final ({int statusCode, Uint8List bytes}) res;
    try {
      Map<String, String> meta = {};
      res = await boundedGet(
        _client,
        urlFor(date),
        timeout: _timeout,
        maxBytes: _maxResponseBytes,
        accept: 'text/html',
        headers: headers,
        strictPath: received != null,
        responseHeaders: (v) => meta = v,
      );
      received?.call(res.statusCode, meta);
    } on RejectedResponse catch (error) {
      return FetchResult(FetchStatus.error, message: error.message);
    } on TimeoutException {
      return const FetchResult(
        FetchStatus.offline,
        message: 'Сайт не отвечает',
      );
    } catch (_) {
      return const FetchResult(
        FetchStatus.offline,
        message: 'Нет подключения к интернету',
      );
    }
    if (res.statusCode == 404) {
      return const FetchResult(FetchStatus.notPublished);
    }
    if (res.statusCode != 200) {
      return FetchResult(
        FetchStatus.error,
        message: 'Ошибка сайта (${res.statusCode})',
      );
    }
    if (res.bytes.isEmpty)
      return const FetchResult(
        FetchStatus.error,
        message: 'Сайт вернул пустой ответ',
      );

    final ParsedPage page;
    try {
      page = res.bytes.length >= _largePage
          ? await compute(
              _parseScheduleBytes,
              res.bytes,
              debugLabel: 'journal_schedule_parse',
            )
          : _parseScheduleBytes(res.bytes);
    } catch (_) {
      return const FetchResult(
        FetchStatus.error,
        message: 'Не удалось разобрать страницу',
      );
    }
    if (!page.hasText || page.rows.isEmpty)
      return const FetchResult(
        FetchStatus.error,
        message: 'Не удалось прочитать расписание',
      );
    if (page.rows.any((row) => row.lesson < 1 || row.lesson > 7)) {
      return const FetchResult(
        FetchStatus.error,
        message: 'Недопустимый номер пары',
      );
    }
    if (!pageMatchesDate(page, date))
      return const FetchResult(FetchStatus.notPublished, dateVerified: false);
    return FetchResult(
      FetchStatus.ok,
      page: page,
      dateVerified: page.headerDates.length == 1,
    );
  }

  Future<FetchResult> fetch(DateTime date, String group) async {
    final waiting = download(date);
    prioritize(date);
    final r = await waiting;
    if (r.status != FetchStatus.ok) return r;
    final slots = ScheduleParser.slotsFor(r.page!, group);
    if (slots.isEmpty) return const FetchResult(FetchStatus.noGroup);
    return FetchResult(
      FetchStatus.ok,
      slots: slots,
      dateVerified: r.dateVerified,
    );
  }

  /// Список групп, которые сейчас есть на сайте (берётся ближайший опубликованный день).
  Future<({List<String> groups, bool offline})> listGroups() async {
    final t = studyDay();
    const offsets = [0, 1, 2, 3, 4, 5, -1, -2, -3, -4, -5, -6];
    final elapsed = Stopwatch()..start();
    var offline = false;
    for (final o in offsets) {
      final left = const Duration(seconds: 12) - elapsed.elapsed;
      if (left <= Duration.zero) break;
      final FetchResult r;
      final date = addDays(t, o);
      try {
        r = await download(date).timeout(
          left < const Duration(seconds: 4) ? left : const Duration(seconds: 4),
        );
      } catch (_) {
        offline = true;
        continue;
      }
      if (r.status == FetchStatus.offline) offline = true;
      if (r.status == FetchStatus.ok &&
          r.dateVerified &&
          r.page != null &&
          pageMatchesDate(r.page!, date) &&
          r.page!.rows.isNotEmpty) {
        final set = {for (final row in r.page!.rows) row.group};
        final list = set.toList()
          ..sort((a, b) {
            final x = int.tryParse(a), y = int.tryParse(b);
            if (x != null && y != null) return x.compareTo(y);
            return a.compareTo(b);
          });
        return (groups: list, offline: false);
      }
    }
    return (groups: const <String>[], offline: offline);
  }
}

enum DayStatus {
  ok,
  notPublished,
  noGroup,
  dayOff,
  archiveUnavailable,
  offline,
  error,
}

/// A genuine 404 is time dependent. Past dates stay in the archive and
/// a current verified timetable always wins before this function is called.
DayState unpublishedDay(DateTime date, DateTime checkedAt) {
  final reason = defaultRestReason(
    date,
    hasSlots: false,
    now: checkedAt,
    unpublished: true,
  );
  if (reason != null) return DayState(DayStatus.dayOff, reason: reason);
  if (dayDiff(date, minskClock(checkedAt)) < 0) {
    return const DayState(DayStatus.archiveUnavailable);
  }
  return const DayState(DayStatus.notPublished);
}

/// Итог для экрана одного дня.
class DayState {
  const DayState(
    this.status, {
    this.schedule,
    this.fromCache = false,
    this.note,
    this.reason,
    this.showNote = false,
  });
  final DayStatus status;
  final DaySchedule? schedule;
  final bool fromCache;
  final String? note;
  final RestReason? reason;
  final bool showNote;
}

typedef ScheduleRefresh = ({int refreshed, int failed});

/// Репозиторий: кэш + сеть.
class ScheduleRepo {
  ScheduleRepo(this.store, {ScheduleService? service, this.clock = journalNow})
    : service = service ?? ScheduleService();
  final AppStore store;
  final ScheduleService service;
  final DateTime Function() clock;
  Future<DayState> Function(DateTime)? manualCheck;

  /// Ephemeral views must distinguish a failed or in-flight request from an
  /// empty timetable. This callback neither persists nor triggers I/O.
  void Function(String group, int epoch, DateTime day, DayState? result)?
  onObservedDay;
  final Map<String, Future<DayState>> _inflight = {};

  static const _freshFor = Duration(minutes: 20);
  static final _prefetchCache = Object();
  int _warmGeneration = 0;
  (String, DateTime, int, bool)? _warmKey;
  Future<ScheduleRefresh>? _warmPending;

  Future<DayState> load(DateTime date, {bool force = false}) {
    final day = dateOnly(date);
    final group = store.settings.group;
    final key = '$group|${ymd(day)}';
    final epoch = store.widgetEpoch;
    final generation = store.watchGeneration;
    void observed(DayState? state) {
      if (store.watchGeneration == generation) {
        onObservedDay?.call(group, epoch, day, state);
      }
    }

    final background = Zone.current[_prefetchCache] == true;
    final cached = background
        ? store.cachedSchedule(group, day)
        : store.visitSchedule(group, day);
    final existing = _inflight[key];
    if (existing != null) {
      if (!background) service.prioritize(day);
      return existing;
    }

    // A cached result cannot absorb a simultaneous force refresh.
    final now = clock();
    if (!force &&
        cached != null &&
        !cached.fetchedAt.isAfter(now) &&
        (day.isBefore(studyDay(now)) ||
            now.difference(cached.fetchedAt) < _freshFor)) {
      final result = DayState(DayStatus.ok, schedule: cached, fromCache: true);
      observed(result);
      return Future.value(result);
    }
    return _inflight.putIfAbsent(key, () async {
      try {
        observed(null);
        final result = manualCheck != null && (force || store.checkSchedule)
            ? await manualCheck!(day)
            : await _load(day, group, force, cached, background);
        observed(result);
        return result;
      } catch (_) {
        observed(const DayState(DayStatus.error));
        rethrow;
      } finally {
        _inflight.remove(key);
      }
    });
  }

  /// Сегодня запрашивается первым; остаётся не больше одной фоновой загрузки
  /// на передний план. Повторный запуск того же прогрева делит его Future.
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) => _warm(days: days, force: force, respectSetting: respectSetting);

  Future<ScheduleRefresh> refreshNearby() =>
      _warm(days: 4, force: true, respectSetting: false);

  Future<ScheduleRefresh> _warm({
    required int days,
    required bool force,
    required bool respectSetting,
  }) {
    const empty = (refreshed: 0, failed: 0);
    if (!store.hasGroup ||
        (store.checkSchedule && respectSetting && !force) ||
        (respectSetting && !force && !store.settings.autoRefresh)) {
      return Future.value(empty);
    }
    final key = (store.settings.group, studyDay(), days, force);
    if (days < 0 || (days == 0 && key.$2.weekday == DateTime.sunday)) {
      return Future.value(empty);
    }
    final pending = _warmPending;
    if (_warmKey == key && pending != null) return pending;
    final generation = ++_warmGeneration;
    _warmKey = key;
    final warming = () async {
      var refreshed = 0;
      var failed = 0;
      try {
        for (var i = 0; i <= days; i++) {
          if (generation != _warmGeneration || store.settings.group != key.$1)
            break;
          if (respectSetting && !force && !store.settings.autoRefresh) break;
          final date = addDays(key.$2, i);
          if (date.weekday == DateTime.sunday) continue;
          try {
            final status = i == 0
                ? await load(date, force: force)
                : await runZoned(
                    () => load(date, force: force),
                    zoneValues: {_prefetchCache: true},
                  );
            if (generation != _warmGeneration || store.settings.group != key.$1)
              break;
            if (status.status == DayStatus.ok &&
                !status.fromCache &&
                status.note == null) {
              refreshed++;
            } else if (status.status == DayStatus.error ||
                status.status == DayStatus.offline ||
                (status.status == DayStatus.ok && status.note != null) ||
                status.showNote) {
              failed++;
            }
          } catch (_) {
            failed++;
          }
        }
        return (refreshed: refreshed, failed: failed);
      } finally {
        if (generation == _warmGeneration) _warmPending = null;
      }
    }();
    _warmPending = warming;
    return warming;
  }

  Future<DayState> _load(
    DateTime date,
    String group,
    bool force,
    DaySchedule? cached,
    bool background,
  ) async {
    if (group.isEmpty) return const DayState(DayStatus.noGroup);
    final rest = defaultRestReason(
      date,
      hasSlots: cached?.slots.isNotEmpty == true,
    );

    // Для воскресенья сохранённые пары имеют приоритет.
    if (rest == RestReason.sunday)
      return DayState(DayStatus.dayOff, reason: rest);

    if (force) service.invalidateDownload(date);
    final res = await service.fetch(date, group);
    cached = store.cachedSchedule(group, date) ?? cached;
    if (!res.dateVerified) {
      store.recordPublicationCheck(group, date, null);
      return DayState(
        cached == null ? DayStatus.error : DayStatus.ok,
        fromCache: cached != null,
        schedule: cached,
        note: 'Сайт не подтвердил дату расписания',
      );
    }
    final checkedAt = clock();
    store.recordPublicationCheck(
      group,
      date,
      res.status == FetchStatus.notPublished && cached == null
          ? checkedAt
          : null,
    );
    switch (res.status) {
      case FetchStatus.ok:
        final slots = res.slots;
        if (slots == null || slots.any((s) => s.number < 1 || s.number > 7)) {
          return DayState(
            cached == null ? DayStatus.error : DayStatus.ok,
            schedule: cached,
            fromCache: cached != null,
            note: 'Проверьте номера пар в расписании',
          );
        }
        final loaded = DaySchedule(
          date: date,
          group: group,
          slots: slots,
          fetchedAt: checkedAt,
        );
        // Read after the fetch, not from the baseline captured when starting
        // it. Failed or ambiguous results do not replace verified snapshots.
        final verified = recordVerifiedSchedule(
          loaded,
          store.cachedSchedule(group, date),
        );
        if (store.settings.group == group) {
          store.putSchedule(verified, deferCacheWrite: background);
        }
        return DayState(DayStatus.ok, schedule: verified);
      case FetchStatus.noGroup:
        if (cached != null) {
          return DayState(
            DayStatus.ok,
            schedule: cached,
            fromCache: true,
            note: null,
          );
        }
        return const DayState(DayStatus.noGroup);
      case FetchStatus.notPublished:
        if (cached != null)
          return DayState(DayStatus.ok, schedule: cached, fromCache: true);
        return unpublishedDay(date, checkedAt);
      case FetchStatus.offline:
      case FetchStatus.error:
        if (cached != null) {
          return DayState(
            DayStatus.ok,
            schedule: cached,
            fromCache: true,
            note: res.status == FetchStatus.offline
                ? 'Нет сети — показано сохранённое расписание'
                : 'Показано сохранённое расписание',
          );
        }
        return DayState(
          res.status == FetchStatus.offline
              ? DayStatus.offline
              : DayStatus.error,
          note: res.message,
        );
    }
  }
}
