import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _anchor = ValueKey('after-day-card');
const _lessons = [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'История', room: '12', teacher: 'А. Б.')],
  ),
  LessonSlot(
    number: 2,
    entries: [LessonEntry(subject: 'Физика', room: '15', teacher: 'В. Г.')],
  ),
];
const _bells = BellProfile(
  slots: {1: BellSlot(start: 500, end: 580), 2: BellSlot(start: 600, end: 680)},
);

Future<AppStore> _mount(
  WidgetTester t, {
  double width = 402,
  double scale = 1,
  bool reduced = false,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = Size(width, 874);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('auto', Brightness.dark),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduced,
        ),
        child: navigator!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: Column(
            children: [
              ListenableBuilder(
                listenable: store,
                builder: (context, _) => DayCard(
                  viewportHeight: 874,
                  now: DateTime(2026, 12, 22, 8, 40),
                  slots: _lessons,
                  profile: _bells,
                  store: store,
                  header: (fg, _) =>
                      Text('Вторник, 22 декабря', style: TextStyle(color: fg)),
                  metrics: (tone, compact) => DayMetrics(
                    store: store,
                    onTab: (_) {},
                    tone: tone,
                    compact: compact,
                  ),
                  onOpenDay: () {},
                ),
              ),
              const SizedBox(key: _anchor, height: 48),
            ],
          ),
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

Iterable<FocusNode> _focusableMetrics() =>
    FocusManager.instance.rootScope.descendants.where(
      (node) =>
          node.canRequestFocus &&
          !node.skipTraversal &&
          node.context?.findAncestorWidgetOfExactType<DayMetrics>() != null,
    );

SemanticsFinder get _metricLabel =>
    find.semantics.byLabel(RegExp('^Средний балл,'));
Finder get _metric => find.byKey(const ValueKey('metric-tile-0'));
double _anchorY(WidgetTester t) => t.getTopLeft(find.byKey(_anchor)).dy;

void main() {
  testWidgets(
    'при передаче между рядами скрытые показатели не получают аппаратный фокус',
    (t) async {
      final semantics = t.ensureSemantics();
      try {
        final store = await _mount(t);
        expect(_focusableMetrics(), hasLength(3));
        expect(_metricLabel, findsOne);
        // A focused metric must relinquish focus even if a fold originates outside the button.
        _focusableMetrics().first.requestFocus();
        await t.pump();
        expect(_focusableMetrics().any((node) => node.hasPrimaryFocus), isTrue);
        for (final fold in [true, false]) {
          store.setDayCardFolded(fold);
          await t.pump();
          await t.pump(const Duration(milliseconds: 80));
          expect(
            _metric,
            findsOneWidget,
          ); // One fully painted skin follows the hero edge.
          for (final fade in t.widgetList<Opacity>(
            find.ancestor(of: _metric, matching: find.byType(Opacity)),
          )) {
            expect(
              fade.opacity,
              1,
              reason: 'Цифра среднего балла не гаснет при переносе',
            );
          }
          expect(_focusableMetrics(), isEmpty);
          expect(_metricLabel, findsNothing);
          await t.pumpAndSettle();
          expect(_metric, findsOneWidget);
          expect(_focusableMetrics(), hasLength(3));
          expect(_metricLabel, findsOne);
        }
      } finally {
        semantics.dispose();
      }
    },
  );

  for (final (width, scale) in [(402.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
      'геометрия и смена направления без скачка: ${width}dp ×$scale',
      (t) async {
        final store = await _mount(t, width: width, scale: scale);
        final hero = find.byType(HeroSurface);
        final top = t.getTopLeft(hero).dy;
        final expanded = _anchorY(t);
        expect(find.ancestor(of: _metric, matching: hero), findsOneWidget);
        store.setDayCardFolded(true);
        await t.pump();
        await t.pump(const Duration(milliseconds: 70));
        final turning = _anchorY(t);
        expect(turning, lessThan(expanded));
        store.setDayCardFolded(false);
        await t.pump();
        expect(_anchorY(t), closeTo(turning, .01));
        await t.pumpAndSettle();
        expect(_anchorY(t), closeTo(expanded, .01));
        store.setDayCardFolded(true);
        await t.pump();
        final frames = <double>[expanded];
        for (var i = 0; i < 21; i++) {
          await t.pump(const Duration(milliseconds: 16));
          frames.add(_anchorY(t));
          expect(t.getTopLeft(hero).dy, closeTo(top, .01));
        }
        final range = expanded - frames.last;
        expect(range, greaterThan(0));
        for (var i = 1; i < frames.length; i++) {
          expect(
            frames[i - 1] - frames[i],
            inInclusiveRange(-.01, range * .16),
          );
        }
        expect(find.ancestor(of: _metric, matching: hero), findsNothing);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets('Reduce Motion сразу передаёт единственный доступный ряд', (
    t,
  ) async {
    final semantics = t.ensureSemantics();
    try {
      final store = await _mount(t, reduced: true);
      for (final fold in [true, false]) {
        store.setDayCardFolded(fold);
        await t.pump();
        expect(_metric, findsOneWidget);
        expect(_metricLabel, findsOne);
        expect(_focusableMetrics(), hasLength(3));
        final y = _anchorY(t);
        await t.pump(const Duration(milliseconds: 150));
        expect(_anchorY(t), y);
      }
    } finally {
      semantics.dispose();
    }
  });
}
