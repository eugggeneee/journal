import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/onboarding/start_art.dart';
import 'package:journal/ui/onboarding/start_progress.dart';

import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    final original = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = original);
  });

  testWidgets('стартовая иллюстрация затихает и не переигрывает после фона', (
    tester,
  ) async {
    final enabled = ValueNotifier(true);
    addTearDown(enabled.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder(
            valueListenable: enabled,
            builder: (context, active, _) => TickerMode(
              enabled: active,
              child: const Center(
                child: StartArt(scene: StartScene.welcome, active: true),
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.hasRunningAnimations, isTrue);
    enabled.value = false;
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    enabled.value = true;
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse);
    expect(find.bySemanticsLabel('Позвонить в колокольчик'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Номер шага не добавляет высоты, движения или общей кнопки', (
    t,
  ) async {
    for (final index in [0, 1, 2, 3, 4, 5, 3, 0]) {
      await t.pumpWidget(
        MaterialApp(
          home: Center(
            child: StartStep(
              index: index,
              count: 6,
              child: const SizedBox(width: 320, height: 56),
            ),
          ),
        ),
      );
      expect(t.getSize(find.byType(StartStep)), const Size(320, 56));
      expect(find.bySemanticsLabel('Шаг ${index + 1} из 6'), findsOneWidget);
      expect(find.byKey(const ValueKey('start-progress-ribbon')), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
    }
  });
}
