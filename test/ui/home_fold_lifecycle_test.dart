import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/home/home_fold_motion.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const card = ValueKey('fold-height');
  Future<void> mount(WidgetTester t, bool folded, {bool active = true}) =>
      t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TickerMode(
              enabled: active,
              child: HomeFoldMotion(
                folded: folded,
                builder: (open) =>
                    SizedBox(key: card, width: 100, height: 100 + 180 * open),
              ),
            ),
          ),
        ),
      );
  double height(WidgetTester t) => t.getSize(find.byKey(card)).height;
  testWidgets('скрытие и уход в фон гасят пружину без отложенного скачка', (
    t,
  ) async {
    await mount(t, false);
    expect(height(t), 280);
    await mount(t, true);
    await t.pump(const Duration(milliseconds: 60));
    expect(height(t), inExclusiveRange(100, 280));
    await mount(t, true, active: false);
    expect(height(t), 100);
    expect(t.hasRunningAnimations, isFalse);
    await mount(t, true);
    expect(height(t), 100);
    await mount(t, false);
    await t.pump(const Duration(milliseconds: 45));
    expect(height(t), inExclusiveRange(100, 280));
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(height(t), 280);
    expect(t.hasRunningAnimations, isFalse);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    expect(height(t), 280);
    expect(t.takeException(), isNull);
  });
}
