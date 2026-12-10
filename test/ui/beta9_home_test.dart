import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _lessons = [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'Математика', room: '12', teacher: '')],
  ),
  LessonSlot(
    number: 2,
    entries: [LessonEntry(subject: 'История', room: '14', teacher: '')],
  ),
  LessonSlot(
    number: 3,
    entries: [LessonEntry(subject: 'Практика', room: '15', teacher: '')],
  ),
];
const _bells = BellProfile(
  slots: {
    1: BellSlot(start: 480, end: 535),
    2: BellSlot(start: 545, end: 600),
    3: BellSlot(start: 615, end: 810),
  },
);

Future<void> _screen(
  WidgetTester tester, {
  required double width,
  required double textScale,
  required Brightness brightness,
  required AppStore store,
  required DateTime now,
  BellProfile bells = _bells,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 874);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('default', brightness),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: navigator!,
      ),
      home: Scaffold(
        body: SingleChildScrollView(
          child: DayCard(
            viewportHeight: 874,
            metrics: (tone, compact) => DayMetrics(
              store: store,
              onTab: (_) {},
              tone: tone,
              compact: compact,
            ),
            now: now,
            slots: _lessons,
            profile: bells,
            store: store,
            header: (_, _) => const Text('Среда, 18 ноября'),
            onOpenDay: () {},
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('лента пар совпадает с краями карточек даже после сворачивания', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    for (final (width, scale, theme) in [
      (402.0, 1.0, Brightness.light),
      (320.0, 2.0, Brightness.dark),
      (768.0, 1.0, Brightness.dark),
    ]) {
      for (final folded in [false, true]) {
        store.setDayCardFolded(folded);
        await _screen(
          tester,
          width: width,
          textScale: scale,
          brightness: theme,
          store: store,
          now: DateTime(2026, 11, 18, 8, 20),
        );
        final track = tester.getRect(
          find.byKey(const ValueKey('home-timeline-track')),
        );
        final metrics = tester.getRect(find.byType(DayMetrics));
        final first = tester.getRect(
          find.byKey(const ValueKey('home-day-node-1')),
        );
        final last = tester.getRect(
          find.byKey(const ValueKey('home-day-node-3')),
        );
        expect(track.left, closeTo(metrics.left, .01));
        expect(track.right, closeTo(metrics.right, .01));
        expect(first.left, closeTo(track.left, .01));
        expect(last.right, closeTo(track.right, .01));
        expect(last.width, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'новый цифронабор остаётся крупным и сохраняет читаемое пояснение',
    (tester) async {
      await tester.runAsync(() async {
        final loader = FontLoader('JournalTimerDigits')
          ..addFont(
            rootBundle.load('assets/fonts/JournalTimerDigits-Regular.ttf'),
          );
        await loader.load();
      });
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      const lateBells = BellProfile(
        slots: {
          1: BellSlot(start: 1320, end: 1340),
          2: BellSlot(start: 1350, end: 1370),
          3: BellSlot(start: 1380, end: 1400),
        },
      );
      for (final remaining in [60, 59, 10, 9]) {
        await _screen(
          tester,
          width: 320,
          textScale: 2,
          brightness: Brightness.light,
          store: store,
          now: DateTime(
            2026,
            11,
            18,
            22,
          ).subtract(Duration(minutes: remaining)),
          bells: lateBells,
        );
        final digits = find.text('$remaining');
        final style = tester.widget<Text>(digits).style!;
        expect(style.fontSize, 134);
        expect(style.fontFamily, 'JournalTimerDigits');
        final translation = tester
            .widget<Transform>(
              find.ancestor(
                of: digits,
                matching: find.byWidgetPredicate(
                  (widget) => widget is Transform && widget.child is Text,
                ),
              ),
            )
            .transform
            .getTranslation();
        expect((translation.x, translation.y), (0, -8));
        expect(
          style.fontFeatures,
          contains(const FontFeature.tabularFigures()),
        );
        expect(find.text('до начала'), findsOneWidget);
        expect(find.text('в 22:00'), findsOneWidget);
        expect(
          find.bySemanticsLabel('$remaining минут до начала в 22:00'),
          findsOneWidget,
        );
        expect(
          tester.getRect(digits).right,
          lessThan(tester.getRect(find.text('мин')).left),
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}
