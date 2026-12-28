import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/theme_widgets.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final values = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (values.last + .05) / (values.first + .05);
}

void main() {
  testWidgets('Палитра: в обеих темах одни и те же светлые образцы', (t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(412, 892);
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    store.setThemeColor('mono');
    final dynamicLight = ColorScheme.fromSeed(
      seedColor: Colors.deepOrange,
      brightness: Brightness.light,
    );
    final dynamicDark = ColorScheme.fromSeed(
      seedColor: Colors.deepOrange,
      brightness: Brightness.dark,
    );
    AppTheme.setDynamic(dynamicLight, dynamicDark);
    addTearDown(() => AppTheme.setDynamic(null, null));
    const quickIds = ['default', 'mono', 'red', 'pink', 'purple', 'teal'];
    List<Color> fills(Finder parent) => t
        .widgetList<PaletteSwatch>(
          find.descendant(of: parent, matching: find.byType(PaletteSwatch)),
        )
        .map((s) => s.scheme.primary)
        .toList();
    Color stable(ThemeChoice choice) =>
        AppPalette.scheme(choice, Brightness.dark).primary;
    Finder swatches(Finder parent) =>
        find.descendant(of: parent, matching: find.byType(PaletteSwatch));

    for (final (mode, brightness) in [
      (1, Brightness.light),
      (2, Brightness.dark),
      (0, Brightness.light),
      (0, Brightness.dark),
    ]) {
      store.setThemeMode(mode);
      await t.pumpWidget(
        StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: MaterialApp(
            theme: AppTheme.themeFor('default', brightness),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: Column(children: [ThemeQuickColors(), ThemeColorGrid()]),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final quick = find.byType(ThemeQuickColors);
      final full = find.byType(ThemeColorGrid);
      expect(
        fills(quick),
        quickIds.map((id) => stable(AppPalette.byId(id))).toList(),
      );
      expect(fills(full), [
        dynamicDark.primary,
        ...AppPalette.choices.map(stable),
      ]);
      final swatch = swatches(quick).at(1); // mono selected
      final decoration =
          (t
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: swatch,
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as ShapeDecoration);
      expect(decoration.color, stable(AppPalette.byId('mono')));
      final side = (decoration.shape as OutlinedBorder).side;
      expect(side.width, 2);
      final mark = t.widget<Icon>(
        find.descendant(of: swatch, matching: find.byIcon(Icons.check_rounded)),
      );
      expect(
        _contrast(mark.color!, decoration.color!),
        greaterThanOrEqualTo(4.5),
      );
      expect(_contrast(side.color, decoration.color!), greaterThanOrEqualTo(3));

      // Проверяем цвет и на границе с поверхностью, если близкие тона
      // иначе сливаются: поведение сохраняется у всех светлых непрозрачных чипов.
      for (final item in swatches(full).evaluate()) {
        final finder = find.byWidget(item.widget);
        final sample = item.widget as PaletteSwatch;
        final surface = Theme.of(item).colorScheme.surface;
        final shape =
            (t
                    .widget<DecoratedBox>(
                      find
                          .descendant(
                            of: finder,
                            matching: find.byType(DecoratedBox),
                          )
                          .first,
                    )
                    .decoration
                as ShapeDecoration);
        expect(shape.color, sample.scheme.primary);
        if (!sample.selected && _contrast(sample.scheme.primary, surface) < 3) {
          final outline = (shape.shape as OutlinedBorder).side;
          expect(outline.width, 1, reason: 'близкие цвета получили контур');
          expect(_contrast(outline.color, surface), greaterThanOrEqualTo(3));
        }
      }
      expect(t.takeException(), isNull);
    }

    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    await store.flushData();
  });
}
