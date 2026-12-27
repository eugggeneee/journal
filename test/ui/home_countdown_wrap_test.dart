import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/home/hero_reading.dart';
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
          child: navigator!,
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ListenableBuilder(
              listenable: Listenable.merge([time, store]),
              builder: (_, _) => DayCard(
                now: time.value,
                slots: _slots,
                profile: _bells,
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
      expect(
        tester.getBottomLeft(find.byType(DayMetrics)).dy,
        lessThanOrEqualTo(488),
      );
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

  testWidgets('Home сохраняет размер 40 в 1:40 и неподвижную подпись', (
    t,
  ) async {
    addTearDown(t.view.reset);
    await loadFonts(t);
    for (final width in [390.0, 402.0, 432.0]) {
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
        final reading = t.getRect(digits);
        if (minutes == 100) expect(t.widget<Text>(digits).data, '1:40');
        expect(
          reading.height,
          closeTo(reference.height, .1),
          reason: '$width dp, $minutes minutes',
        );
        expect(reading.bottom, closeTo(reference.bottom, .1));
        expect(reading.right, lessThan(t.getRect(note).left));
        expect(t.getRect(note).bottomLeft, caption.bottomLeft);
        await t.pump(const Duration(milliseconds: 75));
        expect(t.getRect(digits), reading);
      }
      await t.pumpAndSettle();
      expect(t.hasRunningAnimations, isFalse);
      expect(t.takeException(), isNull);
    }
  });

  testWidgets('область подписи таймера не перескакивает при 10→9 и 61→60', (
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
        for (var i = 0; i < (hz * .20).round(); i++) {
          await tester.pump(dt);
          expect(tester.getRect(caption).left, closeTo(initial.left, .01));
          expect(tester.getRect(caption).bottom, closeTo(initial.bottom, .01));
        }
        await tester.pumpAndSettle();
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
