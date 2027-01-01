import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/confirmed_lesson.dart';
import '../../logic/schedule/schedule_service.dart';

/// The platform sees a single anonymous lesson window. Only the visible
/// lesson button may start a session: publishing a window never opts in.
class LessonTrackingBridge {
  LessonTrackingBridge(this.store, this.repo) {
    store.addListener(_changed);
    repo.onCurrentDayChanged = _observed;
  }
  final AppStore store;
  final ScheduleRepo repo;
  static const channel = MethodChannel('eugggeneee.journal/tracking');
  static final routeAvailable = ValueNotifier<int>(0);
  static void listenForRoutes() {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'routeAvailable') throw MissingPluginException();
      routeAvailable.value++;
    });
  }

  static Future<String?> deviceZone() async {
    try {
      return await channel.invokeMethod<String>('deviceZone');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  /// Called exclusively by the mobile background schedule checker. The native
  /// endpoint can only extend an existing, still-fresh identical segment; it
  /// cannot create a session or make one bridge instance trust another.
  static Future<bool> refreshActiveLesson(
    AppStore store,
    DaySchedule verified,
    DateTime now,
  ) async {
    if (kIsWeb ||
        (defaultTargetPlatform != TargetPlatform.iOS &&
            defaultTargetPlatform != TargetPlatform.android) ||
        store.recoveryRequired ||
        !store.onboarded ||
        !store.checkSchedule ||
        !store.hasGroup ||
        store.settings.group != verified.group ||
        !sameDay(verified.date, studyDay(now)))
      return false;
    final bells = store.bellProfileFor(verified.date);
    final slot = confirmedLesson(
      instant: now,
      group: store.settings.group,
      schedule: verified,
      bells: bells,
    );
    if (slot == null) return false;
    final payload = trackingWindow(
      epoch: store.watchGeneration,
      number: slot.number,
      bell: bells[slot.number]!,
      instant: now,
      verified: verified,
    ).toPayload();
    try {
      return await channel
              .invokeMethod<bool>('refreshActiveTracking', payload)
              .timeout(const Duration(seconds: 5)) ==
          true;
    } on Exception {
      return false;
    }
  }

  bool _active = false, _disposed = false;
  bool get _mobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);
  Timer? _timer;
  (String, int, DateTime)? _loading;
  (String, int, DateTime, DaySchedule?)? _uncertain;
  Map<String, int>? _lastSent;
  int _revision = 0;

  void _observed(String group, int generation, DateTime day, DayState? result) {
    if (!sameDay(day, studyDay(repo.clock())) ||
        group != store.settings.group ||
        generation != store.watchGeneration)
      return;
    final identity = (group, generation, day, store.cachedSchedule(group, day));
    final key = (group, generation, day);
    if (result == null) {
      _loading = key;
      _uncertain = identity;
    } else {
      if (_loading == key) _loading = null;
      if (result.status == DayStatus.ok && result.note == null) {
        if (!result.fromCache || _uncertain != identity) _uncertain = null;
      } else {
        _uncertain = identity;
      }
    }
    _changed();
  }

  Map<String, int> _window(DateTime now) {
    final epoch = store.watchGeneration, group = store.settings.group;
    final day = studyDay(now), schedule = store.cachedSchedule(group, day);
    final invalid = {'epoch': epoch};
    if (!store.onboarded ||
        store.recoveryRequired ||
        !store.hasGroup ||
        _loading == (group, epoch, day) ||
        _uncertain == (group, epoch, day, schedule))
      return invalid;
    final bells = store.bellProfileFor(day);
    final slot = confirmedLesson(
      instant: now,
      group: group,
      schedule: schedule,
      bells: bells,
    );
    if (slot == null) return invalid;
    return trackingWindow(
      epoch: epoch,
      number: slot.number,
      bell: bells[slot.number]!,
      instant: now,
      verified: schedule!,
    ).toPayload();
  }

  void _changed() => unawaited(_sync());

  void foreground(bool active) {
    if (_disposed) return;
    _active = active;
    _lastSent = null;
    ++_revision;
    _cancelAck?.call();
    _timer?.cancel();
    if (active) _changed();
  }

  VoidCallback? _cancelAck;

  /// Bound a native wait without leaving timeout timers alive on a covered
  /// app, during teardown, or after a newer publication supersedes this one.
  Future<bool> _write(Map<String, int> payload) {
    _cancelAck?.call();
    final result = Completer<bool>();
    late final Timer timer;
    late final VoidCallback cancel;
    void finish(bool accepted) {
      if (result.isCompleted) return;
      timer.cancel();
      if (identical(_cancelAck, cancel)) _cancelAck = null;
      result.complete(accepted);
    }

    cancel = () => finish(false);
    _cancelAck = cancel;
    timer = Timer(const Duration(seconds: 10), cancel);
    unawaited(
      channel
          .invokeMethod<bool>('syncTracking', payload)
          .then<void>(
            (ok) => finish(ok == true),
            onError: (Object _, StackTrace _) => cancel(),
          ),
    );
    return result.future;
  }

  Future<bool> prepare() => _sync(explicit: true);

  Future<bool> _sync({bool explicit = false}) async {
    if (!_active || _disposed || !_mobile) return false;
    final now = repo.clock();
    final payload = _window(now);
    _timer?.cancel();
    if (store.onboarded &&
        store.hasGroup &&
        const String.fromEnvironment('JOURNAL_CLOCK').isEmpty) {
      final next = <DateTime>[
        now.add(
          Duration(milliseconds: 60000 - now.millisecondsSinceEpoch % 60000),
        ),
      ];
      if (payload['segmentEndMs'] case final edge?)
        next.add(DateTime.fromMillisecondsSinceEpoch(edge));
      if (payload['verifiedAtMs'] case final verified?)
        next.add(
          DateTime.fromMillisecondsSinceEpoch(verified)
              .add(const Duration(minutes: 20)),
        );
      next.sort();
      _timer = Timer(next.first.difference(now), _changed);
    }
    if (!explicit && mapEquals(payload, _lastSent)) return false;
    final revision = ++_revision;
    _lastSent = payload;
    try {
      final ok = await _write(payload);
      if (revision != _revision || _disposed || !_active) return false;
      if (ok != true) _lastSent = null;
      return ok == true &&
          payload.containsKey('number') &&
          mapEquals(payload, _window(repo.clock()));
    } on Exception {
      if (revision == _revision) _lastSent = null;
      return false;
    }
  }

  void dispose() {
    _disposed = true;
    ++_revision;
    _cancelAck?.call();
    _timer?.cancel();
    store.removeListener(_changed);
    repo.onCurrentDayChanged = null;
  }
}
