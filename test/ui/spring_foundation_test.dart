import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => Motion.level = 0);
  tearDown(() => Motion.level = 0);
  test('effect curves are bounded and monotonic at 240 samples', () {
    for (final curve in [
      Motion.fastEffects,
      Motion.defaultEffects,
      Motion.slowEffects,
      Motion.dayPageCurve,
    ]) {
      double previous = 0;
      for (int i = 0; i <= 240; i++) {
        final v = curve.transform(i / 240);
        expect(v.isFinite, isTrue);
        expect(v, inInclusiveRange(0, 1));
        expect(v, greaterThanOrEqualTo(previous - 1e-8));
        previous = v;
      }
      expect(previous, 1);
    }
  });
  test('expressive spatial curves settle with restrained overshoot', () {
    for (final curve in [
      Motion.fastSpatial,
      Motion.defaultSpatial,
      Motion.slowSpatial,
    ]) {
      expect(curve.transform(0), 0);
      expect(curve.transform(1), 1);
      expect(
        List.generate(
          121,
          (i) => curve.transform(i / 120),
        ).every((v) => v.isFinite && v >= 0 && v <= 1.12),
        isTrue,
      );
    }
    Motion.level = 1;
    for (final curve in [
      Motion.fastSpatial,
      Motion.defaultSpatial,
      Motion.slowSpatial,
    ]) {
      expect(
        List.generate(
          121,
          (i) => curve.transform(i / 120),
        ).every((v) => v >= 0 && v <= 1),
        isTrue,
      );
    }
  });
  testWidgets('interrupting spatial spring retargets from its current value', (
    tester,
  ) async {
    final animation = AnimationController.unbounded(vsync: tester, value: 0);
    addTearDown(animation.dispose);
    Motion.springTo(animation, 1);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final position = animation.value;
    final velocity = animation.velocity;
    expect(position, greaterThan(0));
    expect(velocity, greaterThan(0));
    Motion.springTo(animation, 0);
    expect(animation.value, position);
    await tester.pump();
    expect(animation.value, position);
    await tester.pump(const Duration(milliseconds: 8));
    expect(animation.value, greaterThan(position));
    await tester.pumpAndSettle();
    expect(animation.value, closeTo(0, .001));
    Motion.level = 2;
    Motion.springTo(animation, 1);
    expect(animation.value, 1);
    expect(animation.isAnimating, isFalse);
  });
}
