import 'dart:async';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, listEquals;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/widget_route.dart';
import '../kit/components/feedback.dart';
import '../kit/animation/scene.dart';
import '../kit/foundation/journal_theme.dart' show JournalInsets;
import 'scope.dart';
import 'widget_sync.dart';

typedef _TrackingState = ({bool supported, bool active});
typedef _Window = ({
  int epoch,
  int number,
  int startMs,
  int endMs,
  int segmentEndMs,
});

/// The ordinary Now link only presents a lesson. A native activity starts
/// solely from the visible opt-in control, never from a URL, resume or sync.
class LessonTrackingButton extends StatelessWidget {
  const LessonTrackingButton({
    super.key,
    required this.date,
    required this.slot,
  });
  final DateTime date;
  final LessonSlot slot;
  @override
  Widget build(BuildContext context) => _Control(date: date, slot: slot);
}

/// Settings is a status/control surface, not a second implicit opt-in.
class WidgetTrackingStatus extends StatelessWidget {
  const WidgetTrackingStatus({super.key});
  @override
  Widget build(BuildContext context) => const _Control();
}

class _Control extends StatefulWidget {
  const _Control({this.date, this.slot});
  final DateTime? date;
  final LessonSlot? slot;
  @override
  State<_Control> createState() => _ControlState();
}

class _ControlState extends State<_Control> with WidgetsBindingObserver {
  int _revision = 0, _interactionRevision = 0;
  bool _busy = false, _readingStatus = false;
  bool _visibleApp = true, _visibleRoute = true;
  DateTime? _lastStatusRead;
  final _cancelReplies = <VoidCallback>{};
  String? _groupAtOpen;
  _TrackingState? _status;
  Object? _identity;
  Timer? _timer;
  bool get _settings => widget.slot == null;
  bool get _visible => _visibleApp && _visibleRoute;
  bool get _mobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.iOS ||
          defaultTargetPlatform == TargetPlatform.android);

  AppStore get _store =>
      context.getInheritedWidgetOfExactType<StoreScope>()!.notifier!;
  DateTime get _now => StoreScope.repoOf(context).clock();

  _Window? _window() {
    final date = widget.date, shown = widget.slot, store = _store;
    if (date == null ||
        shown == null ||
        !store.onboarded ||
        store.recoveryRequired ||
        !store.currentWidgetEpoch ||
        store.settings.group != _groupAtOpen)
      return null;
    final instant = _now;
    if (!sameDay(studyDay(instant), date)) return null;
    final schedule = store.cachedSchedule(store.settings.group, date);
    final bells = store.bellProfileFor(date);
    final actual = widgetActiveLesson(
      instant: instant,
      group: store.settings.group,
      schedule: schedule,
      bells: bells,
    );
    if (actual == null ||
        actual.number != shown.number ||
        !listEquals(actual.entries, shown.entries))
      return null;
    final b = bells[actual.number]!;
    final end = minskInstant(date, b.end).millisecondsSinceEpoch;
    final breakStart = b.hasBreak ? minskInstant(date, b.breakStart!) : null;
    return (
      epoch: store.widgetEpoch,
      number: actual.number,
      startMs: minskInstant(date, b.start).millisecondsSinceEpoch,
      endMs: end,
      segmentEndMs: breakStart != null && instant.isBefore(breakStart)
          ? breakStart.millisecondsSinceEpoch
          : end,
    );
  }

  /// A hung bridge must not permanently disable an explicit user control.
  /// Cancel the Dart wait on disposal and consume any late native reply.
  Future<T?> _boundedReply<T>(Future<T?> operation) {
    final response = Completer<T?>();
    late final Timer timer;
    late final VoidCallback cancel;
    void finish(T? value) {
      timer.cancel();
      _cancelReplies.remove(cancel);
      if (!response.isCompleted) response.complete(value);
    }

    cancel = () => finish(null);
    timer = Timer(const Duration(seconds: 12), cancel);
    _cancelReplies.add(cancel);
    unawaited(
      operation.then<void>(
        finish,
        onError: (Object _, StackTrace _) => cancel(),
      ),
    );
    return response.future;
  }

  Future<_TrackingState?> _read() async {
    try {
      final result = await _boundedReply(
        WidgetSync.channel.invokeMapMethod<String, Object?>('trackingStatus'),
      );
      if (result?['supported'] is! bool || result?['active'] is! bool)
        return null;
      return (
        supported: result!['supported'] as bool,
        active: result['active'] as bool,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    } on TypeError {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    _visibleApp = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final store = StoreScope.of(context);
    final visible = ModalRoute.isCurrentOf(context) != false;
    if (visible != _visibleRoute) {
      _visibleRoute = visible;
      if (!visible) ++_interactionRevision;
    }
    _groupAtOpen ??= store.settings.group;
    _refresh();
  }

  @override
  void didUpdateWidget(_Control oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.slot?.number != widget.slot?.number ||
        oldWidget.date != widget.date ||
        !listEquals(oldWidget.slot?.entries, widget.slot?.entries)) {
      ++_interactionRevision;
      _refresh(force: true);
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final visible = state == AppLifecycleState.resumed;
    if (_visibleApp == visible) return;
    setState(() {
      _visibleApp = visible;
      if (!visible) ++_interactionRevision;
      _refresh(force: true);
    });
  }

  void _reschedule() {
    _timer?.cancel();
    if (!_mobile || !_visible) return;
    if (_settings) {
      // Retry an unavailable bridge; the OS/user may also stop a session
      // outside Journal. Do not poll an idle, known-good settings surface.
      if (_status == null || _status?.active == true) {
        _timer = Timer(
          _status == null
              ? const Duration(seconds: 5)
              : const Duration(minutes: 1),
          _reevaluate,
        );
      }
      return;
    }
    final store = _store, date = widget.date!, now = _now;
    if (_groupAtOpen != store.settings.group) return;
    // Re-sample the device clock even when no pair is presently active.
    // Fresh-cache arrivals before a pair and manual wall-clock corrections
    // must not lose the exact bell boundary behind a stale timer identity.
    final verified = store.cachedSchedule(store.settings.group, date);
    final bell = store.bellFor(date, widget.slot!.number);
    final boundaries = <DateTime>[
      now.add(nextDeviceMinuteTick(now)),
      if (verified != null) verified.fetchedAt.add(const Duration(minutes: 20)),
      if (bell != null && bell.valid) ...[
        minskInstant(date, bell.start),
        minskInstant(date, bell.end),
        if (bell.hasBreak) ...[
          minskInstant(date, bell.breakStart!),
          minskInstant(date, bell.breakEnd!),
        ],
      ],
    ].where((t) => t.isAfter(now)).toList()..sort();
    _timer = Timer(boundaries.first.difference(now), _reevaluate);
  }

  void _reevaluate() {
    if (mounted) setState(_refresh);
  }

  void _refresh({bool force = false}) {
    final effective = _settings ? null : _window();
    final identity = (
      _mobile,
      _visible,
      _settings,
      effective,
      _store.widgetEpoch,
    );
    final changed = identity != _identity;
    if (!changed && !force) {
      _reschedule();
      final age = _lastStatusRead == null
          ? null
          : _now.difference(_lastStatusRead!);
      final interval = _status == null
          ? const Duration(seconds: 5)
          : const Duration(minutes: 1);
      if (_readingStatus || (age != null && !age.isNegative && age < interval))
        return;
    }
    _identity = identity;
    final revision = ++_revision;
    if (changed) _status = null;
    _readingStatus = false;
    _reschedule();
    if (!_mobile || !_visible || (!_settings && effective == null)) return;
    _readingStatus = true;
    _lastStatusRead = _now;
    _read().then((value) {
      if (!mounted || revision != _revision) return;
      setState(() {
        _readingStatus = false;
        _status = value;
      });
      _reschedule();
    });
  }

  Future<void> _act() async {
    final status = _status;
    if (!_visible ||
        ModalRoute.of(context)?.isCurrent == false ||
        _busy ||
        status == null ||
        (!status.supported && !status.active))
      return;
    final stop = status.active;
    final window = stop ? null : _window();
    final prepare = StoreScope.prepareTrackingOf(context);
    if (!stop && (window == null || _settings || prepare == null)) {
      _reevaluate();
      return;
    }
    final interaction = _interactionRevision;
    bool mayAct() =>
        mounted &&
        _visible &&
        interaction == _interactionRevision &&
        ModalRoute.of(context)?.isCurrent != false;
    setState(() => _busy = true);
    var ok = false;
    try {
      final current = await _read();
      if (!mayAct()) return;
      if (stop && current?.active == true) {
        ok =
            await _boundedReply(
              WidgetSync.channel.invokeMethod<Object?>('stopTracking'),
            ) ==
            true;
      } else if (stop && current?.active == false) {
        ok = true;
      } else if (!stop && current?.supported == true && _window() == window) {
        if (current!.active) {
          ok = true;
        } else if (await _boundedReply(prepare!()) == true &&
            mayAct() &&
            _window() == window) {
          // Use only an ACK for the current projection, then revalidate the
          // visible sheet, epoch and exact half of this lesson after the await.
          ok =
              await _boundedReply(
                WidgetSync.channel.invokeMethod<Object?>('trackNow', {
                  'epoch': window!.epoch,
                  'number': window.number,
                  'startMs': window.startMs,
                  'endMs': window.endMs,
                  'segmentEndMs': window.segmentEndMs,
                }),
              ) ==
              true;
        }
      }
    } on MissingPluginException {
      ok = false;
    } on PlatformException {
      ok = false;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _refresh(force: true);
        });
      }
    }
    if (mayAct() && !ok) {
      showNote(
        ScaffoldMessenger.of(context),
        stop
            ? 'Не удалось остановить отслеживание'
            : 'Сейчас отслеживание недоступно',
      );
    }
  }

  @override
  void dispose() {
    ++_revision;
    for (final cancel in _cancelReplies.toList()) {
      cancel();
    }
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = _status;
    if (!_visible ||
        state == null ||
        (!state.supported && !state.active) ||
        (_settings && !state.active) ||
        (!state.active && StoreScope.prepareTrackingOf(context) == null) ||
        (!_settings && _window() == null))
      return const SizedBox.shrink();
    final button = TextButton.icon(
      key: ValueKey(
        state.active ? 'widget-stop-tracking' : 'widget-start-tracking',
      ),
      onPressed: _busy ? null : _act,
      icon: Icon(
        state.active ? Icons.stop_circle_outlined : Icons.timelapse_rounded,
      ),
      label: Text(
        state.active ? 'Остановить отслеживание' : 'Отслеживать пару',
      ),
    );
    // Only the visible control animates; permission/validity still removes it
    // synchronously and never leaves an outgoing opt-in target.
    final animatedButton = MotionChange(
      value: state.active,
      role: MotionRole.action,
      child: button,
    );
    if (!_settings)
      return Align(
        alignment: AlignmentDirectional.centerStart,
        child: animatedButton,
      );
    return Padding(
      padding: const JournalInsets.symmetric(horizontal: 16, vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Отслеживание пары включено',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          animatedButton,
        ],
      ),
    );
  }
}
