import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:journal/ui/kit/animation/physical_motion.dart';
import 'package:journal/ui/kit/animation/scene.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  tearDown(() => Motion.level = 0);

  testWidgets(
    'a cached press control mounted Off wakes when policy is enabled',
    (tester) async {
      const button = PressScale(
        scale: .94,
        child: SizedBox(width: 120, height: 48, child: Text('Нажать')),
      );
      Widget host(int level) {
        Motion.level = level;
        return Directionality(
          textDirection: TextDirection.ltr,
          child: MediaQuery(
            data: MediaQueryData(disableAnimations: level >= 2),
            child: Center(child: button),
          ),
        );
      }

      double scale() => tester
          .widget<Transform>(
            find
                .descendant(
                  of: find.byType(PressScale),
                  matching: find.byType(Transform),
                )
                .first,
          )
          .transform
          .entry(0, 0);
      await tester.pumpWidget(host(2));
      final control = tester.state(find.byType(PressScale));
      expect(scale(), 1);
      await tester.pumpWidget(host(0));
      expect(tester.state(find.byType(PressScale)), same(control));
      final touch = await tester.startGesture(
        tester.getCenter(find.text('Нажать')),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 48));
      expect(scale(), lessThan(1));
      expect(scale(), greaterThanOrEqualTo(.94));
      await tester.pumpWidget(host(2));
      expect(scale(), 1);
      expect(tester.hasRunningAnimations, isFalse);
      await touch.up();
      await tester.pumpWidget(host(0));
      expect(scale(), 1);
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('a cached spring resamples calm then expressive and settles Off', (
    tester,
  ) async {
    double x = 0, v = 0;
    final spring = MotionValue.sampled(
      initialValue: 0,
      target: 1,
      builder: (_, value, velocity, _) {
        x = value;
        v = velocity;
        return const SizedBox.shrink();
      },
    );
    Widget host(int level) {
      Motion.level = level;
      return Directionality(
        textDirection: TextDirection.ltr,
        child: MotionPolicy(
          level: level,
          // Intentionally constant MediaQuery: Calm is not Reduce Motion.
          child: MediaQuery(data: const MediaQueryData(), child: spring),
        ),
      );
    }

    await tester.pumpWidget(host(0));
    await tester.pump(const Duration(milliseconds: 48));
    expect(x, inExclusiveRange(0, 1));
    expect(v, greaterThan(0));
    final origin = x, speed = v;
    final identity = tester.state(find.byType(MotionValue));
    await tester.pumpWidget(host(1));
    expect(tester.state(find.byType(MotionValue)), same(identity));
    expect(x, closeTo(origin, 1e-8));
    expect(v, closeTo(speed, 1e-8));
    // Analytic critically damped flight at Journal's standard Calm frequency.
    // Confirms actual resampling, not just another rebuild of the same spring.
    const dt = .048, omega = 58.0;
    final expected =
        1 +
        (origin - 1 + (speed + omega * (origin - 1)) * dt) *
            math.exp(-omega * dt);
    await tester.pump(const Duration(milliseconds: 48));
    expect(x, closeTo(expected, 1e-6));
    final calmX = x, calmV = v;
    await tester.pumpWidget(host(0));
    expect(x, closeTo(calmX, 1e-8));
    expect(v, closeTo(calmV, 1e-8));
    await tester.pumpWidget(host(2));
    expect((x, v), (1.0, 0.0));
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(host(0));
    expect((x, v), (1.0, 0.0));
    expect(tester.hasRunningAnimations, isFalse);
  });

  testWidgets('a stable scene keeps its entrance profile, but Off ends it', (
    tester,
  ) async {
    const scene = MotionScene(
      revision: 1,
      child: MotionPart(
        role: MotionRole.ornament,
        child: SizedBox(width: 24, height: 24),
      ),
    );
    Widget host(int level) {
      Motion.level = level;
      return Directionality(
        textDirection: TextDirection.ltr,
        child: MotionPolicy(
          level: level,
          child: MediaQuery(data: const MediaQueryData(), child: scene),
        ),
      );
    }

    double alpha() => tester.widget<Opacity>(find.byType(Opacity)).opacity;
    await tester.pumpWidget(host(0));
    await tester.pump(const Duration(milliseconds: 48));
    final initial = alpha();
    expect(initial, inExclusiveRange(.35, 1));
    await tester.pumpWidget(host(1));
    expect(alpha(), initial);
    await tester.pumpWidget(host(2));
    expect(alpha(), 1);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(host(0));
    expect(alpha(), 1);
    expect(tester.hasRunningAnimations, isFalse);
  });
}
