import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder tile(int index) => find.byKey(ValueKey('metric-tile-$index'));
Finder inside(int index, Type type) =>
    find.descendant(of: tile(index), matching: find.byType(type));

double ratio(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.saveGrade(
      Grade(
        id: 'preview-grade',
        date: DateTime(2026, 11, 18),
        subject: 'Товароведение',
        value: 8,
      ),
    );
  });

  Future<void> screen(
    WidgetTester tester, {
    required String palette,
    required Brightness brightness,
    required double width,
    required double scale,
    required bool compact,
    ValueChanged<int>? onTab,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 874);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor(palette, brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: navigator!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: JournalLayout.inset,
              ),
              child: DayMetrics(
                store: store,
                onTab: onTab ?? (_) {},
                tone: Tone(
                  Theme.of(context).colorScheme.primaryContainer,
                  Theme.of(context).colorScheme.onPrimaryContainer,
                ),
                compact: compact,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'карточки без значков выровнены и сохраняют контраст во всех палитрах',
    (tester) async {
      for (final palette in AppPalette.choices) {
        for (final mode in Brightness.values) {
          await screen(
            tester,
            palette: palette.id,
            brightness: mode,
            width: 402,
            scale: 1,
            compact: false,
          );
          final expected = <double>[];
          for (var i = 0; i < 3; i++) {
            final material = tester.widget<Material>(tile(i));
            final base = material.color!;
            final accent = Theme.of(tester.element(tile(i)))
                .colorScheme
                .primary;
            final decorated = Color.alphaBlend(
              accent.withValues(alpha: .13),
              base,
            );
            final rounding = material.borderRadius! as BorderRadius;
            expect(rounding.bottomLeft.x, i == 0 ? 32 : 12);
            expect(rounding.bottomRight.x, i == 2 ? 32 : 12);
            expect(inside(i, Icon), findsNothing);
            expect(inside(i, Text), findsNWidgets(3));
            for (var row = 0; row < 3; row++) {
              final finder = inside(i, Text).at(row);
              final top = tester.getTopLeft(finder).dy;
              if (i == 0) {
                expected.add(top);
              } else {
                expect(
                  top,
                  closeTo(expected[row], .2),
                  reason: 'выравнивание ${palette.id} $mode $row',
                );
              }
              final color = tester.widget<Text>(finder).style!.color!;
              expect(
                ratio(base, color),
                greaterThanOrEqualTo(4.5),
                reason: '${palette.id} $mode $row',
              );
              expect(
                ratio(decorated, color),
                greaterThanOrEqualTo(4.5),
                reason: 'декор ${palette.id} $mode $row',
              );
            }
          }
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets('узкий экран: крупный текст и переходы по показателям', (
    tester,
  ) async {
    final navigation = <int>[];
    final handle = tester.ensureSemantics();
    for (final compact in [false, true]) {
      await screen(
        tester,
        palette: 'lightBlue',
        brightness: Brightness.dark,
        width: 320,
        scale: 2,
        compact: compact,
        onTab: navigation.add,
      );
      for (var i = 0; i < 3; i++) {
        expect(tester.getRect(tile(i)).width, greaterThan(48));
        expect(tester.getRect(tile(i)).height, greaterThanOrEqualTo(48));
        expect(inside(i, Text), findsNWidgets(compact ? 2 : 3));
      }
      expect(find.bySemanticsLabel(RegExp('Средний балл, ≈ 8')), findsOneWidget);
      await tester.tap(tile(0));
      await tester.tap(tile(1));
      expect(tester.takeException(), isNull);
    }
    expect(navigation, [2, 3, 2, 3]);
    handle.dispose();
  });
}
