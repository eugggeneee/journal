import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/home/home_fold.dart';
import 'package:journal/ui/home/schedule_status.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/shapes.dart';
import 'package:journal/ui/kit/foundation/journal_depth.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:material_ui/material_ui.dart';

const _tone = Tone(Colors.indigo, Colors.white);
const _entry = [LessonEntry(subject: 'Право', room: '', teacher: '')];
const _slots = [
  LessonSlot(number: 1, entries: _entry),
  LessonSlot(number: 2, entries: _entry),
  LessonSlot(number: 3, entries: _entry),
];
const _bells = BellProfile(
  slots: {
    1: BellSlot(start: 500, end: 580),
    2: BellSlot(start: 590, end: 670),
    3: BellSlot(start: 680, end: 760),
  },
);

void _report(String message) {
  if (const bool.fromEnvironment('JOURNAL_MOTION_EVIDENCE')) {
    debugPrint(message);
  }
}

void main() {
  for (final hz in [60, 120]) {
    final frame = Duration(microseconds: (1000000 / hz).round());
    testWidgets('Home status: morph, third destination and snap at ${hz}Hz', (
      t,
    ) async {
      final status = ValueNotifier<DayStatus>(DayStatus.offline);
      final reduce = ValueNotifier(false);
      await t.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (context, off, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: off),
              child: ValueListenableBuilder<DayStatus>(
                valueListenable: status,
                builder: (_, state, _) => Center(
                  child: HomeScheduleStatus(
                    state: DayState(state),
                    title: 'Расписание',
                    ink: Colors.black,
                    secondaryInk: Colors.black,
                    markTone: _tone,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      const box = Rect.fromLTWH(0, 0, 44, 44);
      final statusFinder = find.byType(HomeScheduleStatus);
      final badge = find.descendant(
        of: statusFinder,
        matching: find.byWidgetPredicate(
          (w) => w is Container && w.decoration is ShapeDecoration,
        ),
      );
      List<bool> ink(ShapeBorder shape) {
        final p = shape.getOuterPath(box);
        return [
          for (var y = .5; y < 44; y++)
            for (var x = .5; x < 44; x++) p.contains(Offset(x, y)),
        ];
      }

      List<bool> current() => ink(
        (t.widget<Container>(badge).decoration! as ShapeDecoration).shape,
      );
      final origin = t.getRect(badge);
      final title = t.getRect(find.text('Расписание'));
      final source = current();
      final errors = ink(expressiveShape(JournalShape.burst));
      expect(source, ink(expressiveShape(JournalShape.squircle)));
      status.value = DayStatus.error;
      await t.pump();
      expect(
        current(),
        source,
        reason: 'Target semantics are immediate; contour must not cut.',
      );
      final differentFrames = <String>{};
      var prior = source, biggestChange = 0;
      for (var i = 0; i < hz ~/ 8; i++) {
        await t.pump(frame);
        final sample = current();
        differentFrames.add(
          String.fromCharCodes(sample.map((bit) => bit ? 49 : 48)),
        );
        var delta = 0;
        for (var j = 0; j < prior.length; j++) {
          if (prior[j] != sample[j]) delta++;
        }
        biggestChange = math.max(biggestChange, delta);
        prior = sample;
        expect(t.getRect(badge), origin);
        expect(t.getRect(find.text('Расписание')), title);
      }
      final jump = List.generate(
        prior.length,
        (i) => errors[i] != source[i],
      ).where((p) => p).length;
      expect(biggestChange, lessThan(jump * .7));
      expect(differentFrames.length, greaterThan(3));
      final live = current();
      status.value = DayStatus.notPublished;
      await t.pump();
      expect(
        current(),
        live,
        reason: 'A third status cannot replace the visible contour.',
      );
      await t.pump(frame);
      reduce.value = true;
      await t.pump();
      expect(current(), ink(expressiveShape(JournalShape.softCookie)));
      expect(t.hasRunningAnimations, isFalse);
      _report(
        'HOME ${hz}Hz; mark: ${differentFrames.length} subshapes, max $biggestChange/$jump silhouette cells, footprint $origin unchanged.',
      );
      await t.pumpWidget(const SizedBox.shrink());
      reduce.dispose();
      status.dispose();
    });

    testWidgets('Fold contour breathes without moving its content at ${hz}Hz', (
      t,
    ) async {
      final folded = ValueNotifier(false);
      final reduce = ValueNotifier(false);
      await t.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: reduce,
            builder: (_, off, _) => MotionPolicy(
              level: off ? 2 : 0,
              child: ValueListenableBuilder<bool>(
                valueListenable: folded,
                builder: (_, small, _) => Align(
                  alignment: Alignment.topCenter,
                  child: HomeFold(
                    folded: small,
                    builder: (open) => HeroSurface(
                      expansion: open,
                      tone: _tone,
                      child: const Text('Алгебра'),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final hero = find.byType(FocalSurface);
      Radius radius() => t.widget<FocalSurface>(hero).borderRadius.bottomRight;
      final title = t.getRect(find.text('Алгебра'));
      expect(radius().x, radius().y);
      folded.value = true;
      await t.pump();
      var peak = 0.0;
      for (var i = 0; i < hz ~/ 9; i++) {
        await t.pump(frame);
        final r = radius();
        peak = math.max(peak, r.x - r.y);
        expect(t.getRect(find.text('Алгебра')), title);
      }
      expect(peak, inInclusiveRange(8.5, 10.001));
      final old = radius();
      folded.value = false;
      await t.pump();
      expect(radius(), old);
      await t.pump(frame);
      reduce.value = true;
      await t.pump();
      expect(radius(), const Radius.circular(JournalLayout.heroRadius));
      expect(t.hasRunningAnimations, isFalse);
      _report(
        'HOME ${hz}Hz; fold contour: ${peak.toStringAsFixed(2)} dp max eccentricity. Stationary title $title.',
      );
      await t.pumpWidget(const SizedBox.shrink());
      folded.dispose();
      reduce.dispose();
    });

    testWidgets(
      'DayBar compresses active paint, yields at the neighbour, preserves targets at ${hz}Hz',
      (t) async {
        final minute = ValueNotifier(490);
        final reduce = ValueNotifier(false);
        await t.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ValueListenableBuilder<bool>(
                valueListenable: reduce,
                builder: (_, off, _) => MotionPolicy(
                  level: off ? 2 : 0,
                  child: ValueListenableBuilder<int>(
                    valueListenable: minute,
                    builder: (_, n, _) => SizedBox(
                      width: 350,
                      child: DayBar(
                        slots: _slots,
                        profile: _bells,
                        minute: n,
                        fg: Colors.white,
                        bg: Colors.indigo,
                        onOpen: (_) {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        (double, double) paintOf(int index) {
          final tile = find.byKey(
            ValueKey('home-day-visual-home-day-node-$index'),
          );
          final f = find
              .descendant(of: tile, matching: find.byType(CustomPaint))
              .first;
          final canvas = TestRecordingCanvas();
          t.widget<CustomPaint>(f).painter!.paint(canvas, t.getSize(f));
          final strokes = canvas.invocations
              .map((r) => r.invocation)
              .where((i) => i.memberName == #drawRRect)
              .toList();
          final base = strokes.first.positionalArguments.first as RRect;
          final ring = strokes
              .where(
                (i) =>
                    (i.positionalArguments.last as Paint).style ==
                    PaintingStyle.stroke,
              )
              .firstOrNull;
          final focus = ring == null
              ? 0.0
              : (ring.positionalArguments.last as Paint).color.a / .82;
          return (base.height, 28 + 5 * focus);
        }

        minute.value = 510;
        await t.pump();
        var compression = 0.0, shoulder = 0.0;
        for (var i = 0; i < hz ~/ 8; i++) {
          await t.pump(frame);
          final (a, idealA) = paintOf(1);
          final (b, idealB) = paintOf(2);
          compression = math.max(compression, idealA - a);
          shoulder = math.max(shoulder, b - idealB);
          for (final idx in [1, 2]) {
            final tile = find.byKey(ValueKey('home-day-node-$idx'));
            final tap = find.descendant(
              of: tile,
              matching: find.byType(InkWell),
            );
            final hit = t.getRect(tap);
            expect(hit.height, 48);
            expect(t.getRect(tile), hit);
            expect(
              t.getCenter(find.text('$idx')).dy,
              closeTo(hit.center.dy, .01),
            );
          }
        }
        expect(compression, inInclusiveRange(1.0, 3.41));
        expect(shoulder, greaterThan(.2));
        final presented = paintOf(1).$1;
        minute.value = 490;
        await t.pump();
        expect(paintOf(1).$1, closeTo(presented, .005));
        await t.pump(frame);
        reduce.value = true;
        await t.pump();
        expect(paintOf(1).$1, 28.0);
        expect(paintOf(2).$1, 28.0);
        expect(t.hasRunningAnimations, isFalse);
        _report(
          'HOME ${hz}Hz; DayBar: target -${compression.toStringAsFixed(2)}, donor +${shoulder.toStringAsFixed(2)} dp; 48 dp targets and numeral axes unchanged.',
        );
        await t.pumpWidget(const SizedBox.shrink());
        minute.dispose();
        reduce.dispose();
      },
    );
  }
}
