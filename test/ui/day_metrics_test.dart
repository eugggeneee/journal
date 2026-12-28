import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/core/dates.dart' show addDays, today;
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
              child: Builder(
                builder: (context) {
                  return DayMetrics(
                    store: store,
                    onTab: onTab ?? (_) {},
                    tone: Tone(
                      Theme.of(context).colorScheme.primaryContainer,
                      Theme.of(context).colorScheme.onPrimaryContainer,
                    ),
                    compact: compact,
                  );
                },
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
        expect(inside(i, Text), findsNWidgets(3));
        expect(inside(i, FittedBox), findsNothing);
        expect(tester.getRect(tile(i)).width, closeTo(288, .01));
      }
      expect(
        find.bySemanticsLabel(RegExp('Средний балл, ≈ 8')),
        findsOneWidget,
      );
      await tester.tap(tile(0));
      await tester.tap(tile(1));
      expect(tester.takeException(), isNull);
    }
    expect(navigation, [2, 3, 2, 3]);
    handle.dispose();
  });
  testWidgets(
    'сворачивание сохраняет исходные поля, орнаменты и три значения',
    (tester) async {
      final day = today();
      store.saveAbsence(
        Absence(
          id: 'test-hours',
          date: day,
          subject: 'Математика',
          lesson: 1,
          hours: 2,
        ),
      );
      store.saveTask(Task(id: 'test-due', text: 'Отчёт', due: addDays(day, 1)));
      for (final (width, scale) in [(402.0, 1.0), (320.0, 2.0)]) {
        for (final mode in Brightness.values) {
          for (final compact in [false, true]) {
            for (final fold in [false, true]) {
              store.setDayCardFolded(fold);
              await screen(
                tester,
                palette: 'auto',
                brightness: mode,
                width: width,
                scale: scale,
                compact: compact,
              );
              final a = tester.getRect(tile(0)),
                  b = tester.getRect(tile(1)),
                  c = tester.getRect(tile(2));
              if (scale == 1) {
                expect(
                  a.height,
                  closeTo(
                    compact ? (32 * scale).clamp(52.0, 76.0) : 86 * scale,
                    .01,
                  ),
                );
                expect(a.top, b.top);
                expect(c.bottom, a.bottom);
                expect(b.left - a.right, closeTo(4, .01));
                expect(c.left - b.right, closeTo(4, .01));
              } else {
                expect(a.width, closeTo(288, .01));
                expect(b.width, a.width);
                expect(c.width, a.width);
                expect(b.top - a.bottom, closeTo(4, .01));
                expect(c.top - b.bottom, closeTo(4, .01));
                expect(a.height, greaterThan(110));
              }
              for (var i = 0; i < 3; i++) {
                final art = find.descendant(
                  of: tile(i),
                  matching: find.byWidgetPredicate(
                    (w) => w is CustomPaint && w.painter is HomeMetricDetail,
                  ),
                );
                expect(art, compact ? findsNothing : findsOneWidget);
                expect(
                  inside(i, Text),
                  findsNWidgets(scale == 2 || !compact ? 3 : 2),
                );
                if (scale == 2) {
                  expect(inside(i, FittedBox), findsNothing);
                }
                expect(inside(i, Icon), findsNothing);
              }
              expect(
                find.bySemanticsLabel('Пропуски, 2 ч, из 10 ч'),
                findsOneWidget,
              );
              expect(
                find.bySemanticsLabel('Задания, 1, завтра 1'),
                findsOneWidget,
              );
              expect(tester.takeException(), isNull);
            }
          }
        }
      }
      await store.flushData();
    },
  );
}
