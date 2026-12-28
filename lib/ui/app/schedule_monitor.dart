import 'dart:async';
import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:io';

import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/schedule/check_coordinator.dart';
import '../../logic/schedule/schedule_changes.dart';
import '../../logic/schedule/schedule_service.dart';
import '../../logic/widget_refresh.dart';
import '../../logic/widget_catalog_v2.dart' show JournalWidgetSnapshot;
import 'notification_sync.dart';
import 'widget_sync.dart';

const _name = 'eugggeneee.journal.schedule';

Duration _delay(DateTime now, {bool ran = false}) {
  final delay = nextCheck(now, ran ? now : null).difference(now);
  return delay.isNegative ? Duration.zero : delay;
}

Future<void> _schedule({bool ran = false}) async {
  await Workmanager().registerPeriodicTask(
    _name,
    _name,
    frequency: checkPeriod,
    initialDelay: _delay(journalNow(), ran: ran),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.keep,
    constraints: Constraints(networkType: NetworkType.connected),
  );
}

/// Background network work may have started before a foreground grade/task
/// edit. Reload personal data and restore all committed schedule facts just
/// before publishing; never re-publish that worker's original AppStore.
/// The native ordering stamp precedes the final read, so an intervening
/// foreground publication (even on a wall-clock rewind) cannot lose to it.
Future<bool> publishLatestScheduleWidgets({
  required SharedPreferences prefs,
  required int epoch,
  required String group,
  required int generation,
  required Future<bool> Function() stillCurrent,
  Map<String, DayState> states = const {},
}) async {
  final publicationTickUs =
      defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS
      ? Timeline.now
      : null;
  await prefs.reload();
  final latest = await AppStore.load(background: true);
  final merged = ScheduleCheckCoordinator(latest, background: true);
  try {
    if (latest.recoveryRequired ||
        !latest.widgetV2Ready ||
        !latest.onboarded ||
        !latest.hasGroup ||
        latest.widgetEpoch != epoch ||
        latest.settings.group != group ||
        latest.watchGeneration != generation) {
      return false;
    }
    final day = studyDay();
    final restored = await merged.restoreWidgetDays(
      addDays(day, 1 - day.weekday),
      JournalWidgetSnapshot.daysInProjection,
    );
    if (!await stillCurrent() || !latest.currentWidgetEpoch) return false;
    return await WidgetSync.writeBackground(
      latest,
      states: {...states, ...restored},
      publicationTickUs: publicationTickUs,
    );
  } finally {
    merged.dispose();
    latest.dispose();
  }
}

Future<bool> _refreshWidget(Map<String, dynamic>? input) async {
  final request = WidgetRefreshRequest.parse(input, journalNow());
  if (request == null) return true;
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  final store = await AppStore.load(background: true);
  if (store.recoveryRequired || !store.widgetV2Ready) {
    store.dispose();
    return false;
  }
  final epoch = store.widgetEpoch;
  final group = store.settings.group;
  final generation = store.watchGeneration;
  Future<bool> currentProfile() async {
    await prefs.reload();
    final live = await AppStore.load(background: true);
    final current =
        live.widgetV2Ready &&
        epoch == live.widgetEpoch &&
        live.onboarded &&
        group == live.settings.group &&
        generation == live.watchGeneration;
    live.dispose();
    return current;
  }

  final checks = ScheduleCheckCoordinator(
    store,
    background: true,
    stillCurrent: currentProfile,
  );
  var status = 'error';
  try {
    if (!store.onboarded || !store.hasGroup) {
      status = 'unavailable';
    } else {
      await checks.restore();
      final old = store.cachedSchedule(group, request.day);
      final result = await checks.check(request.day);
      if (await currentProfile()) {
        // Merge other days committed by another engine before publishing
        // a whole set of widget frames. No personal data is saved here.
        await checks.restore();
        final fresh = store.cachedSchedule(group, request.day);
        final differs =
            fresh != null &&
            (old == null ||
                compareScheduleSlots(old.slots, fresh.slots).isNotEmpty);
        status = widgetRefreshStatus(result, changed: differs);
        if (await currentProfile()) {
          final published = await publishLatestScheduleWidgets(
            prefs: prefs,
            epoch: epoch,
            group: group,
            generation: generation,
            stillCurrent: currentProfile,
            states: {
              ymd(request.day): DayState(
                result.status,
                fromCache: result.fromCache,
                reason: result.reason,
                showNote: result.showNote,
                note: result.note == null ? null : "cached",
              ),
            },
          );
          if (!published) status = 'error';
        } else {
          status = 'error';
        }
      }
    }
  } catch (_) {
    status = 'error';
  } finally {
    try {
      await prefs.setString(request.key, jsonEncode(request.result(status)));
    } finally {
      checks.dispose();
      store.dispose();
    }
  }
  return true;
}

@pragma('vm:entry-point')
void scheduleDispatcher() {
  Workmanager().executeTask((name, input) async {
    if (Platform.isAndroid && name == WidgetRefreshRequest.taskName) {
      return _refreshWidget(input);
    }
    if (name != _name) return true;
    if (Platform.isAndroid && !inCheckWindow(journalNow())) return true;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final store = await AppStore.load(background: true);
    if (store.recoveryRequired) {
      store.dispose();
      return false;
    }
    final generation = store.watchGeneration;
    final group = store.settings.group;
    final epoch = store.widgetEpoch;
    Future<bool> current() async {
      await prefs.reload();
      final latest = await AppStore.load(background: true);
      final ok =
          latest.checkSchedule &&
          latest.watchGeneration == generation &&
          group == latest.settings.group &&
          latest.onboarded;
      latest.dispose();
      return ok;
    }

    final checks = ScheduleCheckCoordinator(
      store,
      background: true,
      stillCurrent: current,
    );
    try {
      if (!checks.enabled) {
        await Workmanager().cancelByUniqueName(_name);
        return true;
      }
      if (Platform.isIOS) {
        // Workmanager также переустанавливает BGAppRefresh до вызова Dart.
        // Уточняем ближайшее окно, сохраняя проверку при отказе системы.
        try {
          await _schedule(ran: true);
        } on PlatformException {}
      }
      if (!inCheckWindow(journalNow())) return true;
      await checks.run();
      // Фоновый isolate обновляет расписание без уведомлений и не
      // переписывает персональные таймеры из устаревшей копии AppStore.
      // Очередь напоминаний сверяется в главном isolate при возобновлении.
      if (await current()) {
        await publishLatestScheduleWidgets(
          prefs: prefs,
          epoch: epoch,
          group: group,
          generation: generation,
          stillCurrent: current,
        );
      }
      return true;
    } catch (_) {
      // Не создавать цепочку повторных сетевых попыток вне окна.
      return true;
    } finally {
      checks.dispose();
      store.dispose();
    }
  });
}

class ScheduleMonitor {
  ScheduleMonitor(this.store, this.repo, this.alerts);
  final AppStore store;
  final ScheduleRepo repo;
  final NotificationSync alerts;
  late final checks = alerts.checks;
  Timer? _timer;
  bool _active = true;
  bool _disposed = false;
  bool _busy = false;
  bool _again = false;
  (bool, String, int)? _last;
  Future<void> _jobs = Future.value();
  Future<void>? _dispatcher;

  Future<void> _initDispatcher() async {
    try {
      await (_dispatcher ??= Workmanager().initialize(scheduleDispatcher));
    } catch (_) {
      _dispatcher = null;
      rethrow;
    }
  }

  void start() {
    repo.manualCheck = (day) => checks.check(day);
    if (Platform.isAndroid) {
      // The widget must work even when automated timetable checks are off.
      _jobs = _jobs.then((_) async {
        try {
          await _initDispatcher();
        } catch (_) {
          // A later Android foreground event can retry initialization.
        }
      });
    }
    store.addListener(_settings);
    _settings();
  }

  void _settings() {
    final state = (checks.enabled, store.settings.group, store.watchGeneration);
    if (_last == state) return;
    final was = _last;
    _last = state;
    _timer?.cancel();
    if (state.$1 && _active) unawaited(_tick());
    if (!state.$1 && was == null && state.$3 == 0) return;
    _jobs = _jobs.then((_) async {
      if (_disposed || _last != state) return;
      try {
        await _initDispatcher();
        if (state.$1) {
          await _schedule(ran: inCheckWindow(journalNow()));
          if (Platform.isIOS) {
            final allowed = await WidgetSync.channel.invokeMethod<bool>(
              'background',
            );
            alerts.backgroundStatus(allowed == false);
          } else {
            alerts.backgroundStatus(false);
          }
        } else {
          await Workmanager().cancelByUniqueName(_name);
          alerts.backgroundStatus(false);
        }
      } catch (_) {
        alerts.backgroundStatus(state.$1);
      }
    });
  }

  Future<void> _tick() async {
    if (_disposed || !_active || !checks.enabled) return;
    if (_busy) {
      _again = true;
      return;
    }
    _busy = true;
    _timer?.cancel();
    Duration delay = checkPeriod;
    try {
      await checks.run();
      await restoreForWidgets();
      final last = (await checks.records()).firstOrNull;
      final now = journalNow();
      delay = nextCheck(now, last?.attempt).difference(now);
      if (delay.inSeconds < 1) delay = checkPeriod;
      alerts.checked();
    } catch (_) {
      alerts.backgroundStatus(true);
    } finally {
      _busy = false;
      if (!_disposed && _active && checks.enabled) {
        _timer = Timer(_again ? Duration.zero : delay, _tick);
      }
      _again = false;
    }
  }

  Future<void> restoreForWidgets() async {
    if (_disposed ||
        !store.hasGroup ||
        (!Platform.isAndroid && !Platform.isIOS))
      return;
    final group = store.settings.group;
    final epoch = store.widgetEpoch;
    final generation = store.watchGeneration;
    try {
      final day = studyDay();
      final facts = await checks.restoreWidgetDays(
        addDays(day, 1 - day.weekday),
        JournalWidgetSnapshot.daysInProjection,
      );
      if (_disposed ||
          group != store.settings.group ||
          epoch != store.widgetEpoch ||
          generation != store.watchGeneration)
        return;
      for (final entry in facts.entries) {
        final date = parseYmd(entry.key);
        if (date != null)
          repo.onObservedDay?.call(group, epoch, date, entry.value);
      }
    } catch (_) {
      // The current app cache is still available.
    }
  }

  void foreground(bool value) {
    _active = value;
    _timer?.cancel();
    if (value) {
      unawaited(_tick());
      if (Platform.isIOS && checks.enabled) unawaited(_permission());
      if (Platform.isAndroid && _dispatcher == null) {
        _jobs = _jobs.then((_) async {
          if (_disposed) return;
          try {
            await _initDispatcher();
          } catch (_) {}
        });
      }
    }
  }

  Future<void> _permission() async {
    try {
      alerts.backgroundStatus(
        await WidgetSync.channel.invokeMethod<bool>('background') == false,
      );
    } on PlatformException {
      alerts.backgroundStatus(true);
    } on MissingPluginException {
      alerts.backgroundStatus(true);
    }
  }

  void dispose() {
    _disposed = true;
    store.removeListener(_settings);
    repo.manualCheck = null;
    _timer?.cancel();
  }
}
