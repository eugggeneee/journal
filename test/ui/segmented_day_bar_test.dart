import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/data/models.dart';
import 'package:journal/ui/home/day_bar.dart';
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
    'активная карточка уступает место следующей; пружина непрерывна при прерывании, ряд без полосы и не тикает в покое',
    (tester) async {
      final parts = [
        'node-1',
        'pause-595-615',
        'node-2',
        'pause-710-740',
        'node-3',
        'pause-835-850',
        'node-4',
      ];
      double w(String id) => tester.getSize(_part(id)).width;
      void geometry() {
        final track = tester.getRect(_rail);
        final boxes = [for (final id in parts) tester.getRect(_part(id))];
        expect(boxes.first.left, closeTo(track.left, .001));
        expect(boxes.last.right, closeTo(track.right, .001));
        for (var i = 1; i < boxes.length; i++)
          expect(boxes[i].left - boxes[i - 1].right, closeTo(3, .001));
        expect([
          for (final id in ['node-1', 'node-2', 'node-3', 'node-4']) w(id),
        ], everyElement(greaterThanOrEqualTo(47.8)));
      }

      await _screen(tester, minute: 490);
      await tester.pumpAndSettle();
      final rest = w('node-2'), neighbor = tester.getRect(_part('node-3')).left;
      await _screen(tester, minute: 707);
      expect(w('node-2'), closeTo(rest, .001));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 90));
      geometry();
      final intermediate = w('node-2');
      expect(intermediate, greaterThan(rest + 3));
      await tester.pumpAndSettle();
      expect(w('node-2'), greaterThan(rest * 1.14));
      expect(tester.getRect(_part('node-3')).left, greaterThan(neighbor));
      expect(tester.hasRunningAnimations, isFalse);
      final peak = w('node-2');
      await _screen(tester, minute: 710);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 75));
      geometry();
      final beforeInterrupt = w('node-2');
      expect(beforeInterrupt, lessThan(peak));
      await _screen(tester, minute: 740);
      expect(w('node-2'), closeTo(beforeInterrupt, .001));
      for (var i = 0; i < 32; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        geometry();
      }
      await tester.pumpAndSettle();
      expect(w('node-3'), greaterThan(rest * 1.12));
      expect(tester.hasRunningAnimations, isFalse);
      expect(find.byKey(const ValueKey('home-day-wave')), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'нажатие расширяет саму зону нажатия: край открывает только текущую пару, отмена не открывает ничего',
    (tester) async {
      final opened = <LessonSlot>[];
      await _screen(tester, minute: 490, open: opened.add);
      await tester.pumpAndSettle();
      final plain = tester.getRect(_part('node-2'));
      await _screen(tester, minute: 640, open: opened.add);
      await tester.pumpAndSettle();
      final active = tester.getRect(_part('node-2'));
      expect(active.width, greaterThan(plain.width));
      final g = await tester.startGesture(active.center);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(tester.getSize(_part('node-2')).width, greaterThan(active.width));
      await tester.pumpAndSettle();
      expect(
        tester.getSize(_part('node-2')).width,
        closeTo(active.width * 1.15, .001),
      );
      expect(tester.getRect(_rail).width, 392);
      await g.cancel();
      await tester.pumpAndSettle();
      expect(opened, isEmpty);
      expect(
        tester.getSize(_part('node-2')).width,
        closeTo(active.width, .001),
      );
      final edge = Offset(active.left + 1, active.center.dy);
      expect(plain.contains(edge), isFalse);
      await tester.tapAt(edge);
      expect(opened, [_slots[1]]);
      await tester.pumpAndSettle();
    },
  );

  testWidgets(
    'при отключённом движении фокус сразу точный, при спокойном нет отскока, минуты не двигают границы',
    (tester) async {
      final node = _part('node-2');
      await _screen(tester, minute: 450, reduce: true);
      final start = tester.getSize(node).width;
      await _screen(tester, minute: 620, reduce: true);
      final target = tester.getSize(node).width;
      expect(target, greaterThan(start));
      expect(tester.hasRunningAnimations, isFalse);
      await _screen(tester, minute: 630, reduce: true);
      expect(tester.getSize(node).width, target);
      Motion.level = 1;
      addTearDown(() => Motion.level = 0);
      await _screen(tester, minute: 450);
      await tester.pumpAndSettle();
      await _screen(tester, minute: 620);
      double last = start;
      for (var i = 0; i < 30; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final next = tester.getSize(node).width;
        expect(next, greaterThanOrEqualTo(last - .001));
        expect(next, lessThanOrEqualTo(target + .001));
        last = next;
      }
      await tester.pumpAndSettle();
      expect(tester.hasRunningAnimations, isFalse);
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
        '1-я пара, Математика, 08:20, перерыв внутри пары, 09:05–09:15, сейчас на перерыве',
      ),
      findsOneWidget,
    );
    await tester.tap(_part('node-1'));
    expect(opens, [_slots.first]);
    await _screen(tester, minute: 575);
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('1-я пара · до 09:55'), findsOneWidget);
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
    '6–7 пар: быстрые смены цели не сужают соседей ниже минимальной ширины и не разрывают ряд',
    (tester) async {
      for (final count in [6, 7]) {
        final slots = [
          for (var i = 0; i < count; i++)
            LessonSlot(number: i + 1, entries: _entries),
        ];
        int start(int i) => 480 + i * 90;
        final profile = BellProfile(
          slots: {
            for (var i = 0; i < count; i++)
              i + 1: BellSlot(start: start(i), end: start(i) + 70),
          },
        );
        final keys = [
          for (var i = 0; i < count; i++) ...[
            'node-${i + 1}',
            if (i + 1 < count) 'pause-${start(i) + 70}-${start(i + 1)}',
          ],
        ];
        for (final width in [200.0, 280.0, 320.0, 480.0]) {
          Future<void> at(int minute) => _screen(
            tester,
            slots: slots,
            profile: profile,
            width: width,
            scale: 2,
            minute: minute,
          );
          await at(450);
          await tester.pumpAndSettle();
          final initial = [for (final key in keys) tester.getRect(_part(key))];
          final gap = initial[1].left - initial[0].right;
          final minimum = [
            for (var i = 0; i < keys.length; i++)
              i.isOdd
                  ? (initial[i].width * .8).clamp(0, 7)
                  : initial[i].width >= 48
                  ? 48.0
                  : (initial[i].width * .84).clamp(
                      initial[i].width.clamp(0, 24),
                      initial[i].width,
                    ),
          ];
          for (var step = 0; step < 18; step++) {
            final i = (step * 5 + step ~/ 3) % count;
            await at(start(i) + (step % 3 == 0 ? 71 : 22));
            for (final delta in [17, 54]) {
              await tester.pump(Duration(milliseconds: delta));
              final rects = [
                for (final key in keys) tester.getRect(_part(key)),
              ];
              expect(rects.first.left, closeTo(initial.first.left, .00001));
              expect(rects.last.right, closeTo(initial.last.right, .00001));
              for (var k = 0; k < keys.length; k++) {
                expect(
                  rects[k].width,
                  greaterThanOrEqualTo(minimum[k] - .00001),
                  reason: '$count/$width/$step/$k',
                );
                if (k > 0)
                  expect(
                    rects[k].left - rects[k - 1].right,
                    closeTo(gap, .00001),
                  );
              }
            }
          }
          await tester.pumpAndSettle();
          expect(tester.hasRunningAnimations, isFalse);
          expect(tester.takeException(), isNull);
        }
      }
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
