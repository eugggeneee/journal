import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/kit/animation/visible_clock.dart';
import 'package:material_ui/material_ui.dart';

class _ClockLog {
  final wakes = <(DateTime, bool)>[];
  DateTime now = DateTime(2026, 12, 11, 23, 58);
  int builds = 0;
  DateTime Function()? sample;
}

class _ClockProbe extends StatefulWidget {
  const _ClockProbe(this.log, {this.periodVisible = true});
  final _ClockLog log;
  final bool periodVisible;

  @override
  State<_ClockProbe> createState() => _ClockProbeState();
}

class _ClockProbeState extends State<_ClockProbe>
    with VisibleClock<_ClockProbe> {
  @override
  DateTime visibleClockNow() => widget.log.sample?.call() ?? widget.log.now;

  @override
  Duration? nextClockTick(DateTime now) {
    if (!widget.periodVisible) return null;
    return widget.log.sample == null
        ? const Duration(seconds: 1)
        : nextDeviceMinuteTick(now);
  }

  @override
  void onVisibleClock(DateTime now, {required bool resumed}) {
    setState(() => widget.log.wakes.add((now, resumed)));
  }

  @override
  Widget build(BuildContext context) {
    widget.log.builds++;
    return const ColoredBox(color: Color(0xff171723));
  }
}

void main() {
  testWidgets('На границе суток таймер использует тот же отсчёт, что и экран', (
    t,
  ) async {
    final log = _ClockLog();
    const step = Duration(microseconds: 1);
    final midnight = DateTime.utc(2026, 12, 12, 21);
    final samples = [
      midnight.subtract(step * 2),
      midnight.subtract(step),
      midnight,
    ];
    // Часы переходят через полночь ровно между показом и расчётом
    // следующего интервала. Повторное чтение сдвинуло бы его на 5 секунд.
    log.sample = () => samples.isEmpty ? midnight : samples.removeAt(0);
    await t.pumpWidget(MaterialApp(home: _ClockProbe(log)));
    await t.pump(step * 2);
    expect(log.wakes.last, (midnight.subtract(step), false));
    await t.pump(step);
    expect(log.wakes.last, (midnight, false));
    expect(studyDay(log.wakes.last.$1), DateTime(2026, 12, 13));
    final reset = midnight.subtract(const Duration(hours: 9));
    log.sample = () => reset;
    await t.pump(const Duration(seconds: 5));
    expect(log.wakes.last, (reset, false));
    expect(studyDay(log.wakes.last.$1), DateTime(2026, 12, 12));
  });

  testWidgets(
    'на первом интерактивном кадре время свежее, скрытые вкладки не просыпаются',
    (tester) async {
      final a = _ClockLog();
      final b = _ClockLog();
      final c = _ClockLog();
      final tapTimes = <DateTime?>[];
      final tabs = [
        _ClockProbe(a),
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => tapTimes.add(b.wakes.lastOrNull?.$1),
          child: _ClockProbe(b),
        ),
        _ClockProbe(c),
      ];
      late StateSetter update;
      var selected = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return TabSwitcher(index: selected, children: tabs);
            },
          ),
        ),
      );
      expect(a.wakes, [(a.now, false)]);
      expect(b.wakes, isEmpty);
      expect(c.wakes, isEmpty);
      final cBuilds = c.builds;
      await tester.pump(const Duration(seconds: 1));
      expect(a.wakes, hasLength(2));

      update(() => selected = 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(a.wakes, hasLength(2));
      expect(b.wakes, [(b.now, false)]);
      update(() => selected = 0);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(b.wakes, hasLength(1));
      expect(a.wakes, hasLength(3));

      b.now = DateTime(2026, 12, 12, 0, 3);
      update(() => selected = 1);
      await tester.pump();
      // The destination accepts input and samples the current time on
      // the very first frame, before the capsule has advanced one pixel.
      expect(find.byKey(const ValueKey('tab-1')).hitTestable(), findsOneWidget);
      expect(b.wakes.last, (b.now, false));
      expect(b.wakes, hasLength(2));
      final center = tester.getCenter(find.byType(TabSwitcher));
      await tester.tapAt(center);
      expect(tapTimes, [b.now]);
      await tester.pump(Motion.dayPage);
      expect(b.wakes, hasLength(2));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 1000) - Motion.dayPage);
      expect(a.wakes, hasLength(3));
      expect(b.wakes, hasLength(3));
      expect(c.wakes, isEmpty);
      expect(c.builds, cBuilds);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'после фона новая дата подхватывается до первого тика, даже без анимаций',
    (tester) async {
      final log = _ClockLog();
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(disableAnimations: true),
            child: TabSwitcher(index: 0, children: [_ClockProbe(log)]),
          ),
        ),
      );
      expect(log.wakes, [(log.now, false)]);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      log.now = DateTime(2026, 12, 12, 0, 12);
      await tester.pump(const Duration(minutes: 5));
      expect(log.wakes, hasLength(1));

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(log.wakes, hasLength(2));
      expect(log.wakes.last, (log.now, true));
      await tester.pump(const Duration(seconds: 1));
      expect(log.wakes, hasLength(3));
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'период без живого времени не держит таймер, смена периода сразу обновляет часы',
    (tester) async {
      final log = _ClockLog();
      var periodVisible = false;
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: StatefulBuilder(
            builder: (_, setState) {
              update = setState;
              return _ClockProbe(log, periodVisible: periodVisible);
            },
          ),
        ),
      );
      await tester.pump(const Duration(minutes: 2));
      expect(log.wakes, hasLength(1));
      log.now = DateTime(2026, 12, 12, 0, 10);
      update(() => periodVisible = true);
      await tester.pump();
      expect(log.wakes.last, (log.now, false));
      await tester.pump(const Duration(seconds: 1));
      expect(log.wakes, hasLength(3));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'непрозрачный маршрут останавливает скрытые часы, шторка и диалог — нет',
    (tester) async {
      final log = _ClockLog();
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(navigatorKey: navigator, home: _ClockProbe(log)),
      );
      final state = tester.state<_ClockProbeState>(find.byType(_ClockProbe));
      expect(state.visibleClockActive, isTrue);
      expect(log.wakes, [(log.now, false)]);
      final nav = navigator.currentState!;
      nav.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Настройки')),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.visibleClockActive, isFalse);
      final asleep = log.wakes.length;
      log.now = DateTime(2026, 12, 12, 0, 7);
      await tester.pump(const Duration(minutes: 2));
      expect(log.wakes, hasLength(asleep));
      nav.pop();
      await tester.pumpAndSettle();
      expect(state.visibleClockActive, isTrue);
      expect(log.wakes, hasLength(asleep + 1));
      expect(log.wakes.last, (log.now, false));
      await tester.pump(const Duration(seconds: 1));
      expect(log.wakes, hasLength(asleep + 2));

      // A transparent route leaves the study screen visible underneath its
      // scrim. Its real-world clock, unlike decoration, must keep advancing.
      final context = state.context;
      showModalBottomSheet<void>(
        context: context,
        builder: (_) => const SizedBox(height: 100, child: Text('Шторка')),
      );
      await tester.pumpAndSettle();
      expect(state.visibleClockActive, isTrue);
      var before = log.wakes.length;
      await tester.pump(const Duration(seconds: 1));
      expect(log.wakes, hasLength(before + 1));
      nav.pop();
      await tester.pumpAndSettle();
      showDialog<void>(
        context: context,
        builder: (_) => const AlertDialog(content: Text('Диалог')),
      );
      await tester.pumpAndSettle();
      expect(state.visibleClockActive, isTrue);
      before = log.wakes.length;
      await tester.pump(const Duration(seconds: 1));
      expect(log.wakes, hasLength(before + 1));
      nav.pop();
      await tester.pumpAndSettle();
      expect(state.visibleClockActive, isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('disabled TickerMode plus app resume does not create clocks', (
    tester,
  ) async {
    final log = _ClockLog();
    final clock = _ClockProbe(log);
    Widget host(bool enabled) => MaterialApp(
      home: TickerMode(enabled: enabled, child: clock),
    );
    await tester.pumpWidget(host(false));
    final state = tester.state<_ClockProbeState>(find.byType(_ClockProbe));
    expect(state.visibleClockActive, isFalse);
    expect(log.wakes, isEmpty);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(minutes: 1));
    expect(log.wakes, isEmpty);
    log.now = DateTime(2026, 12, 13, 1, 0);
    await tester.pumpWidget(host(true));
    expect(log.wakes, [(log.now, true)]);
    await tester.pump(const Duration(seconds: 1));
    expect(log.wakes, [(log.now, true), (log.now, false)]);
    await tester.pumpWidget(host(false));
    await tester.pump(const Duration(minutes: 2));
    expect(log.wakes, hasLength(2));
    expect(state.visibleClockActive, isFalse);
  });

  tearDown(() => Motion.level = 0);
}
