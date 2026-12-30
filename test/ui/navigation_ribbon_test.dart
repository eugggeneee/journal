import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/navigation_ink.dart';
import 'package:journal/ui/kit/animation/tab_journey.dart';
import 'package:material_ui/material_ui.dart';

class _Bar {
  final key = GlobalKey();
  int builds = 0;
  Widget mount(
    int index, {
    bool reduced = false,
    TextDirection direction = TextDirection.ltr,
  }) => MaterialApp(
    home: Center(
      child: Directionality(
        textDirection: direction,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: RepaintBoundary(
            key: key,
            child: SizedBox(
              width: 320,
              height: 64,
              child: NavigationInk(
                index: index,
                count: 4,
                enabled: true,
                bar: (first, last, customInk) {
                  builds++;
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceAround,
                    children: [
                      SizedBox.square(key: first, dimension: 24),
                      const SizedBox.square(dimension: 24),
                      const SizedBox.square(dimension: 24),
                      SizedBox.square(key: last, dimension: 24),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    ),
  );

  Future<List<int>?> pixels(WidgetTester t) => t.runAsync(() async {
    final boundary =
        key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage();
    try {
      return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
          .buffer
          .asUint8List();
    } finally {
      image.dispose();
    }
  });
}

void main() {
  testWidgets('Пружина сохраняет скорость и общую фазу на 8, 80 и 280 мс', (
    t,
  ) async {
    for (final ms in [8, 80, 280]) {
      final drive = TabDrive(t, 0);
      drive.select(3, animate: true, calm: false);
      await t.pump();
      await t.pump(Duration(milliseconds: ms));
      final x = drive.value, v = drive.velocity, weight = drive.selection(3);
      expect(v.abs(), greaterThan(.01));
      expect(drive.selection(1), 0);
      expect(drive.selection(2), 0);
      drive.select(0, animate: true, calm: false);
      expect(drive.value, closeTo(x, .000001));
      expect(drive.velocity, closeTo(v, .000001));
      expect(drive.selection(3), weight);
      var p = 0.0;
      await t.pump();
      for (int frame = 0; frame < 120; frame++) {
        await t.pump(const Duration(microseconds: 8333));
        expect(drive.phase, inInclusiveRange(p, 1.0));
        p = drive.phase;
        expect(drive.selection(3) + drive.selection(0), closeTo(1, .000001));
      }
      expect(drive.value, 0);
      expect(drive.isAnimating, isFalse);
      drive.dispose();
    }
  });

  testWidgets(
    'One paint clock carries a rapid change without rebuilding the bar',
    (t) async {
      final bar = _Bar();
      final mount = bar.mount;
      await t.pumpWidget(mount(0));
      await t.pumpAndSettle();
      await t.pumpWidget(mount(3));
      await t.pumpWidget(mount(0));
      expect(t.hasRunningAnimations, isFalse);
      for (final i in [2, 1, 3, 0]) {
        final previous = bar.builds;
        await t.pumpWidget(mount(i));
        await t.pump(const Duration(milliseconds: 60));
        expect(t.binding.transientCallbackCount, 1);
        expect(bar.builds, previous + 1);
      }
      await t.pumpWidget(mount(0, reduced: true));
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(mount(0));
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(mount(3));
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.hasRunningAnimations, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'The active capsule keeps its geometry on hold, cancel, re-grab and reduction',
    (t) async {
      final bar = _Bar();
      await t.pumpWidget(bar.mount(0));
      await t.pumpAndSettle();
      final center = t.getCenter(find.byKey(bar.key)) - const Offset(120, 0);
      int width(List<int> frame, int y) {
        var n = 0;
        for (var x = 0; x < 320; x++) {
          if (frame[4 * (320 * y + x) + 3] > 127) n++;
        }
        return n;
      }

      final rest = (await bar.pixels(t))!;
      expect(width(rest, 32), 60);
      final first = await t.startGesture(center);
      await t.pump();
      await t.pump(const Duration(milliseconds: 110));
      final held = (await bar.pixels(t))!;
      expect(width(held, 32), 60);
      expect(width(held, 17), width(rest, 17));
      await first.cancel();
      await t.pump();
      expect(await bar.pixels(t), held);
      await t.pump(const Duration(milliseconds: 48));
      final returning = (await bar.pixels(t))!;
      final second = await t.startGesture(center);
      await t.pump();
      expect(await bar.pixels(t), returning);
      await t.pump(const Duration(milliseconds: 35));
      await t.pumpWidget(bar.mount(0, reduced: true));
      await second.up();
      await t.pumpWidget(bar.mount(0));
      expect(await bar.pixels(t), rest);
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  for (final hz in [60, 120]) {
    for (final direction in TextDirection.values) {
      testWidgets(
        'Постоянная капсула при дальнем переходе и развороте, $hz Гц $direction',
        (t) async {
          final bar = _Bar();
          final step = Duration(microseconds: (1000000 / hz).round());
          Widget mount(int index) => bar.mount(index, direction: direction);
          Future<List<int>?> pixels() => bar.pixels(t);
          await t.pumpWidget(mount(0));
          await t.pumpWidget(mount(3));
          var crossed = false;
          for (var i = 1; i <= hz ~/ 3; i++) {
            await t.pump(step);
            final frame = (await pixels())!;
            int alpha(int x, int y) => frame[4 * (320 * y + x) + 3];
            final line = [
              for (int x = 0; x < 320; x++)
                if (alpha(x, 32) > 127) x,
            ];
            expect(line.length, inInclusiveRange(59, 61));
            expect(line.last - line.first + 1, line.length);
            final center = (line.first + line.last) ~/ 2;
            final column = [
              for (int y = 0; y < 64; y++)
                if (alpha(center, y) > 127) y,
            ];
            expect(column, List.generate(32, (i) => 16 + i));
            for (final y in [17, 46]) {
              expect(
                [
                  for (int x = 0; x < 320; x++)
                    if (alpha(x, y) > 127) x,
                ].length,
                inInclusiveRange(39, 43),
              );
            }
            if (center > 100 && center < 220) crossed = true;
            if (i == hz ~/ 12) {
              await t.pumpWidget(mount(0));
              expect(
                await pixels(),
                frame,
                reason: 'Смена цели в том же кадре',
              );
            }
          }
          expect(crossed, isTrue);
          await t.pumpAndSettle();
          expect(t.hasRunningAnimations, isFalse);
        },
      );
    }
  }
}
