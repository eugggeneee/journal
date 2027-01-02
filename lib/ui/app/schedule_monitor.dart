import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../data/models.dart';
import '../../logic/schedule/check_coordinator.dart';
import '../../logic/schedule/schedule_service.dart';
import 'notification_sync.dart';
import 'lesson_tracking_bridge.dart';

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

@pragma('vm:entry-point')
void scheduleDispatcher() {
  Workmanager().executeTask((name, input) async {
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
      DaySchedule? verifiedToday;
      await checks.runForActiveTracking((value) => verifiedToday = value);
      if (verifiedToday case final verified?) {
        // Only a genuinely successful current-day fetch may extend an already
        // active native session. Re-read the current group, epoch and bells.
        await prefs.reload();
        final latest = await AppStore.load(background: true);
        try {
          if (latest.settings.group == group &&
              latest.watchGeneration == generation) {
            await LessonTrackingBridge.refreshActiveLesson(
              latest,
              verified,
              journalNow(),
            );
          }
        } finally {
          latest.dispose();
        }
      }
      // Фоновый isolate обновляет расписание без уведомлений и не
      // переписывает персональные таймеры из устаревшей копии AppStore.
      // Очередь напоминаний сверяется в главном isolate при возобновлении.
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
            final allowed = await LessonTrackingBridge.channel
                .invokeMethod<bool>('background');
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
      await restoreCurrentSchedule();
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

  Future<void> restoreCurrentSchedule() async {
    if (_disposed ||
        !store.hasGroup ||
        (!Platform.isAndroid && !Platform.isIOS))
      return;
    try {
      await checks.restore();
    } catch (_) {
      // The on-device schedule is still available while the database is locked.
    }
  }

  void foreground(bool value) {
    _active = value;
    _timer?.cancel();
    if (value) {
      unawaited(_tick());
      if (Platform.isIOS && checks.enabled) unawaited(_permission());
      if (Platform.isAndroid && checks.enabled && _dispatcher == null) {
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
        await LessonTrackingBridge.channel.invokeMethod<bool>('background') ==
            false,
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
