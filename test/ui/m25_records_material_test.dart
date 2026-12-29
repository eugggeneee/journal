import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart'
    show RenderDecoratedBox, RenderRepaintBoundary;
import 'package:flutter/services.dart' show FontLoader, rootBundle;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/grade_balance.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absence_heatmap.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/goal_card.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/components/empty_records.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/tasks/task_tile.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _date = DateTime(2024, 6, 12);
const _ink = ValueKey('grade-seal-contour');
const _session = ValueKey('session');
const _stage = ValueKey('records-stage');
const _proof = String.fromEnvironment('M25_RECORDS_PROOF');

Future<AppStore> _store(WidgetTester t) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  addTearDown(store.dispose);
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(393, 852);
  addTearDown(t.view.reset);
  return store;
}

Widget _screen(
  AppStore store,
  Widget child, {
  bool quiet = false,
  bool rtl = false,
}) => RepaintBoundary(
  key: _stage,
  child: MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: AppTheme.themeFor('auto', Brightness.light),
    builder: (context, navigator) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: quiet),
      child: Directionality(
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        child: StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: navigator!,
        ),
      ),
    ),
    home: Scaffold(body: child),
  ),
);

Future<void> _capture(WidgetTester t, String name) async {
  if (_proof.isEmpty) return;
  await t.runAsync(() async {
    final image = await t
        .renderObject<RenderRepaintBoundary>(find.byKey(_stage))
        .toImage(pixelRatio: 1.5);
    try {
      final buffer = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final directory = Directory(_proof)..createSync(recursive: true);
      File('${directory.path}/$name.png')
          .writeAsBytesSync(buffer.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

ShapeDecoration _dec(WidgetTester t, Finder f) =>
    t.renderObject<RenderDecoratedBox>(f).decoration as ShapeDecoration;

Set<int> _mask(ShapeBorder border) {
  final path = border.getOuterPath(const Rect.fromLTWH(0, 0, 60, 60));
  return {
    for (var y = 0; y < 60; y++)
      for (var x = 0; x < 60; x++)
        if (path.contains(Offset(x + .5, y + .5))) y * 60 + x,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (_proof.isEmpty) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final hz in [60, 120]) {
    final frame = Duration(microseconds: (1000000 / hz).round());
    testWidgets(
      'M25 $hz Hz: grade seal really changes contour; data stays live',
      (t) async {
        final store = await _store(t);
        final grade = Grade(
          id: 'countour-grade',
          subject: 'Алгебра',
          value: 4,
          date: _date,
        );
        store.saveGrade(grade);
        await t.pumpWidget(_screen(store, const GradesPage()));
        await t.pumpAndSettle();
        unawaited(
          showGradeSheet(t.element(find.byType(GradesPage)), edit: grade),
        );
        await t.pumpAndSettle();
        final seal = find.byKey(_ink);
        final rest = _mask(_dec(t, seal).shape);
        void choose(int n) =>
            t.widget<GradePad>(find.byType(GradePad)).onChanged(n);
        final area = t.getRect(find.byKey(const ValueKey('grade-seal-strain')));
        if (hz == 60) await _capture(t, 'grade-00');
        choose(9);
        await t.pump();
        expect(_mask(_dec(t, seal).shape), rest);
        for (var i = 0; i < hz ~/ 20; i++) {
          await t.pump(frame);
        }
        if (hz == 60) await _capture(t, 'grade-50');
        final mid = _mask(_dec(t, seal).shape);
        expect(
          rest.difference(mid).length + mid.difference(rest).length,
          greaterThan(25),
        );
        final glyph = find.bySemanticsLabel('Отметка 9');
        expect(glyph, findsWidgets);
        choose(3);
        await t.pump();
        expect(_mask(_dec(t, seal).shape), mid);
        expect(find.bySemanticsLabel('Отметка 3'), findsWidgets);
        expect(
          t.getRect(find.byKey(const ValueKey('grade-seal-strain'))),
          area,
        );
        await t.pumpAndSettle();
        expect(_mask(_dec(t, seal).shape), rest);
        if (hz == 60) await _capture(t, 'grade-rest');
        await t.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('M25 $hz Hz: heatmap retains derivative on immediate Undo', (
      t,
    ) async {
      final store = await _store(t);
      Widget scene({bool quiet = false}) => _screen(
        store,
        AbsenceHeatmap(
          store: store,
          initialMonth: _date,
          animateEntrance: false,
          recordsToken: store.absencesVersion,
        ),
        quiet: quiet,
      );
      await t.pumpWidget(scene());
      await t.pumpAndSettle();
      final cell = find.byWidgetPredicate(
        (w) =>
            w is Semantics &&
            (w.properties.label ?? '').startsWith('12-е число,'),
      );
      final ink = find
          .descendant(of: cell, matching: find.byType(DecoratedBox))
          .first;
      final gesture = find.descendant(of: cell, matching: find.byType(InkWell));
      final identity = t.element(gesture);
      double height() => t.getSize(ink).height;
      final initial = height();
      final a = Absence(
        id: '12',
        date: _date,
        lesson: 1,
        subject: 'Алгебра',
        hours: 2,
      );
      store.saveAbsence(a);
      await t.pumpWidget(scene());
      await t.pump(frame * (hz ~/ 20));
      final curve = (_dec(t, ink).shape as RoundedRectangleBorder).borderRadius
          .resolve(TextDirection.ltr);
      expect(curve.topLeft.x, greaterThan(curve.topRight.x));
      const probe = Duration(microseconds: 400);
      final before = height();
      await t.pump(probe);
      final reversal = height();
      expect(reversal, greaterThan(before));
      store.deleteAbsence(a.id);
      await t.pumpWidget(scene());
      expect(height(), closeTo(reversal, 1e-8));
      await t.pump(probe);
      final after = height();
      // Same tangent, not a second ease-in that freezes or jumps backward.
      expect((after - reversal) / (reversal - before), closeTo(1, .05));
      expect(t.widget<InkWell>(gesture).onTap, isNull);
      await t.pumpWidget(scene(quiet: true));
      expect(height(), initial);
      expect(identical(t.element(gesture), identity), isTrue);
      expect(_dec(t, ink).color, isNull);
      await t.pumpWidget(scene());
      await t.pump(frame);
      expect(height(), initial);
      await t.pumpWidget(const SizedBox.shrink());
    });

    testWidgets(
      'M25 $hz Hz: task changes silhouette without moving hit target',
      (t) async {
        final store = await _store(t);
        final task = Task(id: 'morph', text: 'Решить пример', due: _date);
        Widget scene(bool done, {bool quiet = false}) => _screen(
          store,
          Center(
            child: TaskCheck(
              task: task.copyWith(done: done),
              store: store,
            ),
          ),
          quiet: quiet,
        );
        await t.pumpWidget(scene(false));
        await t.pumpAndSettle();
        final outer = find.byType(TaskCheck);
        final stamp = find.descendant(
          of: find.byKey(const ValueKey('task-stamp-morph')),
          matching: find.byType(DecoratedBox),
        );
        BoxDecoration shape() =>
            t.renderObject<RenderDecoratedBox>(stamp).decoration
                as BoxDecoration;
        final target = t.getRect(outer);
        expect(shape().shape, BoxShape.circle);
        await t.pumpWidget(scene(true));
        await t.pump(frame);
        await t.pump(frame);
        final shoulder = shape().borderRadius!.resolve(TextDirection.ltr);
        expect(shoulder.topLeft.x + 2, lessThan(shoulder.topRight.x));
        expect(shoulder.topLeft, shoulder.bottomRight);
        await t.pumpWidget(scene(false));
        expect(shape().borderRadius!.resolve(TextDirection.ltr), shoulder);
        expect(t.getRect(outer), target);
        await t.pumpWidget(scene(true, quiet: true));
        expect(shape().shape, BoxShape.circle);
        expect(t.getRect(outer).size, const Size(48, 48));
        await t.pumpWidget(const SizedBox.shrink());
      },
    );

    testWidgets('M25 $hz Hz: chart shoulder bends inside real bar bounds', (
      t,
    ) async {
      final store = await _store(t);
      Widget scene(int value, {bool quiet = false}) => _screen(
        store,
        Center(
          child: SizedBox(
            width: 50,
            child: Spark(
              grades: [
                Grade(id: 'bar', subject: 'Алгебра', value: value, date: _date),
              ],
              height: 45,
              spread: true,
              barWidth: 42,
            ),
          ),
        ),
        quiet: quiet,
      );
      await t.pumpWidget(scene(3));
      await t.pumpAndSettle();
      final cap = find.descendant(
        of: find.byKey(const ValueKey('bar')),
        matching: find.byType(ClipPath),
      );
      final initial = t.getRect(cap);
      await t.pumpWidget(scene(10));
      await t.pump(frame * (hz ~/ 20));
      final mid = t.getRect(cap);
      expect(mid.bottom, closeTo(initial.bottom, .001));
      expect(mid.height, inExclusiveRange(initial.height, 45));
      final path = t.widget<ClipPath>(cap).clipper!.getClip(mid.size);
      expect(path.contains(Offset(mid.width - 1, 1)), isFalse);
      expect(path.contains(Offset(1, 1)), isTrue);
      expect(path.contains(Offset(mid.width - 1, mid.height - 1)), isTrue);
      await t.pumpWidget(scene(2));
      expect(t.getRect(cap), mid);
      await t.pumpWidget(scene(2, quiet: true));
      expect(t.widget<ClipPath>(cap).clipBehavior, Clip.none);
      expect(t.getRect(cap).height, closeTo(4 + 41 * .2, .001));
      await t.pumpWidget(const SizedBox.shrink());
    });
  }

  for (final rtl in [false, true]) {
    testWidgets(
      'M25 flag unfurls from the pole, one ink at every point: RTL=$rtl',
      (t) async {
        final store = await _store(t);
        store.setGoal('Алгебра', 8);
        Widget scene(int v, {bool quiet = false}) => _screen(
          store,
          Center(
            child: GoalCard(
              subject: 'Алгебра',
              balance: GradeBalance.current([v]),
              store: store,
            ),
          ),
          quiet: quiet,
          rtl: rtl,
        );
        await t.pumpWidget(scene(5));
        await t.pumpAndSettle();
        await t.pumpWidget(scene(9));
        await t.pump(const Duration(milliseconds: 44));
        final hollow = find
            .ancestor(
              of: find.byIcon(Icons.flag_outlined),
              matching: find.byType(ClipPath),
            )
            .first;
        final filled = find
            .ancestor(
              of: find.byIcon(Icons.flag_rounded),
              matching: find.byType(ClipPath),
            )
            .first;
        Path shape(Finder f) =>
            t.widget<ClipPath>(f).clipper!.getClip(const Size.square(23));
        final a = shape(filled), b = shape(hollow);
        for (var y = 0; y < 23; y++) {
          for (var x = 0; x < 23; x++) {
            final p = Offset(x + .25, y + .5);
            expect(a.contains(p), !b.contains(p));
          }
        }
        expect(a.contains(Offset(rtl ? 22.5 : .5, 11)), isTrue);
        await t.pumpWidget(scene(5, quiet: true));
        expect(find.byIcon(Icons.flag_rounded), findsNothing);
        expect(find.byIcon(Icons.flag_outlined), findsOneWidget);
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }

  testWidgets(
    'M25 first record and Undo keep one live page with continuous ink',
    (t) async {
      // This contour assertion exercises the original DecoratedBox motif.
      // Other variants deliberately use CustomPaint, not this shape.
      final previous = JournalArtwork.debugVariantOverride;
      JournalArtwork.debugVariantOverride = 0;
      addTearDown(() => JournalArtwork.debugVariantOverride = previous);
      final store = await _store(t);
      await t.pumpWidget(_screen(store, const GradesPage(key: _session)));
      await t.pumpAndSettle();
      expect(find.byType(EmptyRecordsPage), findsOneWidget);
      store.saveGrade(
        Grade(id: 'only', subject: 'Информатика', value: 8, date: _date),
      );
      await t.pump();
      expect(find.byType(EmptyRecordsPage), findsNothing);
      final motif = find
          .byWidgetPredicate(
            (w) =>
                w is DecoratedBox &&
                w.decoration is ShapeDecoration &&
                ((w.decoration as ShapeDecoration).color?.a ?? 0) > .07 &&
                ((w.decoration as ShapeDecoration).color?.a ?? 0) < .08,
          )
          .first;
      final rest = _mask(_dec(t, motif).shape);
      await t.pump(const Duration(milliseconds: 50));
      final mid = _mask(_dec(t, motif).shape);
      expect(
        rest.difference(mid).length + mid.difference(rest).length,
        greaterThan(10),
      );
      store.deleteGrade('only');
      await t.pump();
      expect(find.byType(EmptyRecordsPage), findsOneWidget);
      expect(find.byType(GradesHero), findsNothing);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    },
  );
}
