import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/home_layout_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final brightness in Brightness.values) {
    for (final direction in TextDirection.values) {
      for (final scale in [1.0, 2.0]) {
        testWidgets('Выше и ниже • $brightness $direction $scale', (
          tester,
        ) async {
          SharedPreferences.setMockInitialValues({});
          final store = await AppStore.load();
          final order = [
            kBlockMetrics,
            kBlockTasks,
            kBlockWeek,
            kBlockRecent,
            kBlockTomorrow,
          ];
          store.setHomeLayout(order, []);
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(360, 1800);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeFor(AppPalette.auto, brightness),
              builder: (context, navigator) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: StoreScope(
                  store: store,
                  repo: ScheduleRepo(store),
                  child: navigator!,
                ),
              ),
              home: Directionality(
                textDirection: direction,
                child: const HomeLayoutPage(),
              ),
            ),
          );
          await tester.pumpAndSettle();
          Finder arrow(String id, String name) => find.descendant(
            of: find.byKey(ValueKey('layout-$id')),
            matching: find.byWidgetPredicate(
              (w) => w is IconButton && w.tooltip == name,
            ),
          );
          expect(arrow(kBlockMetrics, 'Выше'), findsNothing);
          expect(arrow(kBlockMetrics, 'Ниже'), findsNothing);
          for (final id in [kBlockWeek, kBlockTomorrow]) {
            expect(arrow(id, 'Выше'), findsNothing);
            expect(arrow(id, 'Ниже'), findsNothing);
            expect(
              find.descendant(
                of: find.byKey(ValueKey('layout-$id')),
                matching: find.byType(Switch),
              ),
              findsOneWidget,
            );
          }
          const first = kBlockTasks, last = kBlockRecent;
          for (final step in ['Ниже', 'Выше']) {
            final down = step == 'Ниже';
            final disabled = arrow(first, down ? 'Выше' : 'Ниже');
            final active = arrow(first, step);
            expect(tester.widget<IconButton>(disabled).onPressed, isNull);
            expect(tester.widget<IconButton>(active).onPressed, isNotNull);
            expect(
              tester.widget<IconButton>(arrow(last, step)).onPressed,
              isNull,
            );
            await tester.ensureVisible(active);
            await tester.pumpAndSettle();
            await tester.tap(active);
            await tester.pumpAndSettle();
            final expected = order.map(
              (id) => down && id == first
                  ? last
                  : down && id == last
                  ? first
                  : id,
            );
            expect(
              store.settings.homeOrder.where((id) => id != kBlockMetrics),
              expected.skip(1),
            );
            expect(tester.takeException(), isNull);
          }
          await tester.pumpWidget(const SizedBox());
        });
      }
    }
  }
}
