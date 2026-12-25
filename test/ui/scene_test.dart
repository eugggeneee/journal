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
      final beforeRevision = opacity(t, 1);
      await t.pumpWidget(scene(2));
      expect(find.text('Карточка 1'), findsNothing);
      // Updating data during entry retains the current visual phase.
      expect(opacity(t, 1), beforeRevision);
      await t.pump(const Duration(milliseconds: 16));
      expect(opacity(t, 1), greaterThanOrEqualTo(beforeRevision));
      await t.pumpAndSettle();
      await t.pumpWidget(scene(2));
      expect(opacity(t, 1), 1);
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
    expect(opacity(t, 0), lessThan(1));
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
