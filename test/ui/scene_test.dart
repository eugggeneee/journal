import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/scene.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    final level = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = level);
  });

  test('Свободные формы пружинят и останавливаются без излома', () {
    for (final curve in [Motion.unfurl, Motion.spring]) {
      const step = .0001;
      expect(curve.transform(step) / step, closeTo(0, .01));
      expect((1 - curve.transform(1 - step)) / step, closeTo(0, .01));
      final samples = List.generate(121, (i) => curve.transform(i / 120));
      expect(
        samples.reduce((a, b) => a > b ? a : b),
        inExclusiveRange(1.01, 1.16),
      );
    }
    Motion.level = 1;
    for (var frame = 1; frame <= 120; frame++) {
      expect(Motion.spring.transform(frame / 120), inInclusiveRange(0, 1));
    }
  });

  int taps = 0;
  Widget scene(int revision, {bool reduced = false, bool visible = true}) =>
      Directionality(
        textDirection: TextDirection.ltr,
        child: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: TickerMode(
            enabled: visible,
            child: MotionScene(
              revision: revision,
              child: Column(
                children: [
                  MotionPart(
                    role: MotionRole.ornament,
                    child: Text('Карточка $revision'),
                  ),
                  MotionPart(
                    stage: 3,
                    role: MotionRole.action,
                    child: GestureDetector(
                      onTap: () => taps++,
                      child: const SizedBox(
                        width: 120,
                        height: 48,
                        child: Text('Обновить'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
  double opacity(WidgetTester t, int index) =>
      t.widget<Opacity>(find.byType(Opacity).at(index)).opacity;
  testWidgets(
    'Действия доступны с первого кадра. Обновление не дублирует старую сцену',
    (t) async {
      await t.pumpWidget(scene(1));
      await t.tap(find.text('Обновить'));
      expect(taps, 1);
      final start = opacity(t, 1);
      await t.pump(const Duration(milliseconds: 80));
      expect(opacity(t, 0), greaterThan(.35));
      expect(opacity(t, 1), start);
      await t.pump(const Duration(milliseconds: 130));
      expect(opacity(t, 1), greaterThan(start));
      final live = opacity(t, 1);
      await t.pumpWidget(scene(2));
      expect(find.text('Карточка 1'), findsNothing);
      expect(opacity(t, 1), live);
      await t.pump(const Duration(milliseconds: 32));
      expect(opacity(t, 1), greaterThan(live));
      await t.pumpAndSettle();
      await t.pumpWidget(scene(2));
      expect(opacity(t, 1), 1);
      expect(t.hasRunningAnimations, isFalse);
    },
  );
  testWidgets(
    'импульс после покоя не сбрасывается повторным событием и при смене профиля',
    (t) async {
      Motion.level = 2;
      await t.pumpWidget(scene(1));
      await t.pumpAndSettle();
      Motion.level = 0;
      await t.pumpWidget(scene(2));
      expect(opacity(t, 0), 1);
      await t.pump(const Duration(milliseconds: 65));
      final pose = t
          .widget<Transform>(find.byType(Transform).first)
          .transform
          .clone();
      final alpha = opacity(t, 0);
      expect(pose.isIdentity(), isFalse);
      expect(alpha, inExclusiveRange(.86, 1));
      Motion.level = 1;
      await t.pumpWidget(scene(3));
      expect(t.widget<Transform>(find.byType(Transform).first).transform, pose);
      expect(opacity(t, 0), alpha);
      await t.pumpAndSettle();
      expect(opacity(t, 0), 1);
      expect(t.hasRunningAnimations, isFalse);
    },
  );
  testWidgets('Скрытие и системное ограничение завершают переход сразу', (
    t,
  ) async {
    await t.pumpWidget(scene(1));
    await t.pumpWidget(scene(2, reduced: true));
    expect(opacity(t, 0), 1);
    await t.pumpWidget(scene(3, visible: false));
    await t.pumpWidget(scene(3));
    expect(opacity(t, 0), 1);
    expect(t.hasRunningAnimations, isFalse);
    Motion.level = 1;
    await t.pumpWidget(scene(4));
    expect(opacity(t, 0), 1); // A revision starts from the actual resting pose.
    await t.pump(const Duration(milliseconds: 48));
    expect(opacity(t, 0), inExclusiveRange(.94, 1));
    expect(
      t.widget<Transform>(find.byType(Transform).first).transform.isIdentity(),
      isTrue,
    );
    Motion.level = 2;
    await t.pumpWidget(scene(5));
    expect(opacity(t, 0), 1);
    expect(t.hasRunningAnimations, isFalse);
  });
}
