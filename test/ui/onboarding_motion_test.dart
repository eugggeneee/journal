import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/onboarding/start_art.dart';
import 'package:journal/ui/onboarding/start_progress.dart';
import 'package:flutter/rendering.dart';

import 'dart:ui' as ui;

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

  testWidgets(
    'волна движется без изменения геометрии и останавливается по настройке',
    (tester) async {
      final animate = ValueNotifier(true);
      addTearDown(animate.dispose);
      final current = ValueNotifier(0);
      addTearDown(current.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: animate,
              builder: (context, active, _) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: !active),
                child: ValueListenableBuilder(
                  valueListenable: current,
                  builder: (context, index, _) => Center(
                    child: SizedBox(
                      width: 292,
                      child: StartProgress(index: index, count: 6),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final progress = find.byKey(const ValueKey('start-progress'));
      final ribbon = find.byKey(const ValueKey('start-progress-ribbon'));
      final bounds = tester.getRect(ribbon);
      Future<List<int>> pixels() async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.descendant(of: progress, matching: find.byType(RepaintBoundary)),
        );
        final image = boundary.toImageSync();
        try {
          return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
              .buffer
              .asUint8List();
        } finally {
          image.dispose();
        }
      }

      expect(find.bySemanticsLabel('Шаг 1 из 6'), findsOneWidget);
      final first = await tester.runAsync(pixels);
      await tester.pump(const Duration(milliseconds: 530));
      final moving = await tester.runAsync(pixels);
      expect(moving, isNot(orderedEquals(first!)));
      expect(tester.getRect(ribbon), bounds);
      current.value = 1;
      await tester.pump();
      expect(find.bySemanticsLabel('Шаг 2 из 6'), findsOneWidget);
      animate.value = false;
      await tester.pumpAndSettle();
      final still = await tester.runAsync(pixels);
      await tester.pump(const Duration(milliseconds: 530));
      expect(await tester.runAsync(pixels), orderedEquals(still!));
      expect(tester.getRect(ribbon), bounds);
      expect(tester.hasRunningAnimations, isFalse);

      animate.value = true;
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(tester.hasRunningAnimations, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets('повторный звонок сохраняет положение и возвращается в покой', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Center(
            child: StartArt(scene: StartScene.welcome, active: true),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final bell = find.bySemanticsLabel('Позвонить в колокольчик');
    final rotate = find.descendant(of: bell, matching: find.byType(Transform));
    double angleSample() =>
        tester.widget<Transform>(rotate.first).transform.entry(0, 1);
    await tester.tap(bell);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 48));
    final value = angleSample();
    expect(value.abs(), greaterThan(.001));
    await tester.tap(bell);
    await tester.pump();
    expect(angleSample(), closeTo(value, .005));
    await tester.pump(const Duration(milliseconds: 16));
    expect(angleSample().isFinite, isTrue);
    await tester.pumpAndSettle();
    expect(angleSample(), closeTo(0, .001));
    expect(tester.takeException(), isNull);
  });
}
