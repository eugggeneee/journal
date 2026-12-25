import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/transparency_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (width, scale, brightness) in [
    (400.0, 1.0, Brightness.light),
    (320.0, 2.0, Brightness.dark),
  ]) {
    testWidgets(
      'transparency choices, scopes and opaque settings $width $scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 800);
        addTearDown(tester.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final repo = ScheduleRepo(store);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('auto', brightness),
            builder: (context, child) => StoreScope(
              store: store,
              repo: repo,
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
            ),
            home: const TransparencyPage(),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.byType(BackdropFilter), findsNothing);
        expect(store.settings.transparency, 1);
        expect(store.settings.transparencyBottomNav, isTrue);
        expect(store.settings.transparencyTopBars, isTrue);

        Future<void> tapText(String label) async {
          final finder = find.text(label);
          final scrollable = find.byType(Scrollable).first;
          tester.state<ScrollableState>(scrollable).position.jumpTo(0);
          await tester.pumpAndSettle();
          if (finder.evaluate().isEmpty) {
            await tester.scrollUntilVisible(
              finder,
              120,
              scrollable: scrollable,
            );
          }
          await tester.ensureVisible(finder.first);
          await tester.pumpAndSettle();
          await tester.tap(finder.first);
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        await tapText('Нет');
        expect(store.settings.transparency, 0);
        for (final sw in tester.widgetList<Switch>(find.byType(Switch))) {
          expect(sw.onChanged, isNull);
        }
        await tapText('Выразительная');
        expect(store.settings.transparency, 2);
        await tapText('Нижнее меню');
        expect(store.settings.transparencyBottomNav, isFalse);
        expect(store.settings.transparencyTopBars, isTrue);
        await tapText('Верхние панели');
        expect(store.settings.transparencyTopBars, isFalse);
        await tapText('Мягкая');
        expect(store.settings.transparency, 1);
        expect(store.settings.transparencyBottomNav, isFalse);
        expect(store.settings.transparencyTopBars, isFalse);
        expect(find.byType(BackdropFilter), findsNothing);
        await store.flushData();
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        store.dispose();
      },
    );
  }
}
