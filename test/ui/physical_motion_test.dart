import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/physical_motion.dart';
import 'package:material_ui/material_ui.dart';

class _Probe {
  var x = 0.0, v = 0.0;
  var frames = 0;
  final child = const SizedBox.shrink();
  Widget show(
    double target, {
    MotionDomain domain = MotionDomain.spatial,
    MotionSpeed speed = MotionSpeed.standard,
    double? initialValue,
    double initialVelocity = 0,
    (double, double)? bounds,
    bool active = true,
    bool enabled = true,
    bool reduce = false,
    bool accessible = false,
  }) => Directionality(
    textDirection: TextDirection.ltr,
    child: MediaQuery(
      data: MediaQueryData(
        disableAnimations: reduce,
        accessibleNavigation: accessible,
      ),
      child: TickerMode(
        enabled: active,
        child: MotionValue.sampled(
          target: target,
          initialValue: initialValue,
          initialVelocity: initialVelocity,
          bounds: bounds,
          domain: domain,
          speed: speed,
          enabled: enabled,
          child: child,
          builder: (_, value, velocity, cachedChild) {
            x = value;
            v = velocity;
            frames++;
            expect(identical(cachedChild, child), isTrue);
            return cachedChild!;
          },
        ),
      ),
    ),
  );
}

void main() {
  setUp(() => Motion.level = 0);
  tearDown(() => Motion.level = 0);
  for (final hz in [60, 120]) {
    final dt = Duration(microseconds: (1000000 / hz).round());
    testWidgets('free geometry has a restrained visible rebound at $hz Hz', (
      tester,
    ) async {
      final results = <MotionSpeed, (double, int, int)>{};
      for (final speed in MotionSpeed.values) {
        final p = _Probe();
        // Begin every measurement from an independent mounted controller.
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(p.show(0, speed: speed));
        await tester.pumpWidget(p.show(1, speed: speed));
        var peak = p.x;
        var reach = 0;
        var rest = 0;
        var last = p.x;
        for (var i = 1; i <= hz; i++) {
          await tester.pump(dt);
          peak = math.max(peak, p.x);
          if (reach == 0 && p.x >= .90) reach = i;
          if (!tester.hasRunningAnimations) {
            rest = i;
            // Snapping to the exact endpoint must not hide a coarse final
            // jump. The penultimate frame is already visually settled.
            expect((last - p.x).abs(), lessThan(.001));
            break;
          }
          last = p.x;
        }
        final reachMs = (reach * dt.inMicroseconds / 1000).round();
        final restMs = (rest * dt.inMicroseconds / 1000).round();
        results[speed] = (peak - 1, reachMs, restMs);
        expect((p.x, p.v), (1.0, 0.0));
        expect(tester.hasRunningAnimations, isFalse);
        final n = p.frames;
        await tester.pump(dt * hz);
        expect(p.frames, n);
      }
      // The sampled bounds are deliberate UX limits: controls rebound most,
      // ordinary shapes less, large geometry least. No longer wait than the
      // previous profile (283 / 325–333 / 417 ms at 60/120 Hz).
      // ignore: avoid_print
      print('Actual free geometry at $hz Hz: $results (peak, t90ms, restMs)');
      for (final (speed, minRebound, maxRebound, maxT90, maxRest) in [
        (MotionSpeed.fast, .039, .05, 83, 284),
        (MotionSpeed.standard, .019, .025, 100, 325),
        (MotionSpeed.slow, .012, .017, 150, 417),
      ]) {
        final (rebound, reachMs, restMs) = results[speed]!;
        expect(
          rebound,
          inInclusiveRange(minRebound, maxRebound),
          reason: '$speed at $hz Hz',
        );
        expect(reachMs, inInclusiveRange(1, maxT90));
        expect(restMs, inInclusiveRange(1, maxRest));
      }
    });
    testWidgets('free geometry reverses seamlessly at every speed at $hz Hz', (
      tester,
    ) async {
      for (final speed in MotionSpeed.values) {
        final p = _Probe();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpWidget(p.show(0, speed: speed));
        for (final target in [1.0, .0, .8, .2, 1.0, .0]) {
          final (x, v) = (p.x, p.v);
          await tester.pumpWidget(p.show(target, speed: speed));
          expect(p.x, closeTo(x, 1e-8), reason: 'Position handoff $speed');
          expect(p.v, closeTo(v, 1e-8), reason: 'Velocity handoff $speed');
          await tester.pump(dt * (hz ~/ 30));
        }
        await tester.pumpAndSettle(dt);
        expect((p.x, p.v), (0.0, 0.0));
        expect(tester.hasRunningAnimations, isFalse);
      }
    });
    testWidgets('spatial carries velocity and lands once at $hz Hz', (
      tester,
    ) async {
      final p = _Probe();
      await tester.pumpWidget(p.show(0));
      expect((p.x, p.v), (0.0, 0.0));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(p.show(100));
      await tester.pump(dt * (hz ~/ 20));
      expect(p.x, inExclusiveRange(0, 100));
      expect(p.v, greaterThan(0));
      final x = p.x, v = p.v;
      await tester.pumpWidget(p.show(0));
      expect(p.x, closeTo(x, 1e-8));
      expect(p.v, closeTo(v, 1e-8));
      await tester.pump(const Duration(milliseconds: 48));
      expect(p.x, lessThan(x));
      expect(p.v, lessThan(0));
      var min = p.x;
      for (var i = 0; i < hz; i++) {
        await tester.pump(dt);
        min = math.min(p.x, min);
      }
      expect(min, lessThan(0));
      expect(min, greaterThan(-4));
      expect((p.x, p.v), (0.0, 0.0));
      expect(tester.hasRunningAnimations, isFalse);
      final n = p.frames;
      await tester.pump(const Duration(seconds: 1));
      expect(p.frames, n);
    });
    testWidgets(
      'effects respect each new target interval, including near misses at $hz Hz',
      (tester) async {
        final p = _Probe();
        await tester.pumpWidget(p.show(0, domain: MotionDomain.effects));
        for (final target in [1.0, .05, .86, .4, .405, .406, 0.0]) {
          final origin = p.x;
          await tester.pumpWidget(p.show(target, domain: MotionDomain.effects));
          expect(p.x, closeTo(origin, 1e-9));
          var previous = p.x;
          for (var j = 0; j < hz ~/ 12; j++) {
            await tester.pump(dt);
            expect(
              p.x,
              inInclusiveRange(
                math.min(origin, target),
                math.max(origin, target),
              ),
            );
            expect(
              (p.x - previous) * (target - origin),
              greaterThanOrEqualTo(0),
            );
            previous = p.x;
          }
        }
        await tester.pumpAndSettle();
        expect((p.x, p.v), (0.0, 0.0));
      },
    );
  }
  testWidgets('A→B→A before the next vsync cancels the obsolete flight', (
    tester,
  ) async {
    final p = _Probe();
    await tester.pumpWidget(p.show(0));
    await tester.pumpWidget(p.show(1));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pumpWidget(p.show(0));
    expect((p.x, p.v), (0.0, 0.0));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pump(const Duration(milliseconds: 75));
    expect(p.x, 0);
  });
  testWidgets(
    'drag tracks without chasing; release carries safe real velocity once',
    (tester) async {
      final p = _Probe();
      await tester.pumpWidget(p.show(12, enabled: false));
      await tester.pumpWidget(p.show(18, enabled: false));
      expect((p.x, p.v), (18.0, 0.0));
      expect(tester.hasRunningAnimations, isFalse);
      await tester.pumpWidget(p.show(0, initialVelocity: 45));
      expect(p.x, 18);
      expect(p.v, closeTo(45, 1e-8));
      await tester.pump(const Duration(milliseconds: 48));
      final x = p.x, v = p.v;
      await tester.pumpWidget(p.show(8, initialVelocity: 999999));
      expect(p.x, closeTo(x, 1e-8));
      expect(p.v, closeTo(v, 1e-8));
      await tester.pumpAndSettle();
      await tester.pumpWidget(p.show(.02, enabled: false));
      await tester.pumpWidget(p.show(0, initialVelocity: 10000));
      expect(p.v, lessThanOrEqualTo(1.21));
      await tester.pumpAndSettle();
      expect((p.x, p.v), (0.0, 0.0));
    },
  );
  testWidgets(
    'hard layout range preserves safe reversal velocity and does not store invisible compression',
    (tester) async {
      final p = _Probe();
      const unit = (0.0, 1.0);
      await tester.pumpWidget(p.show(0, bounds: unit));
      await tester.pumpWidget(p.show(1, bounds: unit));
      await tester.pump(const Duration(milliseconds: 48));
      final x = p.x, v = p.v;
      await tester.pumpWidget(p.show(0, bounds: unit));
      expect(p.x, closeTo(x, 1e-9));
      expect(p.v, closeTo(v, 1e-9));
      await tester.pump(const Duration(milliseconds: 48));
      expect(p.x, lessThan(x));
      for (final (start, target, velocity) in [
        (0.96, .5, 90.0),
        (.04, .5, -90.0),
        (.7, 1.0, 100.0),
        (.3, 0.0, -100.0),
      ]) {
        await tester.pumpWidget(p.show(start, bounds: unit, enabled: false));
        await tester.pumpWidget(
          p.show(target, bounds: unit, initialVelocity: velocity),
        );
        expect(p.v.abs(), lessThan(velocity.abs()));
        for (var i = 0; i < 300; i++) {
          await tester.pump(const Duration(milliseconds: 2));
          expect(p.x, inInclusiveRange(0.0, 1.0));
        }
        expect((p.x, p.v), (target, 0.0));
      }
    },
  );
  testWidgets(
    'a newly constrained surface cannot retain an out-of-range start even with a gesture velocity',
    (tester) async {
      final p = _Probe();
      const unit = (0.0, 1.0);
      await tester.pumpWidget(
        p.show(1, initialValue: 2, initialVelocity: 100, bounds: unit),
      );
      expect((p.x, p.v), (1.0, 0.0));
      await tester.pumpWidget(p.show(.9));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.pumpWidget(p.show(.3, bounds: (0.0, .4)));
      expect(p.x, inInclusiveRange(0.0, .4));
      expect(p.v, 0);
      await tester.pumpAndSettle();
      expect((p.x, p.v), (.3, 0.0));
    },
  );
  testWidgets('calm geometry is bounded and settles promptly', (tester) async {
    final p = _Probe();
    Motion.level = 1;
    await tester.pumpWidget(p.show(1, initialValue: 0));
    var prior = p.x;
    for (var i = 0; i < 21; i++) {
      await tester.pump(const Duration(milliseconds: 10));
      expect(p.x, inInclusiveRange(prior, 1));
      prior = p.x;
    }
    expect((p.x, p.v), (1.0, 0.0));
    expect(tester.hasRunningAnimations, isFalse);
  });
  testWidgets(
    'offstage, OS and local accessibility settle, without replay or idle callbacks',
    (tester) async {
      final p = _Probe();
      for (var i = 0; i < 5; i++) {
        Motion.level = 0;
        await tester.pumpWidget(p.show(0));
        await tester.pumpAndSettle();
        await tester.pumpWidget(p.show(1));
        await tester.pump(const Duration(milliseconds: 32));
        expect(p.x, inExclusiveRange(0.0, 1.0));
        if (i == 4) Motion.level = 2;
        await tester.pumpWidget(
          p.show(
            1,
            active: i != 0,
            reduce: i == 1,
            accessible: i == 2,
            enabled: i != 3,
          ),
        );
        expect((p.x, p.v), (1.0, 0.0));
        expect(tester.hasRunningAnimations, isFalse);
        Motion.level = 0;
        await tester.pumpWidget(p.show(1));
        expect(tester.hasRunningAnimations, isFalse);
      }
    },
  );
}
