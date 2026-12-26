import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/absences/absence_heatmap.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/absences/absence_limit.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/components/overview.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/grades/grade_wash.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/grades/subject_page.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:journal/ui/kit/animation/selection_mark.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:journal/ui/tasks/task_tile.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RouteProbe extends NavigatorObserver {
  int pushes = 0;
  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) => pushes++;
}

void main() {
  testWidgets(
    'Repeated subject callback before a frame pushes only one route',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.saveGrade(
        Grade(id: 'route-grade', subject: 'Алгебра', value: 8, date: today()),
      );
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(393, 852);
      addTearDown(t.view.reset);
      final observer = _RouteProbe();
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('auto', Brightness.light),
          navigatorObservers: [observer],
          builder: (_, navigator) => StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            child: navigator!,
          ),
          home: const Scaffold(body: GradesPage()),
        ),
      );
      await t.pumpAndSettle();
      final card = find
          .ancestor(of: find.byType(Spark), matching: find.byType(SegmentCard))
          .first;
      final open = t.widget<SegmentCard>(card).onTap!;
      final before = observer.pushes;
      open();
      open();
      await t.pumpAndSettle();
      expect(observer.pushes, before + 1);
      expect(find.byType(SubjectPage, skipOffstage: false), findsOneWidget);
      final nav = t.state<NavigatorState>(find.byType(Navigator));
      nav.pop();
      await t.pumpAndSettle();
      expect(find.byType(SubjectPage, skipOffstage: false), findsNothing);
      final reopened = t.widget<SegmentCard>(card).onTap!;
      reopened();
      await t.pumpAndSettle();
      expect(observer.pushes, before + 2);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );

  testWidgets('Spark retargets from its painted height, resize snaps width', (
    tester,
  ) async {
    const id = 'edited';
    final probe = find.byKey(const ValueKey(id));
    Widget screen(int grade, {double width = 300, bool reduce = false}) {
      final values = [
        Grade(
          id: id,
          date: DateTime(2026, 9),
          subject: 'Алгебра',
          value: grade,
        ),
        Grade(
          id: 'stable',
          date: DateTime(2026, 9, 2),
          subject: 'Алгебра',
          value: 6,
        ),
      ];
      return MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduce),
          child: Center(
            child: SizedBox(
              width: width,
              child: Spark(
                grades: values,
                height: 34,
                spread: true,
                barWidth: 40,
              ),
            ),
          ),
        ),
      );
    }

    await tester.pumpWidget(screen(2));
    await tester.pumpAndSettle();
    final y0 = tester.getSize(probe).height;
    await tester.pumpWidget(screen(10));
    await tester.pump(const Duration(milliseconds: 50));
    final y1 = tester.getSize(probe).height;
    expect(y1, inExclusiveRange(y0, 34));
    await tester.pumpWidget(screen(1, width: 100));
    expect(tester.getSize(probe).height, closeTo(y1, .001));
    expect(tester.getSize(probe).width, closeTo(36, .001));
    await tester.pumpWidget(screen(1, width: 100, reduce: true));
    expect(tester.getSize(probe).height, 7);
    expect(tester.takeException(), isNull);
  });

  for (final offstage in [false, true]) {
    testWidgets(
      'ValuePill snaps a running value and tone together: hidden=$offstage',
      (t) async {
        Widget screen(int value, {bool snap = false}) => MaterialApp(
          home: MediaQuery(
            data: MediaQueryData(disableAnimations: snap && !offstage),
            child: TickerMode(
              enabled: !snap || !offstage,
              child: ValuePill(
                tone: value == 4
                    ? const Tone(Colors.white, Colors.black)
                    : const Tone(Colors.black, Colors.white),
                child: AnimatedNumber(
                  value: value.toDouble(),
                  format: (v) => '${v.round()}',
                ),
              ),
            ),
          ),
        );
        final pill = find.byType(ValuePill);
        Color fill() =>
            (t
                        .widget<Container>(
                          find
                              .descendant(
                                of: pill,
                                matching: find.byType(Container),
                              )
                              .first,
                        )
                        .decoration
                    as BoxDecoration)
                .color!;
        Text digit() => t.widget<Text>(
          find.descendant(of: pill, matching: find.byType(Text)),
        );
        await t.pumpWidget(screen(4));
        await t.pumpAndSettle();
        expect(fill(), Colors.white);
        expect(digit().data, '4');
        await t.pumpWidget(screen(10));
        await t.pump(const Duration(milliseconds: 60));
        expect(fill(), isNot(Colors.black));
        expect(digit().data, isNot('10'));
        await t.pumpWidget(screen(10, snap: true));
        expect(fill(), Colors.black);
        expect(digit().data, '10');
        expect(digit().style!.color, Colors.white);
        await t.pumpWidget(screen(10));
        await t.pump(const Duration(milliseconds: 60));
        expect(fill(), Colors.black);
        expect(digit().data, '10');
        expect(digit().style!.color, Colors.white);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('Grade wash never paints squint-to-read text during reversal', (
    tester,
  ) async {
    Color fill = Colors.white;
    Color ink = Colors.black;
    Widget screen(bool dark, {bool reduced = false}) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: GradeWash(
          background: dark ? Colors.black : Colors.white,
          foreground: dark ? Colors.white : Colors.black,
          builder: (_, background, foreground) {
            fill = background;
            ink = foreground;
            return ColoredBox(color: fill);
          },
        ),
      ),
    );
    await tester.pumpWidget(screen(false));
    await tester.pumpAndSettle();
    await tester.pumpWidget(screen(true));
    for (var i = 0; i < 10; i++) {
      if (i == 4) {
        final before = fill;
        await tester.pumpWidget(screen(false));
        expect(fill, before);
      }
      await tester.pump(const Duration(milliseconds: 12));
      final light = [fill.computeLuminance(), ink.computeLuminance()]..sort();
      expect(
        (light.last + .05) / (light.first + .05),
        greaterThanOrEqualTo(4.5),
      );
    }
    await tester.pumpWidget(screen(true, reduced: true));
    expect((fill, ink), (Colors.black, Colors.white));
  });

  testWidgets('Grade preview keeps the glyph still through interrupted picks', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // An edited record already has its subject and does not consult the schedule.
    final g = Grade(
      id: 'test-grade',
      subject: 'Алгебра',
      date: DateTime(2026, 9),
      value: 4,
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              child: const Text('Открыть'),
              onPressed: () => showGradeSheet(context, edit: g),
            ),
          ),
        ),
        builder: (context, navigator) => StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: navigator!,
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    final seal = find.byKey(const ValueKey('grade-seal-strain'));
    double axis() => tester.widget<Transform>(seal).transform.entry(0, 0);
    final pos = tester.getCenter(seal);
    expect(axis(), 1);
    void pick(int v) =>
        tester.widget<GradePad>(find.byType(GradePad)).onChanged(v);
    pick(10);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 35));
    final moving = axis();
    expect(moving, inExclusiveRange(1.0, 1.0551));
    expect(tester.getCenter(seal), pos);
    pick(1);
    await tester.pump();
    expect(axis(), closeTo(moving, .0001));
    await tester.pumpAndSettle();
    expect(axis(), 1);
    expect(tester.getCenter(seal), pos);
    expect(store.grades, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  for (final mode in Brightness.values) {
    testWidgets(
      'One task stamp clock, stable target and readable due ink: $mode',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final due = addDays(today(), 1);
        final surface = mode == Brightness.light ? Colors.white : Colors.black;
        Widget frame(bool done, {bool reduced = false}) {
          final task = Task(
            id: 'sample',
            text: 'Повторить правило',
            due: due,
            done: done,
          );
          return MaterialApp(
            theme: AppTheme.themeFor('auto', mode),
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: Scaffold(
                body: Material(
                  color: surface,
                  child: TaskSummary(
                    task: task,
                    store: store,
                    highlighted: !done,
                  ),
                ),
              ),
            ),
          );
        }

        final transform = find.byKey(const ValueKey('task-stamp-sample'));
        final dueBox = find.byKey(const ValueKey('task-due-sample'));
        double width() =>
            tester.widget<Transform>(transform).transform.entry(0, 0);
        void contrast() {
          final stampFill =
              (tester
                          .widget<DecoratedBox>(
                            find.descendant(
                              of: transform,
                              matching: find.byType(DecoratedBox),
                            ),
                          )
                          .decoration
                      as BoxDecoration)
                  .color!;
          final stroke = find.descendant(
            of: find.byType(TaskCheck),
            matching: find.byType(SelectionMark),
          );
          if (stroke.evaluate().isNotEmpty) {
            final levels = [
              tester.widget<SelectionMark>(stroke).color.computeLuminance(),
              Color.alphaBlend(stampFill, surface).computeLuminance(),
            ]..sort();
            expect(
              (levels.last + .05) / (levels.first + .05),
              greaterThanOrEqualTo(3),
              reason: 'Не показывать слабоконтрастную галочку',
            );
          }
          final decoration =
              tester.widget<DecoratedBox>(dueBox).decoration as BoxDecoration;
          final ink = tester.widget<Text>(find.text('Завтра')).style!.color!;
          final values = [
            ink.computeLuminance(),
            Color.alphaBlend(decoration.color!, surface).computeLuminance(),
          ]..sort();
          expect(
            (values.last + .05) / (values.first + .05),
            greaterThanOrEqualTo(4.5),
          );
        }

        await tester.pumpWidget(frame(false));
        await tester.pumpAndSettle();
        expect(tester.getSize(find.byType(TaskCheck)), const Size(48, 48));
        final row = tester.getRect(find.byType(TaskCheck));
        expect(width(), 1);
        await tester.pumpWidget(frame(true));
        await tester.pump(const Duration(milliseconds: 32));
        final moving = width();
        expect(moving, inExclusiveRange(1.0, 1.056));
        contrast();
        await tester.pumpWidget(frame(false));
        expect(width(), closeTo(moving, .00001));
        for (var i = 0; i < 8; i++) {
          await tester.pump(const Duration(milliseconds: 12));
          contrast();
          final current = tester.getRect(find.byType(TaskCheck));
          expect(current.size, row.size);
          expect(current.left, row.left);
          // The approved outlined vs filled deadline label differs by a
          // 1dp border. No movement beyond that pre-existing layout delta.
          expect((current.top - row.top).abs(), lessThanOrEqualTo(1.001));
        }
        await tester.pumpWidget(frame(true, reduced: true));
        expect(width(), 1);
        contrast();
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        store.dispose();
      },
    );
  }

  for (final absences in [false, true]) {
    testWidgets(
      'A mode switch never hides or duplicates rows: absences=$absences',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final date = DateTime(2026, 9);
        store.saveGrade(
          Grade(id: 'journal-grade', subject: 'Алгебра', value: 8, date: date),
        );
        store.saveAbsence(
          Absence(
            id: 'journal-absence',
            subject: 'Алгебра',
            hours: 2,
            lesson: 1,
            date: date,
          ),
        );
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('auto', Brightness.light),
            builder: (_, navigator) => StoreScope(
              store: store,
              repo: ScheduleRepo(store),
              child: navigator!,
            ),
            home: Scaffold(
              body: absences ? const AbsencesPage() : const GradesPage(),
            ),
          ),
        );
        await t.pumpAndSettle();
        final initialReserves = t
            .widgetList<ReserveGauge>(
              find.descendant(
                of: find.byType(LimitCounters),
                matching: find.byType(ReserveGauge),
              ),
            )
            .map((g) => g.fraction)
            .toList();
        final summary = find.byType(GradesHero);
        final start = absences ? null : t.getRect(summary);
        final element = absences ? null : t.element(summary);
        final anchor = find.byKey(
          ValueKey(absences ? 'a-journal-absence' : 'g-journal-grade'),
        );
        // Both views move content, never the outer surface or swipe shell.
        final presence = find.descendant(
          of: anchor,
          matching: find.byType(RecordModeRow),
        );
        final choose = t
            .widget<ExpressiveSwitch<int>>(find.byType(ExpressiveSwitch<int>))
            .onChanged;
        double dx() => t
            .widget<Transform>(
              find
                  .descendant(of: presence, matching: find.byType(Transform))
                  .first,
            )
            .transform
            .entry(0, 3);
        void readable() {
          expect(anchor, findsOneWidget);
          expect(presence, findsOneWidget);
          final surface = find
              .ancestor(of: anchor, matching: find.byType(JournalGroupRow))
              .first;
          expect(t.widget<JournalGroupRow>(surface).ownsSurface, isTrue);
          expect(
            find.descendant(of: surface, matching: find.byType(Material)),
            findsOneWidget,
          );
          expect(
            find.ancestor(
              of: anchor,
              matching: find.byType(SliverFadeTransition),
            ),
            findsNothing,
          );
          final fades = find.descendant(
            of: presence,
            matching: find.byType(FadeTransition),
          );
          final ancestors = find.ancestor(
            of: presence,
            matching: find.byType(FadeTransition),
          );
          for (final f in [
            ...t.widgetList<FadeTransition>(fades),
            ...t.widgetList<FadeTransition>(ancestors),
          ]) {
            expect(
              f.opacity.value,
              1,
              reason: 'Existing records must be readable from the first frame.',
            );
          }
          if (!absences) {
            expect(t.element(summary), same(element));
            expect(t.getRect(summary), start);
          }
        }

        choose(1);
        await t.pump();
        readable();
        final shell = t.getRect(anchor);
        await t.pump(const Duration(milliseconds: 32));
        expect(t.getRect(anchor), shell);
        expect(
          t
              .widget<Transform>(
                find
                    .descendant(of: presence, matching: find.byType(Transform))
                    .first,
              )
              .transformHitTests,
          isFalse,
        );
        final moving = dx();
        expect(moving, inExclusiveRange(0.0, 4.0));
        readable();
        choose(0);
        await t.pump();
        expect(anchor, findsNothing);
        if (absences) {
          final counters = find.byType(LimitCounters);
          expect(counters, findsOneWidget);
          expect(
            find.descendant(of: counters, matching: find.byType(Appear)),
            findsNothing,
          );
          final actual = t
              .widgetList<ReserveGauge>(
                find.descendant(
                  of: counters,
                  matching: find.byType(ReserveGauge),
                ),
              )
              .map((g) => g.fraction)
              .toList();
          // Returning to already shown data cannot replay a false zero.
          expect(initialReserves, hasLength(2));
          expect(actual, orderedEquals(initialReserves));
        }
        choose(1);
        await t.pump();
        readable();
        expect(dx(), closeTo(moving, .0001));
        await t.pumpAndSettle();
        readable();
        expect(dx(), 0);

        // Only a genuinely new record may reveal itself. Switching away and
        // back inside FreshTracker's time window must not replay that reveal.
        final next = date.add(const Duration(days: 1));
        if (absences) {
          store.saveAbsence(
            Absence(
              id: 'inserted',
              subject: 'Алгебра',
              hours: 2,
              lesson: 1,
              date: next,
            ),
          );
        } else {
          store.saveGrade(
            Grade(id: 'inserted', subject: 'Алгебра', value: 7, date: next),
          );
        }
        await t.pump();
        final fresh = absences
            ? find.descendant(
                of: find.byKey(const ValueKey('a-inserted')),
                matching: find.byType(Reveal),
              )
            : find.byKey(const ValueKey('gr-inserted'));
        expect(t.widget<Reveal>(fresh).animate, isTrue);
        choose(0);
        await t.pump();
        choose(1);
        await t.pump();
        expect(t.widget<Reveal>(fresh).animate, isFalse);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        store.dispose();
      },
    );
  }

  for (final direction in TextDirection.values) {
    testWidgets(
      'Rapid month turns keep one opaque, interactive month: $direction',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final visits = <DateTime>[];
        const start = 6;
        await tester.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: SingleChildScrollView(
                  child: AbsenceHeatmap(
                    store: store,
                    initialMonth: DateTime(2024, start),
                    onMonthChanged: visits.add,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final probe = find.byKey(const ValueKey('absence-calendar-travel'));
        double dx() => tester.widget<Transform>(probe).transform.entry(0, 3);
        await tester.tap(find.byTooltip('Предыдущий месяц'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 40));
        final previous = dx();
        expect(previous.abs(), inExclusiveRange(0.0, 5.0));
        expect(previous.isNegative, direction == TextDirection.ltr);
        await tester.tap(find.byTooltip('Следующий месяц'));
        await tester.pump();
        expect(dx(), closeTo(previous, .0001));
        expect(find.byKey(const ValueKey('2024-5')), findsNothing);
        expect(find.byKey(const ValueKey('2024-6')), findsOneWidget);
        expect(
          find.descendant(of: probe, matching: find.byType(FadeTransition)),
          findsNothing,
        );
        await tester.pumpAndSettle();
        expect(dx(), 0);
        expect(visits.map((m) => m.month), orderedEquals([5, 6]));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        store.dispose();
      },
    );
  }
}
