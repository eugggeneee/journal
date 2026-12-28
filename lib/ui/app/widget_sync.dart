import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, visibleForTesting, listEquals, mapEquals;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/widget_refresh.dart';
import '../../logic/widget_catalog_v2.dart';
import '../../logic/schedule/schedule_service.dart';

class _WidgetAvailability extends ValueNotifier<bool?> {
  _WidgetAvailability() : super(null);

  void report(bool ok, {required bool reasonChanged}) {
    if (value == ok && reasonChanged) {
      notifyListeners();
    } else {
      value = ok;
    }
  }
}

/// A native reply may take arbitrary time. Revoking the lease cannot cancel
/// a platform operation already accepted by the OS, but does cancel our Dart
/// waiter and timer. Its late success/error cannot affect the newer epoch.
class _WidgetWait {
  _WidgetWait(Future<bool> operation) {
    _timer = Timer(const Duration(seconds: 12), () {
      if (!_result.isCompleted) {
        _result.completeError(TimeoutException('Widget sync'));
      }
    });
    unawaited(
      operation.then<void>(
        (accepted) {
          _timer.cancel();
          if (!_result.isCompleted) _result.complete(accepted);
        },
        onError: (Object error, StackTrace stack) {
          _timer.cancel();
          if (!_result.isCompleted) _result.completeError(error, stack);
        },
      ),
    );
  }

  final _result = Completer<bool>();
  late final Timer _timer;
  Future<bool> get future => _result.future;

  void cancel() {
    _timer.cancel();
    if (!_result.isCompleted) _result.complete(false);
  }
}

/// A visible opt-in can wait for a current, durable native projection without
/// bypassing the serialized publisher or starting any activity itself.
class _TrackingPublicationWait {
  _TrackingPublicationWait(this.store) : epoch = store.widgetEpoch {
    _timer = Timer(const Duration(seconds: 12), () => finish(false));
  }
  final AppStore store;
  final int epoch;
  final _result = Completer<bool>();
  late final Timer _timer;
  Future<bool> get future => _result.future;

  bool belongsTo(AppStore candidate) =>
      identical(candidate, store) &&
      epoch == store.widgetEpoch &&
      store.currentWidgetEpoch;

  void finish(bool accepted) {
    _timer.cancel();
    if (!_result.isCompleted) _result.complete(accepted);
  }
}

class WidgetSync {
  static const channel = MethodChannel('eugggeneee.journal/widgets');
  // A warm app may receive a widget URL/Intent without a second resume.
  // The message is only a wakeup; the route stays in the existing native inbox
  // until the Shell consumes it with the 'open' method.
  static final routeAvailable = ValueNotifier<int>(0);
  static void listenForRoutes() {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'routeAvailable') {
        throw MissingPluginException('Неизвестный метод виджета');
      }
      routeAvailable.value++;
    });
  }

  static Future<String?> deviceZone() async {
    try {
      return await channel.invokeMethod<String>('deviceZone');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static final _availability = _WidgetAvailability();
  static ValueNotifier<bool?> get available => _availability;
  static String? failure;

  static void _report(String? issue) {
    final reasonChanged = failure != issue;
    failure = issue;
    _availability.report(issue == null, reasonChanged: reasonChanged);
  }

  Map<String, String>? _last;
  @visibleForTesting
  int encodedSnapshots = 0;
  bool _disposed = false;
  bool _active = true;
  bool _deferred = false;
  bool _busy = false;
  int _lease = 0;
  _WidgetWait? _wait;
  bool _leasedForceReload = false, _leasedRevalidation = false;
  bool _pending = false;
  bool _revalidate = false;
  bool _forceReload = false;
  int _failures = 0;
  AppStore? _store;
  final _trackingWaiters = <_TrackingPublicationWait>{};
  final _observed = <String, DayState>{};
  final _observedCache = <String, (DateTime?, int?)>{};
  final _loading = <String>{};
  (String, int, int)? _observedScope;
  int _observationRevision = 0;
  void observe(
    AppStore store,
    String group,
    int epoch,
    DateTime day,
    DayState? result,
  ) {
    if (_disposed ||
        store.settings.group != group ||
        store.widgetEpoch != epoch)
      return;
    _scopeObservations(store);
    final id = ymd(day), start = studyDay();
    final offset = dayDiff(day, addDays(start, 1 - start.weekday));
    if (offset < 0 || offset >= JournalWidgetSnapshot.daysInProjection) return;
    bool changed = false;
    if (result == null) {
      changed = _loading.add(id);
    } else {
      changed = _loading.remove(id);
      // Do not retain privileged/stale lesson data in this status cache.
      if (result.status == DayStatus.ok && result.note == null) {
        changed = (_observed.remove(id) != null) || changed;
        _observedCache.remove(id);
      } else {
        final next = DayState(
          result.status,
          fromCache: result.fromCache,
          reason: result.reason,
          showNote: result.showNote,
          note: result.note == null ? null : 'cached',
        );
        final previous = _observed[id];
        changed =
            changed ||
            (
                  previous?.status,
                  previous?.fromCache,
                  previous?.reason,
                  previous?.note,
                ) !=
                (next.status, next.fromCache, next.reason, next.note);
        _observed[id] = next;
        _observedCache[id] = _cacheIdentity(store, day);
      }
    }
    if (!changed) return;
    // Rollover across weeks, long-running foreground sessions.
    if (_observed.length > 28) {
      final oldest = _observed.keys.first;
      _observed.remove(oldest);
      _observedCache.remove(oldest);
    }
    if (_loading.length > 28) _loading.remove(_loading.first);
    _observationRevision++;
    schedule(store);
  }

  (DateTime?, int?) _cacheIdentity(AppStore store, DateTime day) {
    final cache = store.cachedSchedule(store.settings.group, day);
    return (cache?.fetchedAt, cache == null ? null : identityHashCode(cache));
  }

  void _scopeObservations(AppStore store) {
    final scope = (
      store.settings.group,
      store.widgetEpoch,
      store.watchGeneration,
    );
    if (_observedScope == scope) return;
    _observedScope = scope;
    _loading.clear();
    _observed.clear();
    _observedCache.clear();
    _observationRevision++;
  }

  void _pruneObservations(AppStore store) {
    _scopeObservations(store);
    // A newer verified cache can arrive via the automatic checker or
    // widget background restore, without a corresponding ScheduleRepo call.
    for (final id in _observed.keys.toList()) {
      final day = parseYmd(id);
      if (day == null || _observedCache[id] != _cacheIdentity(store, day)) {
        _observed.remove(id);
        _observedCache.remove(id);
        _observationRevision++;
      }
    }
  }

  Timer? _timer;
  Timer? _rollover;
  Timer? _retry;

  Future<bool> _awaitReply(Future<bool> operation) {
    final waiter = _WidgetWait(operation);
    _wait = waiter;
    return waiter.future;
  }

  void _cancelCurrentLease() {
    _lease++;
    _wait?.cancel();
    _wait = null;
    _busy = false;
    _forceReload = _forceReload || _leasedForceReload;
    _revalidate = _revalidate || _leasedRevalidation;
    _leasedForceReload = _leasedRevalidation = false;
  }

  void _cancelTrackingWaiters() {
    for (final waiter in _trackingWaiters) {
      waiter.finish(false);
    }
    _trackingWaiters.clear();
  }

  /// Revalidate the shared snapshot before an explicit native tracking start.
  /// An ACK from an old publication, privacy epoch, or store cannot release
  /// this fence. Neither a URL nor ordinary publication calls this method.
  Future<bool> ensureTrackingProjection(AppStore store) async {
    if (_disposed || !_active || !store.currentWidgetEpoch) return false;
    final waiter = _TrackingPublicationWait(store);
    _trackingWaiters.add(waiter);
    try {
      schedule(store, revalidate: true);
      return await waiter.future;
    } finally {
      waiter.finish(false);
      _trackingWaiters.remove(waiter);
    }
  }

  void _acceptedTrackingProjection(AppStore store) {
    if (_trackingWaiters.isEmpty || !_active || _deferred) return;
    for (final waiter in _trackingWaiters.toList()) {
      if (!waiter.belongsTo(store)) {
        waiter.finish(false);
        _trackingWaiters.remove(waiter);
      }
    }
    if (_trackingWaiters.isEmpty) return;
    if (_last == null ||
        !store.widgetPublicationReady ||
        !listEquals(_inputs, _snapshotInputs(store, journalNow()))) {
      // A newer cache/schedule/observation arrived during the native write.
      // Publish that state, rather than authorize tracking with the old ACK.
      _pending = _revalidate = true;
      return;
    }
    for (final waiter in _trackingWaiters) {
      waiter.finish(true);
    }
    _trackingWaiters.clear();
  }

  void dispose() {
    _disposed = true;
    _cancelTrackingWaiters();
    _cancelCurrentLease();
    _timer?.cancel();
    _rollover?.cancel();
    _retry?.cancel();
    _store = null;
    _loading.clear();
    _observed.clear();
    _observedCache.clear();
  }

  // Foreground retries are intentionally bounded in frequency. Never keep
  // a Dart timer alive merely to retry a launcher while the app is suspended.
  void foreground(bool value) {
    if (_disposed || _active == value) return;
    _active = value;
    if (!value) {
      _cancelTrackingWaiters();
      _timer?.cancel();
      _timer = null;
      _rollover?.cancel();
      _rollover = null;
      _retry?.cancel();
      _retry = null;
    }
  }

  /// While startup/resume imports committed background schedule facts,
  /// do not stamp an older in-memory cache as the newest foreground view.
  void deferPublication(bool value) {
    if (_disposed) return;
    _deferred = value;
    if (value) {
      _timer?.cancel();
      _timer = null;
    }
  }

  void retry(AppStore store) {
    if (_disposed) return;
    _last = null;
    _inputs = null;
    available.value = null;
    schedule(store, immediate: true, forceReload: true);
  }

  static Future<bool> writeBackground(
    AppStore store, {
    Map<String, DayState> states = const {},
    int? publicationTickUs,
  }) async {
    if (!store.widgetV2Ready || !store.currentWidgetEpoch) return false;
    final envelope = _envelope(
      store,
      journalNow(),
      states: states,
      publicationTickUs: publicationTickUs,
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (!store.widgetV2Ready || !store.currentWidgetEpoch) return false;
      final encoded = jsonEncode(envelope);
      if (!await prefs.setString('widgetV2Background', encoded)) {
        throw PlatformException(code: 'write');
      }
      await prefs.reload();
      return store.widgetV2Ready &&
          store.currentWidgetEpoch &&
          prefs.getString('widgetV2Background') == encoded;
    }
    if (!await _publish(envelope).timeout(const Duration(seconds: 12))) {
      throw PlatformException(code: 'sync');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    return store.widgetV2Ready && store.currentWidgetEpoch;
  }

  static Future<bool> _publish(Map<String, String> values) async =>
      await channel.invokeMethod<bool>('sync', values) == true;

  static Map<String, String> _envelope(
    AppStore store,
    DateTime now, {
    Map<String, DayState> states = const {},
    Set<String> loading = const {},
    int? publicationTickUs,
  }) {
    final projection = JournalWidgetSnapshot.build(
      store,
      now,
      policy: (personal: store.widgetV2Personal, rooms: store.widgetV2Rooms),
      states: states,
      loading: loading,
      publicationTickUs: defaultTargetPlatform == TargetPlatform.android
          ? publicationTickUs ?? Timeline.now
          : null,
    );
    return {
      'home': jsonEncode(projection.home),
      'lock': jsonEncode(projection.lock),
      'config': defaultTargetPlatform == TargetPlatform.iOS
          ? jsonEncode(iosWidgetRefreshConfig(store, now))
          : '{}',
      if (defaultTargetPlatform == TargetPlatform.iOS)
        'publicationTickUs': (publicationTickUs ?? Timeline.now).toString(),
    };
  }

  List<Object?>? _inputs;
  int? _scheduledEpoch;
  List<Object?> _snapshotInputs(AppStore store, DateTime now) {
    final day = studyDay(now), clock = minskClock(now);
    final monday = addDays(day, 1 - day.weekday);
    final minute = clock.hour * 60 + clock.minute;
    return [
      day,
      dateOnly(now.toLocal()),
      now.toLocal().timeZoneOffset,
      _observationRevision,
      minute >= 810,
      minute >= 960,
      store.settings.group,
      store.widgetEpoch,
      store.watchGeneration,
      store.widgetV2Ready,
      store.recoveryRequired,
      store.onboarded,
      store.widgetV2Personal,
      store.widgetV2Rooms,
      if (store.onboarded && store.hasGroup && !store.recoveryRequired) ...[
        for (var i = 0; i < JournalWidgetSnapshot.daysInProjection; i++) ...[
          store.cachedSchedule(store.settings.group, addDays(monday, i)),
          store.missingPublication(store.settings.group, addDays(monday, i)),
          store.bellProfileFor(addDays(monday, i)),
        ],
        if (store.widgetV2Personal) ...[
          ...store.tasks,
          ...store.grades,
          ...store.absences,
          for (final e in store.settings.goals.entries) (e.key, e.value),
          for (final e in store.settings.semesterSplits.entries)
            (e.key, e.value),
        ],
      ],
    ];
  }

  static Duration _untilChange(DateTime now) {
    final study = studyDay(now), local = now.toLocal();
    final dates = [
      now.add(const Duration(minutes: 1)),
      minskInstant(study, 810),
      minskInstant(study, 960),
      minskInstant(study, 1440),
      DateTime(local.year, local.month, local.day + 1),
    ]..sort();
    return dates.firstWhere((d) => d.isAfter(now)).difference(now);
  }

  static const _retryDelays = <Duration>[
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 4),
    Duration(seconds: 8),
    Duration(seconds: 15),
    Duration(seconds: 30),
  ];

  void _armClock(DateTime now, AppStore store) {
    _rollover?.cancel();
    if (_active &&
        store.hasGroup &&
        const String.fromEnvironment('JOURNAL_CLOCK').isEmpty) {
      _rollover = Timer(_untilChange(now), () {
        _rollover = null;
        schedule(store, immediate: true);
      });
    }
  }

  void _reportFailure(String issue) {
    _last = null;
    _inputs = null;
    _report(issue);
    _retry?.cancel();
    _retry = null;
    // Signing errors are structural, not a retry loop. Resume or an
    // explicit retry still rechecks the native container.
    if (!_active || _disposed || issue == 'group' || issue == 'extension') {
      _cancelTrackingWaiters();
      if (issue == 'group' || issue == 'extension') {
        _rollover?.cancel();
        _rollover = null;
      }
      return;
    }
    final delay = _retryDelays[_failures.clamp(0, _retryDelays.length - 1)];
    _failures = (_failures + 1).clamp(0, _retryDelays.length - 1);
    _retry = Timer(delay, () {
      _retry = null;
      final store = _store;
      if (store != null && _active && !_disposed) {
        schedule(store, immediate: true);
      }
    });
  }

  Future<void> _drain() async {
    final store = _store;
    if (_disposed || _deferred || _busy || !_pending || store == null) return;
    _busy = true;
    final lease = ++_lease;
    bool ownsLease() => !_disposed && _lease == lease && _store == store;
    _pending = false;
    final forceReload = _leasedForceReload = _forceReload;
    final revalidate = _leasedRevalidation = _revalidate;
    _forceReload = _revalidate = false;
    var epoch = store.widgetEpoch;
    String? issue;
    try {
      if (!store.widgetV2Ready) {
        final migrated = await _awaitReply(store.retryWidgetMigration());
        if (!ownsLease()) return;
        if (!migrated) {
          issue = 'migration';
          return;
        }
        epoch = store.widgetEpoch;
      }
      if (!ownsLease()) return;
      var now = journalNow();
      _armClock(now, store);
      _pruneObservations(store);
      var inputs = _snapshotInputs(store, now);
      if (!revalidate &&
          !forceReload &&
          _last != null &&
          listEquals(_inputs, inputs))
        return;
      // Do not stamp a snapshot ahead of the persisted records or device
      // privacy generation that another engine will read.
      if (!store.widgetPublicationReady) {
        final prepared = await _awaitReply(store.prepareWidgetPublication());
        if (!ownsLease()) return;
        if (!prepared) {
          issue = 'write';
          return;
        }
      }
      if (!ownsLease()) return;
      if (_deferred || epoch != store.widgetEpoch) {
        _pending = !_disposed;
        return;
      }
      now = journalNow();
      _armClock(now, store);
      _pruneObservations(store);
      inputs = _snapshotInputs(store, now);
      if (!revalidate &&
          !forceReload &&
          _last != null &&
          listEquals(_inputs, inputs))
        return;
      final envelope = _envelope(
        store,
        now,
        states: _observed,
        loading: _loading,
      );
      encodedSnapshots++;
      if (!revalidate && !forceReload && mapEquals(envelope, _last)) {
        _inputs = inputs;
        return;
      }
      final payload = forceReload
          ? {...envelope, 'forceReload': 'true'}
          : envelope;
      final accepted = await _awaitReply(_publish(payload));
      if (!ownsLease()) return;
      if (!accepted) {
        issue = 'sync';
      } else if (epoch == store.widgetEpoch) {
        // Only a native acceptance can populate the deduplication cache.
        // Changes arriving while it was in flight remain pending.
        _inputs = inputs;
        _last = envelope;
        _failures = 0;
        _retry?.cancel();
        _retry = null;
        _report(null);
        _acceptedTrackingProjection(store);
      }
    } on MissingPluginException {
      issue = 'plugin';
    } on PlatformException catch (error) {
      issue = error.code;
    } on TimeoutException {
      issue = 'timeout';
    } catch (_) {
      issue = 'sync';
    } finally {
      if (ownsLease()) {
        _wait?.cancel();
        _wait = null;
        _busy = false;
        _leasedForceReload = _leasedRevalidation = false;
        final urgentPending = _pending && (_revalidate || _forceReload);
        final epochChanged = epoch != store.widgetEpoch;
        if (epochChanged) {
          _last = null;
          _inputs = null;
          _pending = true;
          _forceReload = _forceReload || forceReload;
          _revalidate = _revalidate || revalidate;
        } else if (_deferred) {
          _pending = true;
          _forceReload = _forceReload || forceReload;
          _revalidate = _revalidate || revalidate;
        } else if (issue != null) {
          // Explicit reload is not lost when the native bridge temporarily
          // rejects it. A retry builds the current store, not stale JSON.
          _forceReload = _forceReload || forceReload;
          _revalidate = _revalidate || revalidate;
          _reportFailure(issue);
        }
        if (_pending &&
            (epochChanged || (_active && (issue == null || urgentPending)))) {
          unawaited(_drain());
        }
      }
    }
  }

  /// Coalesce bursts without extending a trailing debounce forever. Resume
  /// revalidates native storage even if the Dart projection is unchanged.
  void schedule(
    AppStore store, {
    bool immediate = false,
    bool revalidate = false,
    bool forceReload = false,
  }) {
    if (_disposed) return;
    for (final waiter in _trackingWaiters.toList()) {
      if (!waiter.belongsTo(store)) {
        waiter.finish(false);
        _trackingWaiters.remove(waiter);
      }
    }
    final revoke =
        _scheduledEpoch != null && _scheduledEpoch != store.widgetEpoch;
    _scheduledEpoch = store.widgetEpoch;
    if (_store != store || revoke) {
      // Privacy/group invalidation must never wait for an obsolete native
      // acknowledgement. Native epoch admission also rejects late old data.
      if (_busy) _cancelCurrentLease();
      _last = null;
      _inputs = null;
      _failures = 0;
      _scopeObservations(store);
    }
    _store = store;
    _pending = true;
    _revalidate = _revalidate || revalidate;
    _forceReload = _forceReload || forceReload;
    if (immediate || revoke || revalidate || forceReload) {
      _timer?.cancel();
      _timer = null;
      _retry?.cancel();
      _retry = null;
      unawaited(_drain());
    } else if (_active && !_busy && _retry == null) {
      _timer ??= Timer(const Duration(milliseconds: 150), () {
        _timer = null;
        unawaited(_drain());
      });
    }
  }
}
