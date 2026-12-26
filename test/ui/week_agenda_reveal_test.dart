import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/schedule/week_agenda_reveal.dart';
import 'package:material_ui/material_ui.dart';

const section = ValueKey('day'), action = ValueKey('lesson-action');

class _Probe extends StatefulWidget {
  const _Probe(this.onInit, this.onDispose, this.child);
  final VoidCallback onInit, onDispose;
  final Widget child;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.onInit();
  }

  @override
  void dispose() {
    widget.onDispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

Widget screen(
  bool expanded,
  Widget child, {
  bool reduced = false,
  bool active = true,
  bool tick = true,
}) => MaterialApp(
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduced),
    child: TabWorkMode(
      active: active,
      child: TickerMode(
        enabled: tick,
        child: Scaffold(
          body: Column(
            children: [
              WeekAgendaReveal(key: section, expanded: expanded, child: child),
            ],
          ),
        ),
      ),
    ),
  ),
);
void main() {
  testWidgets(
    'collapsed lessons never mount; exiting input and accessibility stop immediately',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        final focus = FocusNode();
        addTearDown(focus.dispose);
        var mounted = 0, disposed = 0, taps = 0;
        final lesson = _Probe(
          () {
            mounted++;
          },
          () {
            disposed++;
          },
          SizedBox(
            height: 100,
            width: 220,
            child: TextButton(
              key: action,
              focusNode: focus,
              onPressed: () {
                taps++;
              },
              child: const Text('Открыть пару'),
            ),
          ),
        );
        await t.pumpWidget(screen(false, lesson));
        expect(mounted, 0);
        expect(t.hasRunningAnimations, isFalse);
        await t.pumpWidget(screen(true, lesson));
        expect(mounted, 1);
        expect(find.semantics.byLabel('Открыть пару'), findsNothing);
        await t.pumpAndSettle();
        expect(find.semantics.byLabel('Открыть пару'), findsOneWidget);
        final at = t.getCenter(find.byKey(action));
        await t.tapAt(at);
        await t.pumpAndSettle();
        expect(taps, 1);
        focus.requestFocus();
        await t.pump();
        expect(focus.hasFocus, isTrue);
        await t.pumpWidget(screen(false, lesson));
        expect(find.semantics.byLabel('Открыть пару'), findsNothing);
        expect(focus.canRequestFocus, isFalse);
        await t.tapAt(at);
        expect(taps, 1);
        await t.pump(const Duration(milliseconds: 48));
        expect(t.getSize(find.byKey(section)).height, inExclusiveRange(0, 100));
        expect(disposed, 0);
        await t.pumpAndSettle();
        expect(disposed, 1);
        expect(find.byKey(action), findsNothing);
        await t.pumpWidget(screen(false, lesson));
        expect(mounted, 1);
        expect(t.hasRunningAnimations, isFalse);
      } finally {
        semantics.dispose();
      }
    },
  );
  testWidgets(
    'rapid reversals preserve the live height and instance; no replay on refresh',
    (t) async {
      var count = 0;
      final lesson = _Probe(
        () {
          count++;
        },
        () {},
        const SizedBox(height: 160),
      );
      double height() => t.getSize(find.byKey(section)).height;
      await t.pumpWidget(screen(false, lesson));
      await t.pumpWidget(screen(true, lesson));
      await t.pump(const Duration(milliseconds: 82));
      final a = height();
      expect(a, inExclusiveRange(0, 160));
      await t.pumpWidget(screen(false, lesson));
      expect(height(), closeTo(a, .001));
      // A genuine reversal first brakes the existing velocity. It is not a
      // new zero-velocity curve; as long as it stays within the end stops,
      // it can move a little further before returning.
      await t.pump(const Duration(milliseconds: 4));
      expect(height(), greaterThan(a));
      await t.pump(const Duration(milliseconds: 88));
      final b = height();
      expect(b, inExclusiveRange(0, a));
      await t.pumpWidget(screen(true, lesson));
      expect(height(), closeTo(b, .001));
      await t.pump(const Duration(milliseconds: 4));
      expect(height(), lessThan(b));
      for (var i = 0; i < 24; i++) {
        await t.pump(const Duration(milliseconds: 24));
        expect(height(), inInclusiveRange(0, 160));
      }
      expect(height(), 160);
      expect(count, 1);
      await t.pumpWidget(screen(true, lesson));
      expect(height(), 160);
      expect(t.hasRunningAnimations, isFalse);
    },
  );
  testWidgets('a tall lesson stays readable during the first four frames', (
    t,
  ) async {
    const lesson = SizedBox(height: 200, width: 120);
    double height() => t.getSize(find.byKey(section)).height;
    await t.pumpWidget(screen(true, lesson));
    await t.pumpWidget(screen(false, lesson));
    await t.pump(const Duration(milliseconds: 17));
    expect(height(), inExclusiveRange(170, 200));
    await t.pump(const Duration(milliseconds: 50));
    expect(height(), inInclusiveRange(72, 128));
    await t.pump(const Duration(milliseconds: 83));
    expect(height(), inExclusiveRange(6, 48));
    await t.pumpAndSettle();
    expect(height(), 0);
  });
  testWidgets('only exposed controls can be tapped during the opening flight', (
    t,
  ) async {
    var first = 0, last = 0;
    const a = ValueKey('leading'), b = ValueKey('trailing');
    Widget actionRow(Key key, VoidCallback run) => SizedBox(
      key: key,
      width: 120,
      height: 100,
      child: TextButton(onPressed: run, child: const Text('Выбрать')),
    );
    final lesson = Column(
      mainAxisSize: MainAxisSize.min,
      children: [actionRow(a, () => first++), actionRow(b, () => last++)],
    );
    await t.pumpWidget(screen(false, lesson));
    await t.pumpWidget(screen(true, lesson));
    await t.pump(const Duration(milliseconds: 68));
    final height = t.getSize(find.byKey(section)).height;
    expect(height, inExclusiveRange(88, 140));
    await t.tapAt(t.getCenter(find.byKey(a)));
    await t.tapAt(t.getCenter(find.byKey(b)));
    expect(first, 1);
    expect(last, 0);
    await t.pumpWidget(screen(false, lesson));
    await t.tapAt(t.getCenter(find.byKey(a)));
    expect(first, 1);
    await t.pumpAndSettle();
  });
  testWidgets(
    'the same timeline geometry at 60 and 120 Hz, without layout overshoot',
    (t) async {
      const lesson = SizedBox(height: 180, width: 120);
      Future<List<double>> sample(int rate) async {
        await t.pumpWidget(const SizedBox());
        await t.pumpWidget(screen(false, lesson));
        await t.pumpWidget(screen(true, lesson));
        final samples = <double>[];
        var previous = 0.0, stamp = 0;
        for (var i = 1; i <= rate ~/ 2; i++) {
          final next = (1000000 * i / rate).round();
          await t.pump(Duration(microseconds: next - stamp));
          stamp = next;
          final value = t.getSize(find.byKey(section)).height;
          expect(value, inInclusiveRange(previous, 180));
          previous = value;
          if (i % (rate ~/ 10) == 0) samples.add(value);
        }
        expect(previous, 180);
        expect(t.hasRunningAnimations, isFalse);
        return samples;
      }

      final slowDisplay = await sample(60);
      final fastDisplay = await sample(120);
      expect(fastDisplay.length, slowDisplay.length);
      for (var i = 0; i < slowDisplay.length; i++) {
        expect(fastDisplay[i], closeTo(slowDisplay[i], .001));
      }
    },
  );

  testWidgets(
    'initially open, hidden tabs and reduced motion settle without a controller tick',
    (t) async {
      const lesson = SizedBox(key: action, height: 100);
      double height() => t.getSize(find.byKey(section)).height;
      await t.pumpWidget(screen(true, lesson));
      expect(height(), 100);
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(screen(false, lesson));
      await t.pump(const Duration(milliseconds: 32));
      await t.pumpWidget(screen(false, lesson, reduced: true));
      expect(height(), 0);
      expect(find.byKey(action), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(screen(true, lesson, reduced: true));
      expect(height(), 100);
      await t.pumpWidget(screen(false, lesson, tick: false));
      expect(height(), 0);
      await t.pumpWidget(screen(true, lesson, active: false));
      expect(height(), 100);
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(screen(true, lesson));
      Motion.level = 2;
      addTearDown(() => Motion.level = 0);
      await t.pumpWidget(screen(false, lesson));
      expect(height(), 0);
      expect(t.hasRunningAnimations, isFalse);
    },
  );
}
