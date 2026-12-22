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
          // Exercise all four visibility combinations from older backups.
          final hidden = [
            kBlockMetrics,
            if (direction == TextDirection.rtl) kBlockTomorrow,
            if (scale == 2) kBlockWeek,
          ];
          store.setHomeLayout(order, hidden);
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
          expect(
            find.byKey(const ValueKey('layout-$kBlockWeek')),
            findsNothing,
          );
          expect(arrow(kBlockTomorrow, 'Выше'), findsNothing);
          expect(arrow(kBlockTomorrow, 'Ниже'), findsNothing);
          final row = find.byKey(const ValueKey('layout-$kBlockTomorrow'));
          expect(
            find.descendant(of: row, matching: find.text('На завтра')),
            findsOneWidget,
          );
          final control = find.descendant(
            of: row,
            matching: find.byType(Switch),
          );
          final visible = !(direction == TextDirection.rtl && scale == 2);
          expect(tester.widget<Switch>(control).value, visible);
          expect(store.settings.homeHidden, hidden);
          for (final nextValue in [!visible, visible]) {
            await Scrollable.ensureVisible(
              tester.element(control),
              alignment: .45,
            );
            await tester.pumpAndSettle();
            expect(control.hitTestable(), findsOneWidget);
            await tester.tap(control);
            await tester.pumpAndSettle();
            expect(tester.widget<Switch>(control).value, nextValue);
            expect(
              store.settings.homeHidden,
              unorderedEquals([
                kBlockMetrics,
                if (!nextValue) ...kHomeScheduleBlocks,
              ]),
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
