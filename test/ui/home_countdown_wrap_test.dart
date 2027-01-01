import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/home/hero_reading.dart';
import 'package:journal/ui/home/home_timer_handoff.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _slots = [
  LessonSlot(
    number: 1,
    entries: [
      LessonEntry(
        subject: 'Технология обслуживания торгового оборудования',
        room: '302',
        teacher: 'Семенова Александра Дмитриевна',
      ),
    ],
  ),
  LessonSlot(
    number: 2,
    entries: [LessonEntry(subject: 'История', room: '216', teacher: '')],
  ),
];

const _bells = BellProfile(
  slots: {
    1: BellSlot(start: 600, end: 680, breakStart: 660, breakEnd: 670),
    2: BellSlot(start: 690, end: 750),
  },
);

final _atElevenMinutes = DateTime(2026, 11, 18, 10, 49);
const _reasonKey = ValueKey('home-timer-reason');
const _captionKey = ValueKey('home-timer-caption');
const _clockKey = ValueKey('home-timer-clock');
const _unitKey = ValueKey('home-timer-minute-unit');
const _endKey = ValueKey('home-timer-end-time');

void main() {
  late AppStore store;
  late ValueNotifier<DateTime> time;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    time = ValueNotifier(_atElevenMinutes);
    Motion.level = 0;
  });

  tearDown(() {
    store.dispose();
    time.dispose();
    Motion.level = 0;
  });

  Future<void> loadFonts(WidgetTester tester) async {
    await tester.runAsync(() async {
      for (final (name, asset) in [
        ('RobotoFlex', 'RobotoFlex.ttf'),
        ('JournalTimerDigits', 'JournalTimerDigits-Regular.ttf'),
      ]) {
        final loader = FontLoader(name)
          ..addFont(rootBundle.load('assets/fonts/$asset'));
        await loader.load();
      }
    });
  }

  Future<void> mount(
    WidgetTester tester, {
    required double width,
    required double height,
    required double scale,
    required Brightness brightness,
    bool reduce = true,
    bool withMetrics = false,
    TextDirection direction = TextDirection.ltr,
    Key? capture,
    BellProfile profile = _bells,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = Size(width, height);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: reduce,
          ),
          child: capture == null
              ? navigator!
              : RepaintBoundary(
                  key: capture,
                  child: Directionality(
                    textDirection: direction,
                    child: navigator!,
                  ),
                ),
        ),
        home: Scaffold(
          body: Padding(
            // In the small-screen metrics test, reserve the actual navigation
            // viewport, not merely an expected coordinate in a taller scroll.
            padding: EdgeInsets.only(bottom: withMetrics ? 80 : 0),
            child: SingleChildScrollView(
              child: ListenableBuilder(
                listenable: Listenable.merge([time, store]),
                builder: (_, _) => DayCard(
                  now: time.value,
                  slots: [
                    for (final slot in _slots)
                      if (profile[slot.number] != null) slot,
                  ],
                  profile: profile,
                  store: store,
                  header: (_, _) => const Text('Среда, 18 ноября'),
                  onOpenDay: () {},
                  viewportHeight: withMetrics ? height - 80 : height,
                  metrics: withMetrics
                      ? (tone, compact) => DayMetrics(
                          store: store,
                          onTab: (_) {},
                          tone: tone,
                          compact: compact,
                        )
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void expectWholeWords(WidgetTester tester, String reason, String scenario) {
    final finder = find.byKey(_reasonKey);
    final paragraph = tester.renderObject<RenderParagraph>(finder);
    expect(tester.widget<Text>(finder).data, reason, reason: scenario);
    for (final entry in RegExp(r'\S+').allMatches(reason)) {
      final boxes = paragraph.getBoxesForSelection(
        TextSelection(baseOffset: entry.start, extentOffset: entry.end),
      );
      expect(
        boxes,
        hasLength(1),
        reason: '$scenario: «${entry[0]}» целиком на одной строке',
      );
      final caption = tester.getRect(find.byKey(_captionKey)).inflate(.5);
      final ink = Rect.fromPoints(
        paragraph.localToGlobal(boxes.single.toRect().topLeft),
        paragraph.localToGlobal(boxes.single.toRect().bottomRight),
      );
      expect(ink.left, greaterThanOrEqualTo(caption.left), reason: scenario);
      expect(ink.right, lessThanOrEqualTo(caption.right), reason: scenario);
    }
  }

  for (final (width, scale) in [(320.0, 1.0), (320.0, 2.0), (402.0, 1.0)]) {
    testWidgets('Home показывает конец первого предмета $width/$scale', (
      t,
    ) async {
      addTearDown(t.view.reset);
      await loadFonts(t);
      await mount(
        t,
        width: width,
        height: 800,
        scale: scale,
        brightness: Brightness.light,
        reduce: false,
      );
      final title = _slots.first.subject;
      final heading = find.descendant(
        of: find.byKey(const ValueKey('home-lesson-summary')),
        matching: find.text(title),
      );
      final p = t.renderObject<RenderParagraph>(heading);
      final suffix = p.getBoxesForSelection(
        TextSelection(
          baseOffset: title.indexOf('оборудования'),
          extentOffset: title.length,
        ),
      );
      expect(suffix, hasLength(1));
      expect(p.didExceedMaxLines, isFalse);
      final original = t.getRect(heading);
      await t.tap(find.byTooltip('Свернуть карточку'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 48));
      expect(t.getRect(heading), original);
      await t.pumpAndSettle();
      expect(t.hasRunningAnimations, isFalse);
    });
  }

  testWidgets(
    'Короткий экран оставляет различимое слово и полную озвучку над навигацией',
    (tester) async {
      addTearDown(tester.view.reset);
      await loadFonts(tester);
      await mount(
        tester,
        width: 320,
        height: 568,
        scale: 2,
        brightness: Brightness.dark,
        withMetrics: true,
      );
      final badge = find.byType(HomePhaseBadge);
      final digit = find.descendant(of: badge, matching: find.text('1'));
      final safe = tester.getRect(badge).deflate(5);
      expect(safe.contains(tester.getTopLeft(digit)), isTrue);
      expect(safe.contains(tester.getBottomRight(digit)), isTrue);
      final summary = find.byKey(const ValueKey('home-lesson-summary'));
      final text = find.descendant(
        of: summary,
        matching: find.textContaining('оборудования'),
      );
      expect(text, findsOneWidget);
      final p = tester.renderObject<RenderParagraph>(
        find.descendant(of: text, matching: find.byType(RichText)).first,
      );
      expect(p.didExceedMaxLines, isFalse);
      expect(p.size.height, lessThanOrEqualTo(45));
      expect(tester.getSemantics(text).label, contains(_slots.first.subject));
      // The title, timer and timeline still fit above the real 488dp
      // viewport. At 200%, three full-size metric cards deliberately scroll.
      expect(
        tester.getBottomLeft(find.byKey(_clockKey)).dy,
        lessThanOrEqualTo(488),
      );
      final track = find.byKey(const ValueKey('home-timeline-track'));
      expect(track, findsOneWidget);
      expect(tester.getBottomLeft(track).dy, lessThanOrEqualTo(488));
      expect(
        tester.getBottomLeft(find.byType(DayMetrics)).dy,
        greaterThan(488),
      );
      for (var i = 0; i < 3; i++) {
        final tile = find.byKey(ValueKey('metric-tile-$i'));
        await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
        await tester.pumpAndSettle();
        final rect = tester.getRect(tile);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(488.01));
        expect(tile.hitTestable(), findsOneWidget);
        expect(
          find.descendant(of: tile, matching: find.byType(FittedBox)),
          findsNothing,
        );
        expect(
          find.descendant(of: tile, matching: find.byType(Text)),
          findsNWidgets(3),
        );
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('до перерыва: ни одного разорванного или обрезанного слова', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await loadFonts(tester);
    for (final width in [320.0, 360.0, 390.0, 393.0, 402.0, 430.0, 440.0]) {
      for (final scale in [1.0, 1.3, 1.6, 2.0]) {
        for (final brightness in Brightness.values) {
          final scenario = 'width=$width scale=$scale theme=${brightness.name}';
          await mount(
            tester,
            width: width,
            height: 800,
            scale: scale,
            brightness: brightness,
          );
          expectWholeWords(tester, 'до перерыва', scenario);
          final digits = tester.widget<Text>(find.byKey(_clockKey));
          expect(digits.data, '11', reason: scenario);
          expect(digits.style!.fontFamily, 'JournalTimerDigits');
          expect(tester.widget<Text>(find.byKey(_endKey)).data, 'в 11:00');
          expect(
            tester.getRect(find.byKey(_clockKey)).right,
            lessThan(tester.getRect(find.byKey(_unitKey)).left),
            reason: scenario,
          );
          expect(tester.takeException(), isNull, reason: scenario);
        }
      }
    }
  });

  testWidgets('цифры и цель отсчёта читаются на середине движения', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await loadFonts(tester);
    for (final brightness in Brightness.values) {
      time.value = _atElevenMinutes;
      await mount(
        tester,
        width: 393,
        height: 852,
        scale: 1,
        brightness: brightness,
        reduce: false,
      );
      for (final (minutesPassed, expected, reason) in [
        (1, '10', 'до перерыва'),
        (2, '9', 'до перерыва'),
        (11, '10', 'до продолжения'),
      ]) {
        time.value = _atElevenMinutes.add(Duration(minutes: minutesPassed));
        await tester.pump();
        await tester.pump(Motion.short * .5);
        final digits = find.byKey(_clockKey);
        expect(tester.widget<Text>(digits).data, expected);
        expect(tester.hasRunningAnimations, isTrue);
        expect(find.bySemanticsLabel(RegExp('$reason в')), findsOneWidget);
        expectWholeWords(
          tester,
          reason,
          '$minutesPassed min ${brightness.name}',
        );
        expect(tester.takeException(), isNull);
      }
      await tester.pumpAndSettle();
    }
  });

  testWidgets(
    'Home сохраняет исходные 40, а час освобождает место морфингом подписи',
    (t) async {
      addTearDown(t.view.reset);
      await loadFonts(t);
      for (final width in [360.0, 375.0, 390.0, 402.0, 432.0]) {
        time.value = DateTime(2026, 11, 18, 9, 20);
        await mount(
          t,
          width: width,
          height: 874,
          scale: 1,
          brightness: Brightness.light,
          reduce: false,
        );
        final digits = find.byKey(_clockKey);
        final note = find.byKey(_captionKey);
        final reference = t.getRect(digits);
        final timeline = find.byKey(const ValueKey('home-timeline-track'));
        final railY = t.getTopLeft(timeline).dy;
        final caption = t.getRect(note);
        expect(t.widget<Text>(digits).data, '40');
        expect(reference.height, closeTo(134, .1));
        for (final minutes in [100, 61, 60, 59, 61, 100, 40]) {
          time.value = DateTime(
            2026,
            11,
            18,
            10,
          ).subtract(Duration(minutes: minutes));
          await t.pump();
          for (var frame = 0; frame < 45; frame++) {
            await t.pump(const Duration(microseconds: 16667));
            expect(t.getTopLeft(timeline).dy, closeTo(railY, .01));
            expect(t.takeException(), isNull);
          }
          await t.pumpAndSettle();
          final reading = t.getRect(digits);
          if (minutes == 100) expect(t.widget<Text>(digits).data, '1:40');
          expect(
            reading.height,
            closeTo(reference.height, .1),
            reason: '$width dp, $minutes minutes',
          );
          expect(reading.left, closeTo(reference.left, .1));
          expect(reading.bottom, closeTo(reference.bottom, .1));
          final label = t.getRect(note);
          expect(reading.overlaps(label), isFalse);
          expect(reading.overlaps(t.getRect(find.byKey(_endKey))), isFalse);
          if (minutes > 60) {
            expect(label, isNot(caption));
          } else {
            expect(label, caption);
          }
        }
        await t.pumpAndSettle();
        expect(t.hasRunningAnimations, isFalse);
        expect(t.takeException(), isNull);
      }
    },
  );

  const capture = ValueKey('countdown-capture');
  Future<Uint8List> pixels(WidgetTester t, Rect area) async =>
      (await t.runAsync(() async {
        final root = t.renderObject<RenderRepaintBoundary>(find.byKey(capture));
        final picture = await (root.debugLayer! as OffsetLayer).toImage(area);
        try {
          return (await picture.toByteData())!.buffer.asUint8List();
        } finally {
          picture.dispose();
        }
      }))!;

  testWidgets('Плашка рядом с единицами, включая 10 → 9 и 10:00 → 9:59', (
    t,
  ) async {
    addTearDown(t.view.reset);
    await loadFonts(t);
    final target = DateTime(2026, 11, 18, 10);
    final clock = find.byKey(_clockKey);
    for (final (width, scale) in [(402.0, 1.0), (820.0, 1.0), (820.0, 2.0)]) {
      for (final direction in TextDirection.values) {
        time.value = target.subtract(const Duration(hours: 10));
        await mount(
          t,
          width: width,
          height: 900,
          scale: scale,
          brightness: Brightness.light,
          reduce: false,
          direction: direction,
          capture: capture,
        );
        final track = find.byKey(const ValueKey('home-timeline-track'));
        final top = t.getTopLeft(track).dy;
        for (final minutes in [600, 599, 61, 60, 59, 10, 9, 1]) {
          time.value = target.subtract(Duration(minutes: minutes));
          await t.pumpAndSettle();
          final digits = t.getRect(clock);
          final caption = t.getRect(find.byKey(_captionKey));
          final gap = direction == TextDirection.ltr
              ? caption.left - digits.right
              : digits.left - caption.right;
          final scenario =
              '$width/$scale $direction ${t.widget<Text>(clock).data}';
          expect(gap, inInclusiveRange(4, 12), reason: scenario);
          if (width == 402 && scale == 1) {
            expect(digits.height, closeTo(134, .1), reason: scenario);
          }
          expect(t.getTopLeft(track).dy, closeTo(top, .01), reason: scenario);
          expect(t.takeException(), isNull);
        }
      }
    }
  });

  testWidgets(
    'Центры двоеточия и нулей совпадают в настоящем JournalTimerDigits',
    (t) async {
      addTearDown(t.view.reset);
      await loadFonts(t);
      final digits = find.byKey(_clockKey);
      for (final tone in Brightness.values) {
        time.value = DateTime(2026, 11, 18, 8);
        await mount(
          t,
          width: 402,
          height: 874,
          scale: 1,
          brightness: tone,
          reduce: false,
          capture: capture,
        );
        expect(t.widget<Text>(digits).data, '2:00');
        final text = t.renderObject<RenderParagraph>(digits);
        Future<double> center(int i) async {
          final box = text
              .getBoxesForSelection(
                TextSelection(baseOffset: i, extentOffset: i + 1),
              )
              .single
              .toRect();
          final rect = t.getRect(digits);
          final area = Rect.fromLTRB(
            text.localToGlobal(box.topLeft).dx.ceilToDouble() + 2,
            rect.top.floorToDouble(),
            text.localToGlobal(box.topRight).dx.floorToDouble() - 2,
            rect.bottom.ceilToDouble(),
          );
          final rgba = await pixels(t, area);
          final rows = <int>{};
          for (var k = 0; k < rgba.length; k += 4) {
            if (tone == Brightness.light ? rgba[k] < 140 : rgba[k] > 140) {
              rows.add(k ~/ (area.width.toInt() * 4));
            }
          }
          expect(rows, isNotEmpty);
          return (rows.first + rows.last) / 2;
        }

        final colon = await center(1);
        expect(colon, closeTo(await center(2), 2), reason: tone.name);
        time.value = time.value.add(const Duration(minutes: 1));
        await t.pump();
        expect(
          find.bySemanticsLabel('1 час 59 минут до начала в 10:00'),
          findsOneWidget,
        );
        await t.pump(const Duration(milliseconds: 80));
        expect(await center(1), closeTo(colon, 1));
        await t.pumpAndSettle();
        expect(await center(1), closeTo(colon, 1));
      }
    },
  );

  testWidgets(
    'На 320 dp часы сохраняют пропорции глифов и общую базовую линию',
    (t) async {
      addTearDown(t.view.reset);
      await loadFonts(t);
      time.value = DateTime(2026, 11, 18);
      await mount(
        t,
        width: 320,
        height: 900,
        scale: 1.3,
        brightness: Brightness.light,
        reduce: false,
        capture: capture,
      );
      final digits = find.byKey(_clockKey);
      final bottom = t.getRect(digits).bottom;
      final slot = find.byKey(const ValueKey('home-timer-visual-offset'));
      for (final minute in [0, 1, 0, 59, 480, 539]) {
        final before = await pixels(t, t.getRect(slot));
        time.value = DateTime(2026, 11, 18, 0, minute);
        await t.pump();
        expect(listEquals(before, await pixels(t, t.getRect(slot))), isTrue);
        await t.pumpAndSettle();
        final paragraph = t.renderObject<RenderParagraph>(digits);
        final actual = t.getRect(digits);
        expect(
          actual.width / actual.height,
          closeTo(paragraph.size.aspectRatio, .001),
        );
        expect(actual.bottom, closeTo(bottom, .01));
        expect(actual.overlaps(t.getRect(find.byKey(_captionKey))), isFalse);
      }
    },
  );

  testWidgets(
    'Возврат из фона сразу показывает новый отсчёт, включая подпись',
    (t) async {
      addTearDown(t.view.reset);
      await loadFonts(t);
      time.value = DateTime(2026, 11, 18, 8, 30);
      await mount(
        t,
        width: 402,
        height: 874,
        scale: 1,
        brightness: Brightness.dark,
        reduce: false,
        capture: capture,
      );
      final handoff = find.byType(HomeTimerHandoff);
      final area = t.getRect(handoff);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      // While hidden, a live Home tab gets no timer callback. Its first
      // foreground frame must not replay the old number after a clock jump.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      time.value = DateTime(2026, 11, 18, 9, 51);
      await t.pump();
      expect(
        find.bySemanticsLabel('9 минут до начала в 10:00'),
        findsOneWidget,
      );
      final first = await pixels(t, area);
      await t.pumpAndSettle();
      expect(listEquals(first, await pixels(t, area)), isTrue);
      time.value = DateTime(2026, 11, 18, 9, 52);
      await t.pump();
      expect(t.hasRunningAnimations, isTrue);
      await t.pumpAndSettle();
    },
  );

  testWidgets('Высота отрисованных 4 и 0 в 1:40 совпадает с исходным 40', (
    t,
  ) async {
    addTearDown(t.view.reset);
    await loadFonts(t);
    final digits = find.byKey(_clockKey);
    for (final tone in Brightness.values) {
      time.value = DateTime(2026, 11, 18, 9, 20);
      await mount(
        t,
        width: 402,
        height: 874,
        scale: 1,
        brightness: tone,
        capture: capture,
      );
      Future<List<int>> heights() async {
        final text = t.renderObject<RenderParagraph>(digits);
        final length = t.widget<Text>(digits).data!.length;
        final box = t.getRect(digits);
        final result = <int>[];
        for (var i = length - 2; i < length; i++) {
          final span = text
              .getBoxesForSelection(
                TextSelection(baseOffset: i, extentOffset: i + 1),
              )
              .single;
          final left = text.localToGlobal(span.toRect().topLeft).dx;
          final right = text.localToGlobal(span.toRect().topRight).dx;
          final sample = Rect.fromLTRB(
            left.ceilToDouble() + 1,
            box.top - 2,
            right.floorToDouble() - 1,
            box.bottom + 2,
          );
          final rgba = await pixels(t, sample);
          final stride = sample.width.toInt() * 4;
          final rows = <int>{};
          for (var j = 0; j < rgba.length; j += 4) {
            if (tone == Brightness.light ? rgba[j] < 140 : rgba[j] > 140)
              rows.add(j ~/ stride);
          }
          result.add(rows.last - rows.first + 1);
        }
        return result;
      }

      final plain = await heights();
      expect(plain.first, closeTo(110, 2));
      expect(plain.last, closeTo(115, 2));
      time.value = DateTime(2026, 11, 18, 8, 20);
      await t.pumpAndSettle();
      expect(t.widget<Text>(digits).data, '1:40');
      final hour = await heights();
      for (int i = 0; i < 2; i++) expect(hour[i], closeTo(plain[i], 1));
    }
  });

  for (final hz in [60, 120]) {
    testWidgets('Непрерывный часовой переход Home при $hz Гц, включая RTL', (
      t,
    ) async {
      addTearDown(t.view.reset);
      await loadFonts(t);
      final digits = find.byKey(_clockKey);
      for (final direction in TextDirection.values) {
        for (final (w, h, scale) in [
          (402.0, 874.0, 1.0),
          (320.0, 568.0, 2.0),
          (812.0, 375.0, 1.5),
        ]) {
          final end = DateTime(2026, 11, 18, 10);
          time.value = end.subtract(const Duration(minutes: 61));
          await mount(
            t,
            width: w,
            height: h,
            scale: scale,
            brightness: Brightness.dark,
            capture: capture,
            direction: direction,
            reduce: false,
          );
          expect(Directionality.of(t.element(digits)), direction);
          final slot = find.byKey(const ValueKey('home-timer-visual-offset'));
          final bounds = t.getRect(slot);
          for (final (n, frames) in [
            (60, 6),
            (61, 4),
            (60, 10),
            (59, 12),
            (9, 6),
            (10, 7),
            (100, 12),
          ]) {
            final oldCaption = t.getRect(find.byKey(_captionKey));
            final before = await pixels(t, bounds);
            time.value = end.subtract(Duration(minutes: n));
            await t.pump();
            expect(t.getRect(slot), bounds);
            expect(
              t.getRect(find.byKey(_captionKey)).bottomLeft,
              oldCaption.bottomLeft,
            );
            final after = await pixels(t, bounds);
            expect(
              listEquals(before, after),
              isTrue,
              reason: '$w $scale $direction $n',
            );
            for (int i = 0; i < frames * hz ~/ 60; i++) {
              await t.pump(Duration(microseconds: (1e6 / hz).round()));
            }
          }
          await t.pumpAndSettle();
          expect(t.hasRunningAnimations, isFalse);
          expect(t.takeException(), isNull);
        }
      }
    });
  }

  testWidgets('Максимальный интервал и часы с двумя разрядами', (t) async {
    addTearDown(t.view.reset);
    await loadFonts(t);
    for (final (start, width) in [
      (0, 320.0),
      (1439, 320.0),
      (0, 820.0),
      (1439, 820.0),
    ]) {
      time.value = DateTime(2026, 11, 18);
      await mount(
        t,
        width: width,
        height: 800,
        scale: 2,
        brightness: Brightness.light,
        capture: capture,
        direction: TextDirection.rtl,
        reduce: false,
        profile: BellProfile(slots: {1: BellSlot(start: start, end: 1440)}),
      );
      final digits = find.byKey(_clockKey);
      for (final minute in [0, 1, 840, 841, 1380]) {
        time.value = DateTime(2026, 11, 18, 0, minute);
        await t.pumpAndSettle();
        final left = (start == 0 ? 1440 : start) - minute;
        final expected = left > 60
            ? '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}'
            : '$left';
        expect(t.widget<Text>(digits).data, expected);
        final rect = t.getRect(digits);
        if (width == 820) expect(rect.height, closeTo(134, .1));
        expect(rect.left, greaterThanOrEqualTo(0));
        expect(rect.right, lessThanOrEqualTo(width));
        expect(rect.overlaps(t.getRect(find.byKey(_captionKey))), isFalse);
        expect(t.hasRunningAnimations, isFalse);
        expect(t.takeException(), isNull);
      }
    }
  });

  testWidgets('подпись мягко уступает место часам и неподвижна на 10→9', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await loadFonts(tester);
    final caption = find.byKey(_captionKey);
    for (final hz in [60, 120]) {
      final dt = Duration(microseconds: (1000000 / hz).round());
      for (final (width, scale) in [(402.0, 1.0), (320.0, 2.0)]) {
        time.value = DateTime(2026, 11, 18, 8, 59);
        await mount(
          tester,
          width: width,
          height: 900,
          scale: scale,
          brightness: Brightness.dark,
          reduce: false,
        );
        expect(tester.widget<Text>(find.byKey(_clockKey)).data, '1:01');
        final initial = tester.getRect(caption);
        time.value = time.value.add(const Duration(minutes: 1));
        await tester.pump();
        expect(tester.widget<Text>(find.byKey(_clockKey)).data, '60');
        expect(tester.getRect(caption).bottomLeft, initial.bottomLeft);
        var moved = false;
        for (var i = 0; i < (hz * .20).round(); i++) {
          await tester.pump(dt);
          moved |= tester.getRect(caption).bottomLeft != initial.bottomLeft;
          expect(tester.takeException(), isNull);
        }
        await tester.pumpAndSettle();
        if (scale == 1) expect(moved, isTrue);
        expect(
          tester
              .getRect(find.byKey(_clockKey))
              .overlaps(tester.getRect(caption)),
          isFalse,
        );
        time.value = _atElevenMinutes.add(const Duration(minutes: 1));
        await tester.pumpAndSettle();
        final ten = tester.getRect(caption);
        expect(tester.widget<Text>(find.byKey(_clockKey)).data, '10');
        time.value = time.value.add(const Duration(minutes: 1));
        await tester.pump();
        for (var i = 0; i < (hz * .50).round(); i++) {
          await tester.pump(dt);
          expect(tester.getRect(caption), ten);
        }
        await tester.pumpAndSettle();
        expect(tester.widget<Text>(find.byKey(_clockKey)).data, '9');
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('на низком экране часы, минуты и время конца не перекрываются', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    await loadFonts(tester);
    for (final brightness in Brightness.values) {
      await mount(
        tester,
        width: 320,
        height: 480,
        scale: 2,
        brightness: brightness,
      );
      expectWholeWords(tester, 'до перерыва', brightness.name);
      final endTime = find.byKey(_endKey);
      final paragraph = tester.renderObject<RenderParagraph>(endTime);
      expect(
        paragraph.getBoxesForSelection(
          const TextSelection(baseOffset: 2, extentOffset: 7),
        ),
        hasLength(1),
      );
      expect(
        tester.getRect(find.byKey(_clockKey)).right,
        lessThan(tester.getRect(find.byKey(_unitKey)).left),
      );
      expect(
        tester.getRect(endTime).top,
        greaterThanOrEqualTo(tester.getRect(find.byKey(_captionKey)).bottom),
      );
      expect(tester.takeException(), isNull);
    }
  });

  for (final (width, height, scale) in [
    (393.0, 852.0, 1.0),
    (320.0, 640.0, 2.0),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets('свёрнутая карточка: читабельные отступы и бесшовный реверс '
          '${width.toInt()} ${brightness.name}', (tester) async {
        addTearDown(tester.view.reset);
        await loadFonts(tester);
        for (final (now, phase) in [
          (DateTime(2026, 11, 18, 9, 11), 'до начала'),
          (_atElevenMinutes, 'до перерыва'),
        ]) {
          time.value = now;
          store.setDayCardFolded(true);
          await mount(
            tester,
            width: width,
            height: height,
            scale: scale,
            brightness: brightness,
            reduce: false,
          );
          final summary = find.byKey(const ValueKey('home-lesson-summary'));
          final chip = find.byKey(const ValueKey('home-compact-countdown'));
          final timeline = find.byKey(const ValueKey('home-timeline-track'));
          final node = find.byKey(const ValueKey('home-day-node-1'));
          final day = find.byType(DayCard);
          final initial = tester.getSize(day).height;
          final anchor = tester.getRect(summary);
          if (scale == 2) {
            final title = tester.getRect(find.text(_slots.first.subject));
            expect(title.width, greaterThan(anchor.width * .9));
            expect(
              find.descendant(
                of: summary,
                matching: find.bySemanticsLabel(RegExp(_slots.first.subject)),
              ),
              findsOneWidget,
            );
          }
          final fold = find.byTooltip('Свернуть карточку');
          final unfold = find.byTooltip('Развернуть карточку');
          final control = tester.getRect(unfold);
          expect(tester.getTopLeft(chip).dy - anchor.bottom, 12);
          expect(
            tester.getTopLeft(timeline).dy - tester.getBottomLeft(chip).dy,
            8,
          );
          expect(tester.getTopLeft(chip).dx, tester.getTopLeft(timeline).dx);
          expect(tester.getSize(node).height, 48);
          expect(tester.getTopLeft(node).dx, tester.getTopLeft(timeline).dx);
          expect(tester.getRect(chip).right, lessThan(width));
          final semantics = find.bySemanticsLabel(RegExp('$phase в'));
          expect(semantics, findsOneWidget);

          await tester.tap(unfold);
          await tester.pump();
          expect(tester.getSize(day).height, initial);
          await tester.pump(const Duration(milliseconds: 48));
          final first = tester.getSize(day).height;
          expect(first, greaterThan(initial));
          expect(tester.getRect(summary), anchor);
          expect(tester.getRect(fold), control);
          expect(semantics, findsOneWidget);

          await tester.tap(fold);
          await tester.pump();
          expect(tester.getSize(day).height, closeTo(first, .01));
          await tester.pump(const Duration(milliseconds: 48));
          final reversing = tester.getSize(day).height;
          expect(reversing, inExclusiveRange(initial, first));
          expect(tester.getRect(summary), anchor);

          await tester.tap(unfold);
          await tester.pump();
          expect(tester.getSize(day).height, closeTo(reversing, .01));
          await tester.pumpAndSettle();
          expect(tester.getSize(day).height, greaterThan(first));
          expect(tester.getRect(summary), anchor);
          expect(tester.getRect(fold), control);
          expect(find.byKey(_clockKey), findsOneWidget);
          expect(chip, findsNothing);
          expectWholeWords(tester, phase, '$width $scale $brightness');
          expect(tester.takeException(), isNull);

          await tester.tap(fold);
          await tester.pumpAndSettle();
          expect(tester.getSize(day).height, closeTo(initial, .01));
          expect(chip, findsOneWidget);
        }
      });
    }
  }

  for (final (level, systemReduce) in [(1, false), (2, false), (0, true)]) {
    testWidgets('сворачивание уважает режим движения $level/$systemReduce', (
      tester,
    ) async {
      addTearDown(tester.view.reset);
      Motion.level = level;
      await mount(
        tester,
        width: 393,
        height: 852,
        scale: 1,
        brightness: Brightness.light,
        reduce: systemReduce,
      );
      await tester.tap(find.byTooltip('Свернуть карточку'));
      await tester.pump();
      final chip = find.byKey(const ValueKey('home-compact-countdown'));
      if (level == 1) {
        expect(chip, findsNothing);
        await tester.pump(const Duration(milliseconds: 100));
        expect(find.byKey(_clockKey), findsOneWidget);
        await tester.pump(const Duration(milliseconds: 110));
      }
      expect(chip, findsOneWidget);
      expect(find.byKey(_clockKey), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
