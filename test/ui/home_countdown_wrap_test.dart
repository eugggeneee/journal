import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _slots = [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'Математика', room: '204', teacher: '')],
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
            child: ValueListenableBuilder(
              valueListenable: time,
              builder: (_, now, _) => DayCard(
                now: now,
                slots: _slots,
                profile: _bells,
                store: store,
                header: (_, _) => const Text('Среда, 18 ноября'),
                onOpenDay: () {},
                viewportHeight: height,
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
        final fade = find.ancestor(
          of: digits,
          matching: find.byType(FadeTransition),
        );
        expect(
          tester.widget<FadeTransition>(fade.first).opacity.value,
          inExclusiveRange(0.8, 1.0),
        );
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
}
