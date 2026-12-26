import 'package:flutter/rendering.dart' show RenderDecoratedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

final date = DateTime(2026, 12, 19);
const restFace = ValueKey('date-rest-face');
const activeFace = ValueKey('date-active-face');

Widget chip(
  bool selected, {
  Brightness brightness = Brightness.light,
  bool reduce = false,
  bool accessible = false,
  bool tick = true,
  bool compact = false,
  TextDirection direction = TextDirection.ltr,
  double scale = 1,
  VoidCallback? onTap,
}) => MaterialApp(
  theme: AppTheme.themeFor('default', brightness),
  home: MediaQuery(
    data: MediaQueryData(
      textScaler: TextScaler.linear(scale),
      disableAnimations: reduce,
      accessibleNavigation: accessible,
    ),
    child: Directionality(
      textDirection: direction,
      child: TickerMode(
        enabled: tick,
        child: Material(
          child: Center(
            child: SizedBox(
              width: 48,
              height: compact ? 48 : 76,
              child: CalendarDate(
                date: date,
                marked: true,
                selected: selected,
                compact: compact,
                onTap: onTap ?? () {},
              ),
            ),
          ),
        ),
      ),
    ),
  ),
);

void main() {
  setUp(() {
    final level = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = level);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'ink and lettering share one crisp front, target and reading position: ${brightness.name}',
      (t) async {
        final semantics = t.ensureSemantics();
        try {
          var taps = 0;
          Widget view(bool selected) => chip(
            selected,
            brightness: brightness,
            onTap: () => taps++,
            compact: true,
            scale: 2,
            direction: TextDirection.rtl,
          );
          await t.pumpWidget(view(false));
          final cell = find.byType(CalendarDate);
          final hit = t.getRect(cell);
          Finder label(Key face) => find.descendant(
            of: find.byKey(face),
            matching: find.text('${date.day}'),
          );
          Finder foreground() => find.descendant(
            of: cell,
            matching: find.byWidgetPredicate(
              (w) => w is ClipRRect && w.clipper != null,
            ),
          );
          await t.pumpWidget(view(true));
          await t.pump(const Duration(milliseconds: 32));
          expect(foreground(), findsOneWidget);
          final clip = t.widget<ClipRRect>(foreground()).clipper!;
          final faceSize = t.getSize(foreground());
          final rect = clip.getClip(faceSize).outerRect;
          expect(rect.width, inExclusiveRange(0, faceSize.width));
          expect(rect.height, inExclusiveRange(0, faceSize.height));
          expect(
            (rect.center - faceSize.center(Offset.zero)).distance,
            lessThan(.000001),
          );
          expect(t.getRect(label(activeFace)), t.getRect(label(restFace)));
          expect(t.getRect(cell), hit);
          final cs = Theme.of(t.element(cell)).colorScheme;
          expect(t.widget<Text>(label(activeFace)).style!.color, cs.onPrimary);
          expect(t.widget<Text>(label(restFace)).style!.color, cs.onSurface);
          expect(
            find.semantics.byLabel('${longDate(date)}, есть записи'),
            findsOneWidget,
          );
          await t.tapAt(hit.center);
          expect(taps, 1);
          await t.pumpAndSettle();
          expect(find.byKey(restFace), findsNothing);
          expect(find.byKey(activeFace), findsOneWidget);
          expect(t.takeException(), isNull);
        } finally {
          semantics.dispose();
        }
      },
    );
  }

  for (final selected in [false, true]) {
    testWidgets(
      'date marker paints every palette sample without restarting its width: selected=$selected',
      (t) async {
        final light = AppTheme.themeFor('default', Brightness.light);
        final dark = AppTheme.themeFor('default', Brightness.dark);
        final otherDay = addDays(studyDay(), 10);
        final face = find.byKey(selected ? activeFace : restFace);
        // The RenderDecoratedBox is the actual paint primitive, not the
        // decoration target held by an implicit animation widget.
        final dot = find.descendant(
          of: face,
          matching: find.byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is BoxDecoration &&
                (w.decoration as BoxDecoration).borderRadius ==
                    BorderRadius.circular(2),
          ),
        );
        Widget view(ThemeData sample, bool marked) => MaterialApp(
          home: Theme(
            data: sample,
            child: Center(
              child: SizedBox(
                width: 48,
                height: 76,
                child: CalendarDate(
                  date: otherDay,
                  selected: selected,
                  marked: marked,
                  onTap: () {},
                ),
              ),
            ),
          ),
        );
        Future<List<double>> sample({required bool palette}) async {
          await t.pumpWidget(const SizedBox());
          await t.pumpWidget(view(light, false));
          expect(t.getSize(dot).width, 0);
          final sizes = <double>[];
          for (final marked in [true, false]) {
            var previous = marked ? 0.0 : 4.0;
            for (var i = 0; i <= 16; i++) {
              final fraction = marked ? i / 16 : 1 - i / 16;
              final theme = palette
                  ? ThemeData.lerp(light, dark, fraction)
                  : light;
              await t.pumpWidget(view(theme, marked));
              await t.pump(const Duration(milliseconds: 16));
              expect(dot, findsOneWidget);
              final decoration =
                  t.renderObject<RenderDecoratedBox>(dot).decoration
                      as BoxDecoration;
              final cs = Theme.of(t.element(dot)).colorScheme;
              expect(
                decoration.color,
                selected ? cs.onPrimary : cs.primary,
                reason: 'actual paint at palette frame $i, marked=$marked',
              );
              final size = t.getSize(dot);
              expect(size.height, 4);
              expect(
                size.width,
                marked
                    ? inInclusiveRange(previous, 4)
                    : inInclusiveRange(0, previous),
              );
              previous = size.width;
              sizes.add(size.width);
            }
            expect(previous, marked ? 4 : 0);
          }
          await t.pumpAndSettle();
          expect(t.hasRunningAnimations, isFalse);
          return sizes;
        }

        final staticWidths = await sample(palette: false);
        final paletteWidths = await sample(palette: true);
        expect(paletteWidths, staticWidths);
      },
    );
  }

  testWidgets(
    'a held date stays inside its painted capsule without shrinking the touch target',
    (t) async {
      var taps = 0;
      await t.pumpWidget(chip(false, onTap: () => taps++));
      final cell = find.byType(CalendarDate);
      final full = t.getRect(cell);
      final face = t.getRect(find.byKey(restFace));
      expect(face.height, lessThan(full.height));
      final g = await t.startGesture(full.center);
      await t.pump(const Duration(milliseconds: 140));
      await t.pump(const Duration(milliseconds: 140));
      expect(t.getRect(find.byKey(const ValueKey('date-touch-state'))), face);
      expect(t.getRect(cell), full);
      expect(taps, 0);
      await g.up();
      await t.pumpAndSettle();
      expect(taps, 1);
      expect(find.byKey(const ValueKey('date-touch-state')), findsNothing);
      expect(t.getRect(cell), full);
    },
  );

  testWidgets(
    'retargeting keeps the exact frontier; accessibility and silenced tabs settle at once',
    (t) async {
      Finder mask() =>
          find.byWidgetPredicate((w) => w is ClipRRect && w.clipper != null);
      double width() {
        final f = mask();
        return t
            .widget<ClipRRect>(f)
            .clipper!
            .getClip(t.getSize(f))
            .outerRect
            .width;
      }

      await t.pumpWidget(chip(false));
      await t.pumpWidget(chip(true));
      await t.pump(const Duration(milliseconds: 44));
      final before = width();
      await t.pumpWidget(chip(false));
      expect(width(), closeTo(before, .001));
      await t.pump(const Duration(milliseconds: 20));
      expect(width(), inExclusiveRange(0, before));
      await t.pumpWidget(chip(true, accessible: true));
      expect(mask(), findsNothing);
      expect(find.byKey(activeFace), findsOneWidget);
      await t.pumpWidget(chip(false, reduce: true));
      expect(find.byKey(activeFace), findsNothing);
      await t.pumpWidget(chip(true, tick: false));
      expect(mask(), findsNothing);
      expect(find.byKey(activeFace), findsOneWidget);
      await t.pumpAndSettle();
      expect(t.hasRunningAnimations, isFalse);
    },
  );
}
