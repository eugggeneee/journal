import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/data/models.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/home/day_progress_rail.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

const _entries = [LessonEntry(subject: 'Математика', room: '214', teacher: '')];
const _slots = [
  LessonSlot(number: 1, entries: _entries),
  LessonSlot(number: 2, entries: _entries),
  LessonSlot(number: 3, entries: _entries),
  LessonSlot(number: 4, entries: _entries),
];
const _profile = BellProfile(
  slots: {
    1: BellSlot(start: 500, end: 595, breakStart: 545, breakEnd: 555),
    2: BellSlot(start: 615, end: 710),
    3: BellSlot(start: 740, end: 835),
    4: BellSlot(start: 850, end: 945),
  },
);

Finder _part(String id) => find.byKey(ValueKey('home-day-$id'));
final _rail = find.byKey(const ValueKey('home-timeline-track'));

Future<void> _screen(
  WidgetTester tester, {
  required int minute,
  List<LessonSlot> slots = _slots,
  BellProfile profile = _profile,
  Brightness theme = Brightness.dark,
  double width = 392,
  double scale = 1,
  bool compact = false,
  bool reduce = false,
  ValueChanged<LessonSlot>? open,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('default', theme),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: reduce,
        ),
        child: navigator!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: width,
            child: DayBar(
              slots: slots,
              profile: profile,
              minute: minute,
              fg: theme == Brightness.dark ? Colors.white : Colors.indigo,
              bg: theme == Brightness.dark
                  ? Colors.indigo.shade900
                  : Colors.white,
              compact: compact,
              onOpen: open ?? (_) {},
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  testWidgets(
    'шкала останавливает отрисовку вне экрана, вне вкладки, под маршрутом и в фоне',
    (tester) async {
      final scroll = ScrollController();
      final selected = ValueNotifier(true);
      final navigator = GlobalKey<NavigatorState>();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigator,
          home: Scaffold(
            body: ValueListenableBuilder<bool>(
              valueListenable: selected,
              builder: (_, active, child) =>
                  TabWorkMode(active: active, child: child!),
              child: SingleChildScrollView(
                controller: scroll,
                child: const Column(
                  children: [
                    SizedBox(
                      height: 7,
                      width: 280,
                      child: DayProgressRail(
                        progress: .6,
                        inLesson: true,
                        ink: Colors.white,
                        track: Colors.indigo,
                      ),
                    ),
                    SizedBox(height: 1800),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> check(bool running) async {
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 800));
        expect(tester.hasRunningAnimations, running);
      }

      await check(true);
      scroll.jumpTo(500);
      await check(false);
      scroll.jumpTo(0);
      await check(true);
      selected.value = false;
      await check(false);
      selected.value = true;
      await check(true);
      navigator.currentState!.push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Следующий экран')),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      navigator.currentState!.pop();
      await check(true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await check(false);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await check(true);
      await tester.pumpWidget(const SizedBox.shrink());
      expect(tester.hasRunningAnimations, isFalse);
      scroll.dispose();
      selected.dispose();
    },
  );

  testWidgets(
    'во время пары фаза движется без изменения позиции и перестроения цифр, на паузе и при reduce motion останавливается',
    (tester) async {
      final wave = find.byKey(const ValueKey('home-day-wave'));
      Future<List<int>> pixels() async {
        final result = await tester.runAsync(() async {
          final image = await tester
              .renderObject<RenderRepaintBoundary>(wave)
              .toImage(pixelRatio: 2);
          try {
            return (await image.toByteData())!.buffer.asUint8List();
          } finally {
            image.dispose();
          }
        });
        return result!;
      }

      await _screen(tester, minute: 685);
      await tester.pump(const Duration(milliseconds: 650));
      final numbers = [
        for (var i = 1; i <= 4; i++) tester.widget<Text>(find.text('$i')),
      ];
      final first = await pixels();
      await tester.pump(const Duration(milliseconds: 410));
      expect(listEquals(first, await pixels()), isFalse);
      expect([
        for (var i = 1; i <= 4; i++) tester.widget<Text>(find.text('$i')),
      ], numbers);
      for (final m in [710, 550, 946, 450]) {
        await _screen(tester, minute: m);
        await tester.pumpAndSettle();
        final still = await pixels();
        await tester.pump(const Duration(milliseconds: 410));
        expect(listEquals(still, await pixels()), isTrue);
        expect(tester.hasRunningAnimations, isFalse);
      }
      await _screen(tester, minute: 685, reduce: true);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
      final still = await pixels();
      await tester.pump(const Duration(milliseconds: 410));
      expect(listEquals(still, await pixels()), isTrue);
      Motion.level = 1;
      addTearDown(() => Motion.level = 0);
      await _screen(tester, minute: 685);
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'нажатие расширяет рисунок, сохраняет высоту, края ряда и исходные зоны касания',
    (tester) async {
      final opened = <LessonSlot>[];
      final node = _part('node-2');
      final visual = find.byKey(
        const ValueKey('home-day-visual-home-day-node-2'),
      );
      final neighbor = find.byKey(
        const ValueKey('home-day-visual-home-day-pause-595-615'),
      );
      await _screen(tester, minute: 450, open: opened.add);
      await tester.pumpAndSettle();
      final original = tester.getRect(node),
          originalRail = tester.getRect(_rail);
      final before = tester.getRect(visual), other = tester.getRect(neighbor);
      final gesture = await tester.startGesture(original.center);
      await tester.pump(const Duration(milliseconds: 120));
      await tester.pump(const Duration(milliseconds: 220));
      expect(tester.getRect(visual).width, greaterThan(before.width));
      expect(tester.getRect(neighbor).width, lessThan(other.width));
      expect(tester.getRect(node), original);
      expect(tester.getRect(_rail), originalRail);
      await gesture.cancel();
      await tester.pumpAndSettle();
      expect(tester.getRect(visual), before);
      expect(opened, isEmpty);
      await tester.tap(node);
      expect(opened, [_slots[1]]);
    },
  );

  testWidgets('паузы внутри и между парами используют реальные звонки', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final opens = <LessonSlot>[];
    await _screen(tester, minute: 550, open: opens.add);
    expect(_part('pause-545-555'), findsNothing);
    expect(_part('node-1'), findsOneWidget);
    expect(find.text('1'), findsOneWidget);
    expect(_part('pause-710-740'), findsOneWidget);
    expect(
      tester.getSize(_part('pause-710-740')).width,
      greaterThan(tester.getSize(_part('pause-595-615')).width),
    );
    expect(find.text('Перерыв · 10 мин'), findsOneWidget);
    expect(
      find.bySemanticsLabel(
        '1 пара, Математика, 08:20, перерыв внутри пары, 09:05–09:15, сейчас на перерыве',
      ),
      findsOneWidget,
    );
    await tester.tap(_part('node-1'));
    expect(opens, [_slots.first]);
    await _screen(tester, minute: 575);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('1 пара · до 09:55'), findsOneWidget);
    await _screen(tester, minute: 721);
    await tester.pumpAndSettle();
    expect(find.text('Перерыв · 30 мин'), findsOneWidget);
    expect(
      find.bySemanticsLabel('Перерыв, 11:50–12:20, 30 мин, сейчас'),
      findsOneWidget,
    );
    await _screen(tester, minute: 945);
    await tester.pumpAndSettle();
    expect(find.text('День завершён'), findsOneWidget);
    semantics.dispose();
  });

  testWidgets(
    'положение сегментов не скачет при переходе пара — перерыв — пара',
    (tester) async {
      await _screen(tester, minute: 708);
      final a = _part('node-2'),
          b = _part('pause-710-740'),
          c = _part('node-3');
      final bounds = [
        for (final part in [a, b, c]) tester.getRect(part),
      ];
      for (final m in [710, 725, 740]) {
        await _screen(tester, minute: m);
        for (final offset in [0, 80, 240]) {
          await tester.pump(Duration(milliseconds: offset));
          expect([
            for (final part in [a, b, c]) tester.getRect(part),
          ], bounds);
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pump(const Duration(milliseconds: 600));
    },
  );

  testWidgets('320dp, крупный шрифт, обе темы и свёрнутая карточка', (
    tester,
  ) async {
    final slots = [
      for (var i = 1; i <= 7; i++) LessonSlot(number: i, entries: _entries),
    ];
    final profile = BellProfile(
      slots: {
        for (var i = 1; i <= 7; i++)
          i: BellSlot(
            start: 450 + i * 90,
            end: 520 + i * 90,
            breakStart: 475 + i * 90,
            breakEnd: 485 + i * 90,
          ),
      },
    );
    for (final theme in Brightness.values) {
      for (final slim in [false, true]) {
        await _screen(
          tester,
          profile: profile,
          slots: slots,
          minute: 600,
          theme: theme,
          compact: slim,
          width: 280,
          scale: 2,
          reduce: true,
        );
        final rect = tester.getRect(_rail);
        expect(rect.width, 280);
        expect(tester.getRect(_part('node-1')).left, rect.left);
        expect(tester.getRect(_part('node-7')).right, rect.right);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'не придумывает перерыв при выключенных звонках и в одиночной паре',
    (tester) async {
      await _screen(
        tester,
        minute: 650,
        slots: _slots.skip(1).take(1).toList(),
      );
      expect(_part('node-2'), findsOneWidget);
      expect(find.text('перерывы'), findsNothing);
      expect(
        tester.getSize(_part('node-2')).width,
        tester.getSize(_rail).width,
      );
      await _screen(tester, minute: 650, profile: const BellProfile());
      expect(_rail, findsNothing);
    },
  );
}
