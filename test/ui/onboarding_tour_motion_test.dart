import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/onboarding/start_art.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:journal/ui/tour/tour_anchor.dart';
import 'package:journal/ui/tour/tour_controller.dart';
import 'package:journal/ui/tour/tour_overlay.dart';
import 'package:journal/ui/tour/tour_steps.dart';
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

  testWidgets('подсказка остаётся внизу при смене цели и повороте', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 850);
    addTearDown(tester.view.reset);
    final controller = TourController(
      prepare: (_) async => true,
      onFinished: (_) {},
    );
    addTearDown(controller.dispose);
    final anchors = TourAnchors();
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: ListenableBuilder(
          listenable: controller,
          builder: (_, _) => Scaffold(
            body: TourScope(
              anchors: anchors,
              active: controller.active,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  for (final (alignment, target) in [
                    (Alignment.topLeft, TourTarget.dayCard),
                    (Alignment.bottomRight, TourTarget.quickActions),
                  ])
                    Align(
                      alignment: alignment,
                      child: TourAnchor(
                        target: target,
                        child: const SizedBox(width: 90, height: 56),
                      ),
                    ),
                  if (controller.active)
                    TourHighlight(
                      target: controller.step?.target,
                      anchors: anchors,
                    ),
                ],
              ),
            ),
            bottomNavigationBar: controller.active
                ? TourOverlay(controller: controller)
                : null,
          ),
        ),
      ),
    );
    await controller.start();
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('tour-next'));
    final panel = find.byType(TourOverlay);
    final first = tester.getRect(panel);
    final footer = tester.getBottomLeft(button).dy;
    double rightInset() =>
        tester.getTopRight(panel).dx - tester.getTopRight(button).dx;
    void checkExpressiveMark() {
      final badge = find.byKey(const ValueKey('tour-step-mark'));
      final decoration = tester.widget<DecoratedBox>(badge).decoration;
      expect(
        ((decoration as ShapeDecoration).shape as MaterialShapeBorder).shape,
        MaterialShapes.puffy,
      );
      expect(tester.getSize(badge), const Size.square(57));
    }

    checkExpressiveMark();
    final tile = tester.widget<Material>(
      find.byKey(const ValueKey('tour-petal-tile')),
    );
    expect(tile.elevation, 0);
    final tileShape = tile.shape! as RoundedRectangleBorder;
    expect(tileShape.side, BorderSide.none);
    expect((tileShape.borderRadius as BorderRadiusDirectional).topStart.x, 53);
    final action = tester.widget<FilledButton>(button);
    final border = action.style!.shape!.resolve({})! as RoundedRectangleBorder;
    expect((border.borderRadius as BorderRadiusDirectional).bottomEnd.x, 30);
    expect(rightInset(), closeTo(15, .5));
    controller.report(TourTarget.dayCard);
    await tester.pumpAndSettle();
    checkExpressiveMark();
    expect(rightInset(), closeTo(15, .5));
    expect(first.bottom, 850);
    expect(button.hitTestable(), findsOneWidget);
    await controller.next();
    await tester.pumpAndSettle();
    checkExpressiveMark();
    expect(tester.getRect(panel).bottom, first.bottom);
    expect(tester.getBottomLeft(button).dy, footer);
    expect(tester.hasRunningAnimations, isFalse);
    tester.view.physicalSize = const Size(710, 320);
    await tester.pumpAndSettle();
    expect(tester.getRect(panel).bottom, 320);
    checkExpressiveMark();
    expect(rightInset(), closeTo(15, .5));
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}
