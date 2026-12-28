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
  int _revision = 0;
  final _observed = <String, DayState>{};
  final _loading = <String>{};
  int? _observedEpoch;
  int _observationRevision = 0;
  void observe(
    AppStore store,
    String group,
    int epoch,
    DateTime day,
    DayState? result,
  ) {
    if (store.settings.group != group || store.widgetEpoch != epoch) return;
    if (_observedEpoch != epoch) {
      _loading.clear();
      _observed.clear();
      _observedEpoch = epoch;
    }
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
      }
    }
    if (!changed) return;
    // Rollover across weeks, long-running foreground sessions.
    if (_observed.length > 28) _observed.remove(_observed.keys.first);
    if (_loading.length > 28) _loading.remove(_loading.first);
    _observationRevision++;
    schedule(store);
  }

  Timer? _timer;
  Timer? _rollover;

  void dispose() {
    _timer?.cancel();
    _rollover?.cancel();
    _revision++;
    _loading.clear();
    _observed.clear();
  }

  void retry(AppStore store) {
    _last = null;
    available.value = null;
    if (store.widgetV2Ready) {
      schedule(store, immediate: true, forceReload: true);
      return;
    }
    final token = ++_revision;
    unawaited(() async {
      final ready = await store.retryWidgetMigration();
      if (_revision != token) return;
      if (ready) {
        schedule(store, immediate: true, forceReload: true);
      } else {
        _report('migration');
      }
    }());
  }

  static Future<void> writeBackground(
    AppStore store, {
    Map<String, DayState> states = const {},
    int? publicationTickUs,
  }) async {
    if (!store.widgetV2Ready || !store.currentWidgetEpoch) return;
    final envelope = _envelope(
      store,
      journalNow(),
      states: states,
      publicationTickUs: publicationTickUs,
    );
    if (defaultTargetPlatform == TargetPlatform.android) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      if (store.widgetV2Ready && store.currentWidgetEpoch) {
        if (!await prefs.setString(
          'widgetV2Background',
          jsonEncode(envelope),
        )) {
          throw PlatformException(code: 'write');
        }
      }
    } else if (!await _publish(envelope)) {
      throw PlatformException(code: 'sync');
    }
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
      minskInstant(study, 810),
      minskInstant(study, 960),
      minskInstant(study, 1440),
      DateTime(local.year, local.month, local.day + 1),
    ]..sort();
    return dates.firstWhere((d) => d.isAfter(now)).difference(now);
  }

  /// Resume revalidates the native pointer even if the Dart projection did
  /// not change (the OS may have recreated the extension/container). Only
  /// explicit retry requests an unconditional launcher timeline reload.
  void schedule(
    AppStore store, {
    bool immediate = false,
    bool revalidate = false,
    bool forceReload = false,
  }) {
    _timer?.cancel();
    final revoke =
        _scheduledEpoch != null && _scheduledEpoch != store.widgetEpoch;
    _scheduledEpoch = store.widgetEpoch;
    if (revoke) {
      _inputs = null;
      _last = null;
      if (_observedEpoch != store.widgetEpoch) {
        _observed.clear();
        _loading.clear();
      }
    }
    Future<void> sync() async {
      if (!store.widgetV2Ready) {
        _revision++;
        _inputs = null;
        _last = null;
        _rollover?.cancel();
        _report('migration');
        return;
      }
      final now = journalNow();
      _rollover?.cancel();
      if (store.hasGroup &&
          const String.fromEnvironment('JOURNAL_CLOCK').isEmpty) {
        _rollover = Timer(
          _untilChange(now),
          () => schedule(store, immediate: true),
        );
      }
      final inputs = _snapshotInputs(store, now);
      if (!revalidate &&
          !forceReload &&
          _last != null &&
          listEquals(_inputs, inputs)) {
        return;
      }
      _inputs = inputs;
      encodedSnapshots++;
      final envelope = _envelope(
        store,
        now,
        states: _observed,
        loading: _loading,
      );
      if (!revalidate && !forceReload && mapEquals(envelope, _last)) return;
      final revision = ++_revision;
      _last = envelope;
      String? issue;
      try {
        final payload = forceReload
            ? {...envelope, 'forceReload': 'true'}
            : envelope;
        if (!await _publish(payload)) issue = 'sync';
      } on MissingPluginException {
        issue = 'plugin';
      } on PlatformException catch (error) {
        issue = error.code;
      }
      if (_revision != revision) return;
      if (issue != null) _last = null;
      _report(issue);
    }

    if (immediate || revoke || revalidate || forceReload) {
      unawaited(sync());
    } else {
      _timer = Timer(const Duration(milliseconds: 150), sync);
    }
  }
}
