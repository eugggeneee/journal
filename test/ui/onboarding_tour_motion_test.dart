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

  testWidgets('тур не перескакивает на другую сторону и прекращает движение', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 850);
    addTearDown(tester.view.reset);
    final anchors = TourAnchors();
    final controller = TourController(
      prepare: (target) async => anchors.contextFor(target) != null,
      onFinished: (_) {},
    );
    addTearDown(controller.dispose);
    final reduce = ValueNotifier(false);
    addTearDown(reduce.dispose);
    final theme = AppTheme.themeFor('auto', Brightness.light);
    await tester.pumpWidget(
      MaterialApp(
        // Короткие шапки не маскируют разницу в числе строк описания:
        // проверяем одну и ту же смену высоты на разных Flutter SDK.
        theme: theme.copyWith(
          textTheme: theme.textTheme.copyWith(
            titleLarge: theme.textTheme.titleLarge?.copyWith(
              fontSize: 12,
              height: 1,
            ),
            labelMedium: theme.textTheme.labelMedium?.copyWith(
              fontSize: 10,
              height: 1,
            ),
          ),
        ),
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: reduce,
          builder: (context, reduced, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: reduced,
              textScaler: const TextScaler.linear(1.35),
            ),
            child: child!,
          ),
        ),
        home: Scaffold(
          body: TourScope(
            active: false,
            anchors: anchors,
            child: Stack(
              fit: StackFit.expand,
              children: [
                for (final (y, target) in [
                  (80.0, TourTarget.dayCard),
                  (650.0, TourTarget.quickActions),
                ])
                  Positioned(
                    top: y,
                    left: 40,
                    child: TourAnchor(
                      target: target,
                      child: SizedBox(
                        width: 310,
                        height: 56,
                        child: Material(
                          color: materialColor,
                          borderRadius: BorderRadius.circular(20),
                        ),
                      ),
                    ),
                  ),
                ListenableBuilder(
                  listenable: controller,
                  builder: (_, _) => controller.active
                      ? TourOverlay(controller: controller, anchors: anchors)
                      : const SizedBox.shrink(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await controller.start(
      omit: TourTarget.values.where(
        (target) =>
            target != TourTarget.dayCard && target != TourTarget.quickActions,
      ),
    );
    await tester.pump();
    await tester.pump();
    await tester.pumpAndSettle();
    final button = find.byKey(const ValueKey('tour-next'));
    final panel = find.byKey(const ValueKey('tour-panel-surface'));
    // Край измеряет движение панели; положение кнопки дополнительно
    // проверяет плавное изменение высоты многострочного содержимого.
    double y() => tester.getTopLeft(panel).dy;
    final startY = y();
    final startFooterY = tester.getCenter(button).dy;
    final startHeight = tester.getSize(panel).height;

    await controller.next();
    await tester.pump();
    await tester.pump();
    final firstY = y();
    expect(tester.getCenter(button).dy, closeTo(startFooterY, 1));
    // Текст нового шага меняется сразу, но панель не прыгает к новой цели.
    expect(find.byKey(const ValueKey('tour-quick-actions')), findsOneWidget);
    expect(find.byKey(const ValueKey('tour-day-card')), findsNothing);
    await tester.pump(const Duration(milliseconds: 120));
    final midY = y();
    await tester.pumpAndSettle();
    final endY = y();
    expect((tester.getSize(panel).height - startHeight).abs(), greaterThan(12));
    final travel = endY - startY;
    expect(travel, greaterThan(140));
    expect(firstY, closeTo(startY, 1));
    expect((midY - firstY) / (endY - firstY), inExclusiveRange(.12, .88));
    expect(tester.hasRunningAnimations, isFalse);

    reduce.value = true;
    await tester.pump();
    await controller.back();
    await tester.pump();
    await tester.pump();
    await tester.pump();
    expect(y(), closeTo(startY, 1));
    expect(tester.hasRunningAnimations, isFalse);

    reduce.value = false;
    await tester.pumpAndSettle();
    await controller.next();
    await tester.pump();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 120));
    tester.view.physicalSize = const Size(710, 760);
    await tester.pump();
    // Прерывание движения в середине ретаргетинга при изменении размера.
    reduce.value = true;
    await tester.pump();
    await tester.pump();
    final buttonRect = tester.getRect(button);
    expect(
      (Offset.zero & const Size(710, 760)).contains(buttonRect.center),
      isTrue,
    );
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.hasRunningAnimations, isFalse);
    expect(tester.takeException(), isNull);
  });
}

const materialColor = Color(0xFFDADFF5);
