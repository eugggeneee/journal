import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import 'tab_switcher.dart';

/// Часы видимого раздела живут независимо от настройки анимаций.
/// При уходе таймер отменяется, при возврате время считывается сразу.
mixin VisibleClock<T extends StatefulWidget> on State<T> {
  late final AppLifecycleListener _clockLifecycle;
  Timer? _clockTimer;
  bool _clockForeground = false;
  bool _clockTabVisible = false;
  bool _clockRunning = false;
  bool _clockResumed = false;

  /// Дополнительное ограничение, например соседняя дата внутри пагинации.
  bool get clockContentVisible => true;

  bool get visibleClockActive => _clockRunning;
  DateTime visibleClockNow() => journalNow();

  /// null означает, что для показанного периода таймер не нужен.
  Duration? nextClockTick(DateTime now);

  /// `resumed` отличает возврат из фона от обычного переключения вкладки.
  void onVisibleClock(DateTime now, {required bool resumed});

  @override
  void initState() {
    super.initState();
    final initial = WidgetsBinding.instance.lifecycleState;
    _clockForeground = initial == null || initial == AppLifecycleState.resumed;
    _clockLifecycle = AppLifecycleListener(
      onStateChange: (state) {
        final foreground = state == AppLifecycleState.resumed;
        if (_clockForeground == foreground) return;
        _clockForeground = foreground;
        if (foreground) _clockResumed = true;
        _reconcileClock();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _clockTabVisible = TabWorkMode.activeOf(context);
    _reconcileClock();
  }

  @override
  void didUpdateWidget(covariant T oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reconcileClock(resample: true);
  }

  void _reconcileClock({bool resample = false}) {
    final active = _clockForeground && _clockTabVisible && clockContentVisible;
    if (!active) {
      _clockRunning = false;
      _clockTimer?.cancel();
      _clockTimer = null;
      return;
    }
    final now = visibleClockNow();
    if (resample || !_clockRunning) {
      _clockRunning = true;
      onVisibleClock(now, resumed: _clockResumed);
      _clockResumed = false;
    }
    final interval = nextClockTick(now);
    if (interval == null) {
      _clockTimer?.cancel();
      _clockTimer = null;
    } else {
      _clockTimer ??= Timer(interval, () {
        _clockTimer = null;
        if (!mounted || !_clockRunning) return;
        onVisibleClock(visibleClockNow(), resumed: false);
        _reconcileClock();
      });
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _clockLifecycle.dispose();
    super.dispose();
  }
}
