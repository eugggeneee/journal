import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show debugOnProfilePaint;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const lessons = [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'История', room: '201', teacher: 'А. Б.')],
  ),
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(
        subject: 'Основы бухгалтерского учёта',
        room: '301',
        teacher: 'Е. Д. Примеров',
      ),
      LessonEntry(
        subject: 'Технология программирования',
        room: '212',
        teacher: 'О. А. Примерова',
      ),
    ],
  ),
  LessonSlot(
    number: 3,
    entries: [
      LessonEntry(
        subject: 'Правоведение',
        room: '105',
        teacher: 'Ж. М. Примерова',
      ),
    ],
  ),
  LessonSlot(
    number: 4,
    entries: [LessonEntry(subject: 'Связь', room: '118', teacher: 'П. Л.')],
  ),
];
const bell = BellProfile(
  slots: {
    1: BellSlot(start: 500, end: 580),
    2: BellSlot(start: 590, end: 670, breakStart: 610, breakEnd: 620),
    3: BellSlot(start: 690, end: 770),
    4: BellSlot(start: 780, end: 860),
  },
);

Finder row(int i) => find.byKey(ValueKey('pult-row-$i'));
Finder act(int i) => find.byKey(ValueKey('pult-action-$i'));
FocusNode rowFocus(int i) =>
    FocusManager.instance.rootScope.descendants.singleWhere(
      (node) =>
          !node.skipTraversal &&
          node.canRequestFocus &&
          node.context?.findAncestorWidgetOfExactType<InkWell>()?.key ==
              ValueKey('pult-row-$i'),
    );
String? primaryRow() => FocusManager.instance.primaryFocus?.context
    ?.findAncestorWidgetOfExactType<InkWell>()
    ?.key
    .toString();

Finder item(int i) => find.byKey(ValueKey('pult-item-$i'));

class _Bench {
  _Bench(this.store);
  final AppStore store;
  final pumpView = ValueNotifier(0);
  DateTime now = DateTime(2026, 12, 22, 10, 15), date = DateTime(2026, 12, 22);
  List<LessonSlot> slots = lessons;
  bool cached = false;
  void update() {
    pumpView.value++;
  }
}

Future<_Bench> mount(
  WidgetTester t, {
  double width = 402,
  double scale = 1,
  bool reduced = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 874);
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('ИС-31');
  store.setBellProfile(kBellWeek, bell);
  final h = _Bench(store), repo = ScheduleRepo(store);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('auto', Brightness.dark),
      builder: (context, navi) => StoreScope(
        store: store,
        repo: repo,
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduced,
          ),
          child: navi!,
        ),
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: ValueListenableBuilder<int>(
            valueListenable: h.pumpView,
            builder: (context, _, x) => DayTimeline(
              store: store,
              slots: h.slots,
              date: h.date,
              now: h.now,
              cachedWarning: h.cached,
            ),
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return h;
}

void main() {
  for (final hz in [60, 120]) {
    testWidgets('Края пары следуют раскрытию без скачка при отмене, $hz Гц', (
      t,
    ) async {
      await mount(t);
      final frame = Duration(microseconds: (1000000 / hz).round());
      BorderRadius shape() => t
          .widget<Material>(
            find.descendant(of: item(2), matching: find.byType(Material)).first,
          )
          .borderRadius!
          .resolve(TextDirection.ltr);
      final rest = shape();
      await t.tap(row(2));
      await t.pump();
      expect(shape(), rest);
      await t.pump(frame * (hz ~/ 15));
      final mid = shape();
      expect(mid.bottomLeft.x, greaterThan(rest.bottomLeft.x + 3));
      expect(mid.bottomLeft.x, greaterThan(mid.bottomLeft.y));
      await t.tap(row(2));
      await t.pump();
      expect(shape(), mid);
      await t.pumpAndSettle();
      expect(shape(), rest);
      expect(t.hasRunningAnimations, isFalse);
    });
  }

  for (final hz in [60, 120]) {
    testWidgets(
      'Пара сохраняет часы и геометрию в момент нажатия и разворота, $hz Гц',
      (t) async {
        await mount(t);
        final clock = find.descendant(
          of: row(2),
          matching: find.textContaining('09:50–11:10'),
        );
        expect(clock, findsOneWidget);
        final original = t.getRect(clock);
        await t.tap(row(2));
        await t.pump();
        expect(clock, findsOneWidget);
        expect(t.getRect(clock), original);
        final step = Duration(microseconds: (1000000 / hz).round());
        await t.pump(step);
        expect(clock, findsOneWidget);
        await t.pump(step * (hz ~/ 15 - 1));
        final body = t.getRect(item(2));
        final header = t.getRect(row(2));
        await t.tap(row(2));
        await t.pump();
        expect(t.getRect(row(2)), header);
        expect(t.getRect(item(2)), body);
        await t.pumpAndSettle();
        expect(t.getRect(clock), original);
        expect(t.binding.transientCallbackCount, 0);
      },
    );
  }
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (f, p) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(f)..addFont(rootBundle.load(p))).load();
    }
  });
  for (final (width, scale, rm) in [(402.0, 1.0, false), (320.0, 2.0, true)]) {
    testWidgets(
      'Сгиб: повторный Enter не теряет фокус, единственная озвучка при $width ×$scale',
      (t) async {
        final handle = t.ensureSemantics();
        try {
          await mount(t, width: width, scale: scale, reduced: rm);
          expect(act(2), findsOneWidget);
          for (final i in [1, 2, 3]) {
            expect(
              t.getRect(row(i)).size.shortestSide,
              greaterThanOrEqualTo(48),
            );
            final data = t.getSemantics(row(i)).getSemanticsData();
            expect(data.hasAction(ui.SemanticsAction.tap), isTrue);
            expect(data.hasAction(ui.SemanticsAction.longPress), isTrue);
            expect(data.label, contains(lessons[i - 1].entries.first.subject));
          }
          await t.ensureVisible(row(3));
          final f = rowFocus(3);
          f.requestFocus();
          await t.pump();
          expect(primaryRow(), contains('pult-row-3'));
          for (final expanded in [true, false, true]) {
            await t.sendKeyEvent(LogicalKeyboardKey.enter);
            await t.pumpAndSettle();
            expect(primaryRow(), contains('pult-row-3'));
            expect(rowFocus(3), same(f));
            expect(act(3), expanded ? findsOneWidget : findsNothing);
            expect(
              find.semantics.byPredicate((node) {
                final data = node.getSemanticsData();
                return data.hasAction(ui.SemanticsAction.tap) &&
                    (data.label == 'Действия пары' ||
                        data.tooltip == 'Действия пары');
              }),
              expanded ? findsOne : findsNothing,
            );
            expect(row(3), findsOneWidget);
          }
          expect(t.takeException(), isNull);
        } finally {
          handle.dispose();
        }
      },
    );
  }

  for (final (width, scale) in [(402.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
      'Сгиб: исходящий и входящий размеры, реверс посреди анимации, нет idle тиков · $width ×$scale',
      (t) async {
        await mount(t, width: width, scale: scale);
        // Initial auto-focus is a fully expanded layout. This is the exact
        // geometry oracle, independent of how fast the spring arrives there.
        final expandedHeight = t.getSize(item(2)).height;
        await t.tap(row(2));
        await t.pumpAndSettle();
        expect(act(2), findsNothing);
        final before = t.getSize(item(2)).height;
        await t.tap(row(2));
        await t.pump();
        final start = t.getSize(item(2)).height;
        final heights = <double>[start];
        for (var i = 0; i < 18; i++) {
          await t.pump(const Duration(milliseconds: 16));
          heights.add(t.getSize(item(2)).height);
        }
        final checkpoint = heights.last;
        expect(checkpoint, greaterThan(before + 20));
        final span = checkpoint - before;
        final completeSpan = expandedHeight - before;
        // A 288ms sample may still carry sub-pixel travel. It must already be
        // within 1% of its independent resting height, not redefine it.
        expect(
          checkpoint,
          inInclusiveRange(expandedHeight - .01 * completeSpan, expandedHeight),
        );
        final biggest = List.generate(
          heights.length - 1,
          (i) => (heights[i + 1] - heights[i]).abs() / span,
        ).reduce((a, b) => a > b ? a : b);
        for (var i = 1; i < heights.length; i++) {
          expect(heights[i], greaterThanOrEqualTo(heights[i - 1] - .1));
        }
        expect(heights.toSet().length, greaterThan(6));
        expect(start, closeTo(before, .01));
        expect(biggest, lessThan(.25));
        // Continue checking every 16ms sample up to an explicit 400ms
        // ceiling: the aperture must reach its independent exact geometry.
        for (var i = 18; i < 25; i++) {
          final previous = t.getSize(item(2)).height;
          await t.pump(const Duration(milliseconds: 16));
          final current = t.getSize(item(2)).height;
          expect(current, greaterThanOrEqualTo(previous - .1));
          expect((current - previous).abs() / span, lessThan(.25));
          expect(current, lessThanOrEqualTo(expandedHeight));
        }
        expect(t.getSize(item(2)).height, expandedHeight);
        // The native Material InkSparkle has a finite 617ms lifetime. It
        // isn't layout motion; allow only that bounded paint tail to finish.
        final openingTail = await t.pumpAndSettle(
          const Duration(milliseconds: 16),
        );
        expect(openingTail, lessThanOrEqualTo(15));
        expect(t.getSize(item(2)).height, expandedHeight);
        expect(t.binding.transientCallbackCount, 0);
        await t.tap(row(2));
        await t.pump();
        await t.pump(const Duration(milliseconds: 96));
        final moving = t.getSize(item(2)).height;
        await t.tap(row(2));
        await t.pump();
        final interrupted = t.getSize(item(2)).height;
        expect(interrupted, closeTo(moving, .01));
        for (var i = 0; i < 25; i++) {
          await t.pump(const Duration(milliseconds: 16));
          expect(
            t.getSize(item(2)).height,
            inInclusiveRange(before, expandedHeight),
          );
        }
        expect(t.getSize(item(2)).height, expandedHeight);
        final reversalTail = await t.pumpAndSettle(
          const Duration(milliseconds: 16),
        );
        expect(reversalTail, lessThanOrEqualTo(15));
        expect(t.getSize(item(2)).height, expandedHeight);
        expect(t.binding.transientCallbackCount, 0);
        debugPrint(
          'Folio $width ×$scale: 288ms=$checkpoint, exact=$expandedHeight at ≤400ms, reversal=${t.getSize(item(2)).height}; ink tails $openingTail/$reversalTail frames, idle=0',
        );
      },
    );
  }

  testWidgets(
    'Сгиб: текущая пара сохраняет ту же окраску и рисунок после сворачивания',
    (t) async {
      await mount(t);
      Decoration? header(int n) => t
          .widget<Ink>(
            find.ancestor(of: row(n), matching: find.byType(Ink)).first,
          )
          .decoration;
      final unfolded = header(2);
      expect(unfolded, isNotNull);
      await t.tap(row(2));
      await t.pumpAndSettle();
      expect(act(2), findsNothing);
      expect(header(2), equals(unfolded));
      expect(header(3), isNot(equals(unfolded)));
      final fill = t
          .widget<Material>(
            find.descendant(of: item(2), matching: find.byType(Material)).first,
          )
          .color;
      expect(fill, Theme.of(t.element(row(2))).colorScheme.primary);
    },
  );

  testWidgets(
    'the paper fold follows the actual aperture, without an early flat frame',
    (t) async {
      await mount(t);
      Decoration? seam() => t
          .widget<Ink>(
            find.ancestor(of: row(2), matching: find.byType(Ink)).first,
          )
          .decoration;
      final restingSeam = seam();
      await t.tap(row(2));
      await t.pumpAndSettle();
      final compact = t.getSize(item(2)).height;
      await t.tap(row(2));
      await t.pumpAndSettle();
      final full = t.getSize(item(2)).height;
      expect(seam(), restingSeam);

      await t.tap(row(2));
      await t.pump();
      for (var i = 0; i < 50; i++) {
        await t.pump(const Duration(milliseconds: 8));
        final height = t.getSize(item(2)).height;
        // Judge the visible desk: while several dp are still unfolding, its
        // paper cannot already be exactly at rest under a separate clock.
        if (height > compact + 2 && height < full - 2) {
          expect(
            seam(),
            isNot(restingSeam),
            reason: 'phase at ${8 * (i + 1)}ms',
          );
        }
      }
      expect(t.getSize(item(2)).height, compact);
      expect(seam(), restingSeam);
    },
  );

  testWidgets(
    'the live lesson keeps its keyboard target across contrast and the bell',
    (t) async {
      final h = await mount(t);
      final target = rowFocus(2);
      target.requestFocus();
      await t.pump();
      expect(FocusManager.instance.primaryFocus, same(target));
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      for (final highContrast in [true, false]) {
        t.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(highContrast: highContrast);
        await t.pumpAndSettle();
        expect(rowFocus(2), same(target), reason: 'contrast=$highContrast');
        expect(FocusManager.instance.primaryFocus, same(target));
      }
      h.now = DateTime(2026, 12, 22, 11, 30);
      h.update();
      await t.pumpAndSettle();
      expect(act(3), findsOneWidget);
      expect(rowFocus(2), same(target), reason: 'the next lesson has started');
      expect(FocusManager.instance.primaryFocus, same(target));
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(act(2), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets('Сгиб: Reduce Motion мгновенно и не оставляет скрытых строк', (
    t,
  ) async {
    await mount(t, reduced: true);
    final start = t.getSize(item(2)).height;
    await t.tap(row(3));
    await t.pump();
    final collapsed = t.getSize(item(2)).height,
        expanded = t.getSize(item(3)).height;
    expect(collapsed, lessThan(start));
    expect(act(2), findsNothing);
    expect(act(3), findsOneWidget);
    await t.pump(const Duration(milliseconds: 120));
    expect(t.getSize(item(2)).height, collapsed);
    expect(t.getSize(item(3)).height, expanded);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'Сгиб: автофокус на границе, ручной выбор не срывает минута, сброс в другую дату/группу, пустой день',
    (t) async {
      final h = await mount(t);
      expect(act(2), findsOneWidget);
      h.now = DateTime(2026, 12, 22, 11, 30);
      h.update();
      await t.pumpAndSettle();
      expect(act(3), findsOneWidget);
      await t.tap(row(1));
      await t.pumpAndSettle();
      expect(act(1), findsOneWidget);
      h.now = DateTime(2026, 12, 22, 11, 31);
      h.update();
      await t.pumpAndSettle();
      expect(act(1), findsOneWidget);
      h.store.setGroup('ИС-32');
      h.update();
      await t.pumpAndSettle();
      expect(act(3), findsOneWidget);
      h.date = DateTime(2026, 12, 23);
      h.update();
      await t.pumpAndSettle();
      expect(act(1), findsOneWidget);
      h.slots = [];
      h.update();
      await t.pumpAndSettle();
      expect(row(1), findsNothing);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'Сгиб: стабильная минута не перестраивает элементы двух неизменных строк',
    (t) async {
      final h = await mount(t);
      final baseline = <int, Set<Element>>{};
      for (final i in [1, 2, 3, 4]) {
        final elements = <Element>{};
        void visit(Element e) {
          elements.add(e);
          e.visitChildren(visit);
        }

        visit(t.element(item(i)));
        baseline[i] = elements;
      }
      final renders = {
        for (final i in [1, 2, 3, 4])
          i: baseline[i]!
              .whereType<RenderObjectElement>()
              .map((e) => e.renderObject)
              .toSet(),
      };
      final initialTheme = Theme.of(t.element(row(1)));
      final initialMedia = MediaQuery.of(t.element(row(1)));
      final label = {
        for (final i in [1, 2, 3, 4])
          i: t.getSemantics(row(i)).getSemanticsData().label,
      };
      Future<Map<int, int>> measure(String tag, {required bool update}) async {
        final dirty = <Element>{};
        final paint = <RenderObject>{};
        final previous = debugOnRebuildDirtyWidget,
            previousPaint = debugOnProfilePaint;
        try {
          debugOnRebuildDirtyWidget = (e, once) {
            dirty.add(e);
            previous?.call(e, once);
          };
          debugOnProfilePaint = (node) {
            paint.add(node);
            previousPaint?.call(node);
          };
          if (update) h.update();
          await t.pumpAndSettle();
        } finally {
          debugOnRebuildDirtyWidget = previous;
          debugOnProfilePaint = previousPaint;
        }
        final count = {
          for (final i in [1, 2, 3, 4])
            i: baseline[i]!.intersection(dirty).length,
        };
        final pcount = {
          for (final i in [1, 2, 3, 4])
            i: renders[i]!.intersection(paint).length,
        };
        if (tag != 'new-minute') {
          expect(
            count.values.every((v) => v == 0),
            isTrue,
            reason: '$tag: минуты и данные не изменились, rebuild $count',
          );
          expect(
            pcount.values.every((v) => v == 0),
            isTrue,
            reason: '$tag: лишняя перерисовка $pcount',
          );
        }
        return count;
      }

      final idle = await measure('idle', update: false);
      expect(idle.values.every((v) => v == 0), isTrue);
      await measure('same-input-parent-rebuild', update: true);
      h.now = h.now.add(const Duration(minutes: 1));
      final counts = await measure('new-minute', update: true);
      expect(identical(Theme.of(t.element(row(1))), initialTheme), isTrue);
      expect(MediaQuery.of(t.element(row(1))), initialMedia);
      for (final i in [1, 4])
        expect(t.getSemantics(row(i)).getSemanticsData().label, label[i]);
      for (final i in [2, 3])
        expect(
          t.getSemantics(row(i)).getSemanticsData().label,
          isNot(label[i]),
        );
      expect(counts[1], 0, reason: 'Завершённая пара не меняется в эту минуту');
      expect(
        counts[4],
        0,
        reason: 'Дальняя будущая пара не меняется в эту минуту',
      );
    },
  );
}
