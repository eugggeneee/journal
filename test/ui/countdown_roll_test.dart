import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart'
    show RenderParagraph, RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/home/countdown_roll.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:material_ui/material_ui.dart';

const txt = ValueKey('counter-value'), frame = ValueKey('counter-frame');
const face = TextStyle(
  fontFamily: 'JournalTimerDigits',
  fontSize: 64,
  height: 1,
  letterSpacing: -1,
  color: Colors.white,
  fontFeatures: [FontFeature.tabularFigures()],
);
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    final f = FontLoader('JournalTimerDigits')
      ..addFont(rootBundle.load('assets/fonts/JournalTimerDigits-Regular.ttf'));
    await f.load();
  });
  Future<void> mount(
    WidgetTester t,
    String value,
    int minutes, {
    bool reduced = false,
    String suffix = '',
    String unit = '',
    bool plain = false,
    double scale = 1,
    bool stableSlot = false,
    double shift = 0,
    TextDirection direction = TextDirection.ltr,
  }) {
    final measure = TextPainter(
      text: const TextSpan(text: '88', style: face),
      textDirection: direction,
      textScaler: TextScaler.linear(scale),
    )..layout();
    final width = measure.width, height = measure.height;
    measure.dispose();
    final clock = plain
        ? Text(value + unit + suffix, key: txt, style: face)
        : CountdownRoll(
            value: value,
            minutes: minutes,
            suffix: suffix,
            unit: unit,
            textKey: txt,
            style: face,
            opticalWidth: stableSlot ? width : null,
            baselineShift: shift,
          );
    return t.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: direction,
          child: MediaQuery(
            data: MediaQueryData(
              disableAnimations: reduced,
              textScaler: TextScaler.linear(scale),
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: RepaintBoundary(
                  key: frame,
                  child: stableSlot
                      ? SizedBox(
                          width: width,
                          height: height,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.bottomStart,
                            child: shift == 0
                                ? clock
                                : Transform.translate(
                                    offset: Offset(0, shift),
                                    child: clock,
                                  ),
                          ),
                        )
                      : clock,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<({int w, int h, Uint8List px})> image(WidgetTester t) async =>
      (await t.runAsync(() async {
        final im = await t
            .renderObject<RenderRepaintBoundary>(find.byKey(frame))
            .toImage(pixelRatio: 1);
        try {
          return (
            w: im.width,
            h: im.height,
            px: (await im.toByteData())!.buffer.asUint8List(),
          );
        } finally {
          im.dispose();
        }
      }))!;
  List<int> area(({int w, int h, Uint8List px}) shot, int l, int r) => [
    for (var y = 0; y < shot.h; y++)
      ...shot.px.sublist(4 * (y * shot.w + l), 4 * (y * shot.w + r)),
  ];
  testWidgets('Капсула получает ширину от того же положения, что и цифры', (
    t,
  ) async {
    Future<void> read(int n, {bool plain = false}) => mount(
      t,
      n > 60 ? '1:01' : '$n',
      n,
      unit: n > 60 ? ' ч:мин' : ' мин',
      suffix: ' до',
      plain: plain,
    );
    await read(61);
    await t.pumpAndSettle();
    for (final n in [60, 9, 10, 9, 61]) {
      final before = t.getSize(find.byKey(frame));
      final old = await image(t);
      await read(n);
      expect(t.getSize(find.byKey(frame)), before);
      expect((await image(t)).px, old.px);
      await t.pump(const Duration(milliseconds: 72));
      final mid = t.getSize(find.byKey(frame));
      await t.pumpAndSettle();
      final end = t.getSize(find.byKey(frame));
      expect((mid.width - before.width) * (mid.width - end.width), lessThan(0));
      final settled = await image(t);
      await read(n, plain: true);
      expect((await image(t)).px, settled.px);
      await read(n);
    }
    await read(60);
    await t.pump(const Duration(milliseconds: 63));
    final reversing = await image(t);
    await read(61);
    expect((await image(t)).px, reversing.px);
    await t.pumpAndSettle();
    await read(10);
    await t.pumpAndSettle();
    for (final n in [9, 61, 60, 9, 10, 61]) {
      final last = await image(t);
      await read(n);
      expect(
        listEquals(last.px, (await image(t)).px),
        true,
        reason: 'в плашке при переходе к $n',
      );
      await t.pump(const Duration(milliseconds: 57));
    }
    await t.pumpAndSettle();
    expect(t.hasRunningAnimations, isFalse);
  });
  for (final hz in [60, 120]) {
    testWidgets('Позиция часа с оптической поправкой Home при $hz Гц', (
      t,
    ) async {
      for (final dir in TextDirection.values) {
        Future<void> read(int n, {bool plain = false}) => mount(
          t,
          n > 60 ? '${n ~/ 60}:${(n % 60).toString().padLeft(2, '0')}' : '$n',
          n,
          stableSlot: true,
          direction: dir,
          plain: plain,
          shift: -8,
          scale: 2,
        );
        await read(61);
        await t.pumpAndSettle();
        final rect = t.getRect(find.byKey(frame));
        for (final n in [60, 61, 60]) {
          final old = await image(t);
          await read(n);
          expect(
            listEquals((await image(t)).px, old.px),
            isTrue,
            reason: 'Смена формата при неизменном времени, $dir, $n',
          );
          expect(t.getRect(find.byKey(frame)), rect);
          await t.pumpAndSettle();
        }
        await read(59);
        await t.pump(Duration(microseconds: (5000000 / hz).round()));
        final pose = await image(t);
        await read(60);
        expect((await image(t)).px, pose.px);
        await t.pumpAndSettle();
        final end = await image(t);
        await read(60, plain: true);
        expect((await image(t)).px, end.px);
        expect(t.hasRunningAnimations, isFalse);
      }
    });
    testWidgets('Смена нескольких разрядов и быстрый перехват при $hz Гц', (
      t,
    ) async {
      final dt = Duration(microseconds: (1000000 / hz).round());
      for (final dir in TextDirection.values) {
        Future<void> show(int n, {bool plain = false}) =>
            mount(t, '$n', n, stableSlot: true, direction: dir, plain: plain);
        await show(40);
        await t.pumpAndSettle();
        final rect = t.getRect(find.byKey(frame));
        for (final n in [39, 40, 39, 11, 10, 9, 10, 9, 8, 7, 0, 1, 0]) {
          final old = await image(t);
          await show(n);
          expect((await image(t)).px, old.px, reason: 'передача в $n · $dir');
          expect(find.bySemanticsLabel('$n'), findsOneWidget);
          for (var i = 0; i < hz ~/ 12; i++) {
            await t.pump(dt);
            final shot = await image(t);
            expect(t.getRect(find.byKey(frame)), rect);
            var peak = 0;
            for (var k = 3; k < shot.px.length; k += 4) {
              if (shot.px[k] > peak) peak = shot.px[k];
            }
            expect(peak, greaterThan(32), reason: '$dir · $n · $i');
          }
        }
        await t.pumpAndSettle();
        final end = await image(t);
        await show(0, plain: true);
        expect((await image(t)).px, end.px);
        expect(t.hasRunningAnimations, isFalse);
      }
    });
  }

  testWidgets(
    'Пауза, возврат, изменение данных и выключение без старого импульса',
    (t) async {
      addTearDown(() => Motion.level = 0);
      Future<void> show(int n, {bool plain = false}) =>
          mount(t, '$n', n, stableSlot: true, plain: plain);
      await show(40);
      await show(39);
      await t.pump(const Duration(milliseconds: 90));
      expect(t.hasRunningAnimations, isTrue);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await show(37);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      expect(t.hasRunningAnimations, isFalse);
      final afterPause = await image(t);
      await show(37, plain: true);
      expect((await image(t)).px, afterPause.px);
      await show(37);
      await show(36);
      await t.pump(const Duration(milliseconds: 48));
      Motion.level = 2;
      await show(36);
      expect(t.hasRunningAnimations, isFalse);
      await show(35);
      final off = await image(t);
      await show(35, plain: true);
      expect((await image(t)).px, off.px);
      expect(t.binding.transientCallbackCount, 0);
    },
  );
  for (final hz in [60, 120]) {
    testWidgets('11 → 10 → 9 → 10: одна посадка числа при $hz Гц', (t) async {
      for (final direction in TextDirection.values) {
        Future<void> show(int n) =>
            mount(t, '$n', n, stableSlot: true, direction: direction);
        await show(11);
        await t.pumpAndSettle();
        await show(10);
        await t.pump(const Duration(microseconds: 116662));
        final leaving = await image(t);
        await show(9);
        expect((await image(t)).px, leaving.px);
        await t.pump(const Duration(microseconds: 99996));
        final returning = await image(t);
        await show(10);
        expect((await image(t)).px, returning.px);
        final slot = t.getRect(find.byKey(frame));
        for (var i = 1; i <= hz ~/ 4; i++) {
          await t.pump(Duration(microseconds: (1000000 / hz).round()));
          if (i * 1000 / hz < 98) continue;
          final s = await image(t);
          // After the returning ten reaches the centre it may rebound, but
          // two compressed copies must never open a hole across both glyphs.
          var peak = 0;
          for (var y = (s.h * .45).floor(); y < (s.h * .55).ceil(); y++) {
            for (var x = 0; x < s.w; x++) {
              final a = s.px[4 * (y * s.w + x) + 3];
              if (a > peak) peak = a;
            }
          }
          expect(peak, greaterThan(80), reason: 'centre ink $i/$hz $direction');
          expect(t.getRect(find.byKey(frame)), slot);
        }
        expect(find.bySemanticsLabel('10'), findsOneWidget);
        await t.pumpAndSettle();
        expect(t.hasRunningAnimations, isFalse);
        final end = await image(t);
        await mount(
          t,
          '10',
          10,
          stableSlot: true,
          plain: true,
          direction: direction,
        );
        expect((await image(t)).px, end.px);
      }
    });
  }
  testWidgets(
    'все десять цифр прокручиваются отдельно; двоеточие, часы, десятки и подпись попиксельно неподвижны',
    (t) async {
      const suffix = ' мин';
      final semantics = t.ensureSemantics();
      for (var n = 9; n >= 0; n--) {
        final nw = (n + 9) % 10;
        final a = '1:2$n', b = '1:2$nw';
        await mount(t, a, 80 + n, suffix: suffix);
        await t.pumpAndSettle();
        final still = await image(t);
        final box = t
            .renderObject<RenderParagraph>(find.byKey(txt))
            .getBoxesForSelection(
              const TextSelection(baseOffset: 3, extentOffset: 4),
            )
            .single
            .toRect();
        await mount(t, b, 79 + n, suffix: suffix);
        final start = await image(t);
        expect(
          listEquals(start.px, still.px),
          isTrue,
          reason: 'entering reel must start at the resting glyph for $a',
        );
        await t.pump(const Duration(milliseconds: 90));
        final mid = await image(t);
        expect(find.bySemanticsLabel('$b$suffix'), findsOneWidget);
        expect(find.bySemanticsLabel('$a$suffix'), findsNothing);
        expect(still.w, mid.w);
        expect(still.h, mid.h);
        expect(
          area(still, 0, box.left.floor() - 1),
          area(mid, 0, box.left.floor() - 1),
        );
        expect(
          area(still, box.right.ceil() + 1, still.w),
          area(mid, box.right.ceil() + 1, mid.w),
        );
        expect(listEquals(still.px, mid.px), isFalse);
        await t.pumpAndSettle();
        final end = await image(t);
        expect(listEquals(mid.px, end.px), isFalse);
        await mount(t, b, 79 + n, suffix: suffix, plain: true);
        final control = await image(t);
        expect(end.px, control.px);
        expect(t.hasRunningAnimations, isFalse);
      }
      semantics.dispose();
    },
  );
  testWidgets(
    'прерванное колесо сохраняет текущий кадр; обратный отсчёт и новый интервал вращаются в противоположные стороны',
    (t) async {
      Future<int> outgoingShift(String from, String to, int n, int m) async {
        await mount(t, from, n);
        await t.pumpAndSettle();
        final old = await image(t);
        await mount(t, to, m);
        await t.pump(const Duration(milliseconds: 72));
        final now = await image(t);
        var best = 0;
        var min = double.infinity;
        for (var d = -now.h ~/ 2; d <= now.h ~/ 2; d++) {
          var err = 0.0, weight = 0;
          for (var y = 3; y < old.h - 3; y++) {
            if (y + d < 0 || y + d >= now.h) continue;
            for (var x = 0; x < old.w; x++) {
              final a = old.px[4 * (y * old.w + x) + 3];
              if (a < 50) continue;
              err += (a - now.px[4 * ((y + d) * now.w + x) + 3]).abs();
              weight++;
            }
          }
          if (weight > 20 && err / weight < min) {
            min = err / weight;
            best = d;
          }
        }
        return best;
      }

      expect(await outgoingShift('8', '7', 8, 7), lessThan(0));
      final inFlight = await image(t);
      final ink = [
        for (var i = 3; i < inFlight.px.length; i += 4) inFlight.px[i],
      ];
      expect(
        ink.reduce((a, b) => a > b ? a : b),
        inInclusiveRange(40, 254),
        reason: 'flight must optically fade the glyphs instead of passing fully opaque behind a cover',
      );
      await mount(t, '6', 6);
      final retarget = await image(t);
      expect(
        listEquals(retarget.px, inFlight.px),
        isTrue,
        reason: 'the same virtual time must produce the same frame at retarget',
      );
      expect(await outgoingShift('7', '8', 7, 8), greaterThan(0));
      await t.pumpAndSettle();
      expect(t.hasRunningAnimations, isFalse);
    },
  );
  for (final hz in [60, 120]) {
    testWidgets(
      'a retarget on the rebound never blanks the only digit at ${hz}Hz',
      (t) async {
        final dt = Duration(microseconds: (1000000 / hz).round());
        final semantics = t.ensureSemantics();
        try {
          for (final (a, b, c) in [('8', '7', '6'), ('6', '7', '8')]) {
            await mount(t, a, int.parse(a), stableSlot: true);
            await t.pumpAndSettle();
            await mount(t, b, int.parse(b), stableSlot: true);
            // At 200 ms the expressive spring has passed the intended glyph
            // and is turning back. There is no glyph in the next unused cell.
            await t.pump(const Duration(milliseconds: 200));
            final before = await image(t);
            await mount(t, c, int.parse(c), stableSlot: true);
            expect((await image(t)).px, before.px, reason: 'time-zero handoff');
            final rect = t.getRect(find.byKey(frame));
            var minimum = 255;
            for (var i = 0; i < hz; i++) {
              await t.pump(dt);
              final shot = await image(t);
              var peak = 0;
              for (var j = 3; j < shot.px.length; j += 4) {
                if (shot.px[j] > peak) peak = shot.px[j];
              }
              if (peak < minimum) minimum = peak;
              expect(t.getRect(find.byKey(frame)), rect);
            }
            // No ghost/black frame between the available glyph and its
            // successor. We inspect actual glyph coverage, not tween values.
            expect(
              minimum,
              greaterThanOrEqualTo(32),
              reason: '$a→$b→$c at ${hz}Hz',
            );
            expect(find.bySemanticsLabel(c), findsOneWidget);
            expect(t.hasRunningAnimations, isFalse);
            final end = await image(t);
            await mount(t, c, int.parse(c), stableSlot: true, plain: true);
            expect((await image(t)).px, end.px);
          }
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  testWidgets(
    '61↔60, 10↔9: финальная ширина сразу, без сдвига окружения по кадрам и без лишних значений',
    (t) async {
      for (final scale in [1.0, 2.0]) {
        for (final (a, b, aa, bb) in [
          ('1:01', '60', 61, 60),
          ('60', '1:01', 60, 61),
          ('10', '9', 10, 9),
          ('9', '10', 9, 10),
        ]) {
          await mount(t, a, aa, scale: scale);
          await t.pumpAndSettle();
          await mount(t, b, bb, scale: scale);
          final rect = t.getRect(find.byKey(frame));
          for (var i = 0; i < 56; i++) {
            await t.pump(const Duration(milliseconds: 18));
            expect(t.getRect(find.byKey(frame)), rect);
            expect(t.widget<Text>(find.byKey(txt)).data, b);
          }
          final finalShot = await image(t);
          await mount(t, b, bb, scale: scale, plain: true);
          expect((await image(t)).px, finalShot.px);
        }
      }
    },
  );

  testWidgets(
    'stable optical slot preserves whole outgoing number and clean resting ink',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        for (final direction in TextDirection.values) {
          for (final (hz, scale) in [(60, 1.0), (120, 2.0)]) {
            final dt = Duration(microseconds: (1000000 / hz).round());
            for (final (a, b, aa, bb) in [
              ('10', '9', 10, 9),
              ('9', '10', 9, 10),
              ('1:01', '60', 61, 60),
              ('60', '1:01', 60, 61),
            ]) {
              await mount(
                t,
                a,
                aa,
                stableSlot: true,
                direction: direction,
                scale: scale,
              );
              await t.pumpAndSettle();
              final before = await image(t);
              await mount(
                t,
                b,
                bb,
                stableSlot: true,
                direction: direction,
                scale: scale,
              );
              final start = await image(t);
              expect(start.w, before.w);
              expect(start.h, before.h);
              expect(
                start.px,
                before.px,
                reason:
                    'whole departing value must remain exact at t=0: $a→$b/$direction/$scale',
              );
              expect(find.bySemanticsLabel(b), findsOneWidget);
              expect(find.bySemanticsLabel(a), findsNothing);
              for (var i = 0; i < hz; i++) {
                await t.pump(dt);
                expect(t.widget<Text>(find.byKey(txt)).data, b);
              }
              final end = await image(t);
              expect(t.hasRunningAnimations, isFalse);
              await mount(
                t,
                b,
                bb,
                stableSlot: true,
                direction: direction,
                scale: scale,
                plain: true,
              );
              expect((await image(t)).px, end.px);
            }
          }
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  testWidgets(
    'an interrupted digit becomes the exact departing format pose; reversal retains pixels',
    (t) async {
      for (final scale in [1.0, 2.0]) {
        await mount(t, '11', 11, stableSlot: true, scale: scale);
        await t.pumpAndSettle();
        await mount(t, '10', 10, stableSlot: true, scale: scale);
        await t.pump(const Duration(milliseconds: 112));
        final turning = await image(t);
        await mount(t, '9', 9, stableSlot: true, scale: scale);
        expect(
          (await image(t)).px,
          turning.px,
          reason: 'no discontinuity at in-flight 11→10→9',
        );
        await t.pump(const Duration(milliseconds: 87));
        final group = await image(t);
        await mount(t, '10', 10, stableSlot: true, scale: scale);
        expect(
          (await image(t)).px,
          group.px,
          reason: 'no discontinuity when whole format reverses',
        );
        await t.pumpAndSettle();
        final end = await image(t);
        await mount(t, '10', 10, stableSlot: true, scale: scale, plain: true);
        expect((await image(t)).px, end.px);
        expect(t.hasRunningAnimations, isFalse);
      }
    },
  );

  testWidgets(
    'сокращённое движение, отключение в процессе и спокойный режим не оставляют фоновых тиков',
    (t) async {
      await mount(t, '18', 18);
      await mount(t, '17', 17);
      await t.pump(const Duration(milliseconds: 50));
      await mount(t, '17', 17, reduced: true);
      expect(t.hasRunningAnimations, isFalse);
      final still = await image(t);
      await t.pump(const Duration(milliseconds: 100));
      expect((await image(t)).px, still.px);
      await mount(t, '16', 16, reduced: true);
      expect(t.hasRunningAnimations, isFalse);
      Motion.level = 1;
      addTearDown(() => Motion.level = 0);
      await mount(t, '18', 18);
      await mount(t, '17', 17);
      await t.pump(const Duration(milliseconds: 200));
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      expect(t.hasRunningAnimations, isFalse);
    },
  );
}
