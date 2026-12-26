import 'package:flutter/rendering.dart' show RenderDecoratedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/stats.dart';
import 'package:journal/ui/absences/absence_heatmap.dart';
import 'package:journal/ui/grades/grade_wash.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/palette_motion.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/tasks/task_tile.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _frame = Duration(microseconds: 16667);
const _wash = ValueKey('visible-wash');
final _month = DateTime(2024, 6);
final _day = DateTime(2024, 6, 12);
final _grades = [
  Grade(id: 'spark-probe', subject: 'Алгебра', value: 8, date: _day),
];

enum _Probe { distribution, spark, wash, due, heat }

Widget _screen(Brightness mode, Widget child, {bool quiet = false}) =>
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: quiet),
        child: PaletteMotion(
          target: AppTheme.themeFor('default', mode),
          duration: quiet ? Duration.zero : const Duration(milliseconds: 400),
          child: Scaffold(
            body: Center(child: SizedBox(width: 350, child: child)),
          ),
        ),
      ),
    );

Future<AppStore> _store(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  addTearDown(store.dispose);
  return store;
}

Absence _record() => Absence(
  id: 'calendar-probe',
  date: _day,
  lesson: 1,
  subject: 'Алгебра',
  hours: 2,
);
Finder _sem(String prefix) => find.byWidgetPredicate(
  (widget) =>
      widget is Semantics && (widget.properties.label ?? '').startsWith(prefix),
);
Finder _decoration(Finder ancestor) =>
    find.descendant(of: ancestor, matching: find.byType(DecoratedBox)).first;
Finder _dayRow() => _sem('12-е число,');
Finder _heat() => _decoration(_dayRow());

Decoration _rendered(WidgetTester t, Finder f) =>
    t.renderObject<RenderDecoratedBox>(f).decoration;
double _lag(Color a, Color b) =>
    [
      (a.r - b.r).abs(),
      (a.g - b.g).abs(),
      (a.b - b.b).abs(),
      (a.a - b.a).abs(),
    ].reduce((x, y) => x > y ? x : y) *
    255;

void main() {
  for (final probe in _Probe.values) {
    testWidgets(
      'Records: ${probe.name} paints the live global sample, no second tint clock',
      (t) async {
        final store = await _store(t);
        store.saveAbsence(_record().copyWith(hours: 1));
        store.saveAbsence(
          Absence(
            id: 'calendar-max',
            date: DateTime(2024, 6, 14),
            lesson: 2,
            subject: 'Алгебра',
            hours: 2,
          ),
        );
        final task = Task(
          id: 'due-probe',
          text: 'Повторить правило',
          due: addDays(today(), -1),
        );
        final widget = switch (probe) {
          _Probe.distribution => GradesHero(stats: GradeStats.of(_grades)),
          _Probe.spark => Spark(grades: _grades),
          _Probe.wash => Builder(
            builder: (context) => GradeWash(
              background: gradeTone(context, 8).bg,
              foreground: gradeTone(context, 8).fg,
              builder: (_, background, ink) => DecoratedBox(
                key: _wash,
                decoration: BoxDecoration(color: background),
                child: Text('Отметка', style: TextStyle(color: ink)),
              ),
            ),
          ),
          _Probe.due => TaskSummary(task: task, store: store),
          _Probe.heat => AbsenceHeatmap(
            store: store,
            initialMonth: _month,
            animateEntrance: false,
          ),
        };
        await t.pumpWidget(_screen(Brightness.light, widget));
        await t.pumpAndSettle();
        final box = switch (probe) {
          _Probe.distribution => _decoration(_sem('Отметка 8,')),
          _Probe.spark => _decoration(
            find.byKey(const ValueKey('spark-probe')),
          ),
          _Probe.wash => find.byKey(_wash),
          _Probe.due => find.byKey(const ValueKey('task-due-due-probe')),
          _Probe.heat => _heat(),
        };
        expect(box, findsOneWidget);
        var maxLag = 0.0;
        final surfaceSamples = <int>{};
        void sample() {
          final ctx = t.element(box);
          surfaceSamples.add(ctx.cs.surface.toARGB32());
          final expected = switch (probe) {
            _Probe.distribution => gradeChartFill(
              ctx,
              8,
              background: ctx.cs.surfaceContainerHigh,
            ),
            _Probe.spark => gradeChartFill(
              ctx,
              8,
              background: journalGroupRow(ctx.cs),
            ),
            _Probe.wash => gradeTone(ctx, 8).bg,
            _Probe.due => dueTone(ctx, task).bg,
            // One hour against a maximum of two: calendar intensity = .625.
            _Probe.heat => Color.lerp(
              ctx.cs.surfaceContainerLow,
              absenceTone(ctx, excused: false).bg,
              .52 + .48 * .625,
            )!,
          };
          final actual = switch (_rendered(t, box)) {
            BoxDecoration d => d.color!,
            ShapeDecoration d => d.color!,
            _ => throw StateError('Expected records decoration'),
          };
          final lag = _lag(actual, expected);
          if (lag > maxLag) maxLag = lag;
        }

        sample();
        await t.pumpWidget(_screen(Brightness.dark, widget));
        for (var i = 0; i < 32; i++) {
          await t.pump(_frame);
          sample();
        }
        expect(
          surfaceSamples.length,
          greaterThan(8),
          reason:
              'Must sample an actual palette flight, not an instant toggle.',
        );
        // ignore: avoid_print
        print(
          '${probe.name}: ${surfaceSamples.length} palette samples; maximum RGBA channel lag = $maxLag',
        );
        expect(
          maxLag,
          lessThan(.001),
          reason: 'Max painted RGBA channel lag (0–255): $maxLag',
        );
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  for (final calm in [false, true]) {
    testWidgets(
      'Heatmap: data retains its own timing through palette/Reduce: calm=$calm',
      (t) async {
        final original = Motion.level;
        addTearDown(() => Motion.level = original);
        Motion.level = calm ? 1 : 0;
        final store = await _store(t);
        Widget heat() => AbsenceHeatmap(
          store: store,
          initialMonth: _month,
          recordsToken: store.absencesVersion,
          animateEntrance: false,
        );
        await t.pumpWidget(_screen(Brightness.light, heat()));
        await t.pumpAndSettle();
        final initial = t.getSize(_heat()).height;
        final ink = find.descendant(
          of: _dayRow(),
          matching: find.byType(InkWell),
        );
        final identity = t.element(ink);
        store.saveAbsence(_record());
        await t.pumpWidget(_screen(Brightness.dark, heat()));
        expect(t.getSize(_heat()).height, closeTo(initial, .001));
        await t.pump(const Duration(milliseconds: 28));
        final mid = t.getSize(_heat()).height;
        expect(mid, greaterThan(initial));
        expect(
          ((_rendered(t, _heat()) as ShapeDecoration).color!).a,
          inExclusiveRange(0.0, 1.0),
        );
        // At 150 ms the 147 ms calm data tween has finished, while the
        // expressive 210 ms tween is still live. The 400 ms palette overlaps both.
        await t.pump(const Duration(milliseconds: 122));
        final alpha = ((_rendered(t, _heat()) as ShapeDecoration).color!).a;
        expect(alpha, calm ? equals(1.0) : inExclusiveRange(0.0, 1.0));
        await t.pumpWidget(_screen(Brightness.dark, heat(), quiet: true));
        final end = t.getSize(_heat()).height;
        expect(end, greaterThan(mid));
        expect(((_rendered(t, _heat()) as ShapeDecoration).color!).a, 1);
        expect(identical(t.element(ink), identity), isTrue);
        await t.pumpWidget(_screen(Brightness.dark, heat()));
        await t.pump(_frame);
        expect(t.getSize(_heat()).height, end);
        expect(identical(t.element(ink), identity), isTrue);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
