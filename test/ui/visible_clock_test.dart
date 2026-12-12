import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/kit/animation/visible_clock.dart';
import 'package:material_ui/material_ui.dart';

class _ClockLog {
  final wakes = <(DateTime, bool)>[];
  DateTime now = DateTime(2026, 12, 11, 23, 58);
  int builds = 0;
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
  DateTime visibleClockNow() => widget.log.now;

  @override
  Duration? nextClockTick(DateTime now) =>
      widget.periodVisible ? const Duration(seconds: 1) : null;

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
      expect(b.wakes, isEmpty);
      update(() => selected = 0);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(b.wakes, isEmpty);
      expect(a.wakes, hasLength(3));

      update(() => selected = 1);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 45));
      expect(b.wakes, isEmpty);
      b.now = DateTime(2026, 12, 12, 0, 3);
      final incoming = find.byKey(const ValueKey('tab-1')).hitTestable();
      // Время меняется в движении, но входящая вкладка ещё не получает
      // ввод и её таймер не работает — даже непосредственно перед финишем.
      await tester.pump(Motion.dayPage - const Duration(milliseconds: 46));
      expect(b.wakes, isEmpty);
      expect(incoming, findsNothing);
      final center = tester.getCenter(find.byType(TabSwitcher));
      await tester.tapAt(center);
      expect(tapTimes, isEmpty);
      expect(a.wakes, hasLength(3));

      // Первый кадр после срока перелистывания одновременно включает ввод
      // и считывает свежую дату. Один запоздалый тик не считается успехом.
      await tester.pump(const Duration(milliseconds: 2));
      expect(incoming, findsOneWidget);
      expect(b.wakes, [(b.now, false)]);
      await tester.tapAt(center);
      expect(tapTimes, [b.now]);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 1));
      expect(a.wakes, hasLength(3));
      expect(b.wakes, hasLength(2));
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

  tearDown(() => Motion.level = 0);
}
