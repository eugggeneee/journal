import 'package:flutter/rendering.dart'
    show RenderClipRRect, RenderPhysicalShape;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/schedule/day_header_size.dart';
import 'package:journal/ui/schedule/schedule_action_deck.dart';
import 'package:journal/ui/schedule/week_swipe.dart';
import 'package:material_ui/material_ui.dart';

final date = DateTime(2026, 12, 18);
const field = ValueKey('persistent-field');

Widget panel(Widget content, {bool reduced = false, int level = 0}) =>
    MaterialApp(
      home: MotionPolicy(
        level: level,
        child: MediaQuery(
          data: MediaQueryData(
            size: const Size(320, 680),
            disableAnimations: reduced,
            textScaler: const TextScaler.linear(2),
          ),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: Center(
                child: SizedBox(width: 320, child: Center(child: content)),
              ),
            ),
          ),
        ),
      ),
    );

void main() {
  setUp(() {
    final old = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = old);
  });

  for (final hz in [60, 120]) {
    final tick = Duration(microseconds: hz == 120 ? 8333 : 16666);
    testWidgets('date ink bends without moving either reading line: ${hz}Hz', (
      t,
    ) async {
      Widget screen(bool on, {bool reduce = false, int level = 0}) => panel(
        SizedBox(
          width: 48,
          height: 74,
          child: CalendarDate(date: date, onTap: () {}, selected: on),
        ),
        reduced: reduce,
        level: level,
      );
      Finder mask() =>
          find.byWidgetPredicate((w) => w is ClipRRect && w.clipper != null);
      RRect read() {
        final render = t.renderObject<RenderClipRRect>(mask());
        return render.clipper!.getClip(render.size);
      }

      await t.pumpWidget(screen(false));
      await t.pumpWidget(screen(true));
      await t.pump(tick * (hz == 120 ? 4 : 2));
      final frontier = read();
      expect(frontier.trRadiusX - frontier.tlRadiusX, greaterThan(1.0));
      expect(frontier.tlRadiusX, frontier.brRadiusX);
      Finder label(String face) => find.descendant(
        of: find.byKey(ValueKey('date-$face-face')),
        matching: find.text('${date.day}'),
      );
      expect(t.getRect(label('active')), t.getRect(label('rest')));
      await t.pumpWidget(screen(false));
      expect(read(), frontier);
      await t.pump(tick);
      expect(read().width, lessThan(frontier.width));
      await t.pumpWidget(screen(true, level: 1));
      expect(read().trRadiusX, read().tlRadiusX);
      await t.pumpWidget(screen(false, reduce: true));
      expect(mask(), findsNothing);
      expect(t.hasRunningAnimations, isFalse);
    });

    testWidgets('calendar selection deforms the ink, not the glyph: ${hz}Hz', (
      t,
    ) async {
      Widget show(bool on, {bool reduce = false}) => panel(
        SizedBox(
          width: 48,
          child: CalendarDayCell(
            date: date,
            onTap: () {},
            isStart: on,
            isEnd: on,
          ),
        ),
        reduced: reduce,
      );
      final glyph = find.text('${date.day}');
      final ink = find.byKey(const ValueKey('calendar-disc-pose'));
      await t.pumpWidget(show(false));
      final center = t.getCenter(glyph);
      await t.pumpWidget(show(true));
      await t.pump(tick * (hz == 120 ? 4 : 2));
      final pose = t.widget<Transform>(ink).transform;
      expect(pose.entry(0, 0), greaterThan(1.05));
      expect(pose.entry(1, 1), lessThan(.97));
      expect(glyph, findsOneWidget);
      expect(t.getCenter(glyph), center);
      await t.pumpWidget(show(false));
      expect(t.widget<Transform>(ink).transform, pose);
      await t.pumpWidget(show(true, reduce: true));
      expect(t.widget<Transform>(ink).transform.isIdentity(), isTrue);
      expect(t.getCenter(glyph), center);
      expect(find.byType(ShaderMask), findsNothing);
    });
  }

  testWidgets(
    'route-owned material corners rejoin after an interrupted close',
    (t) async {
      late BuildContext source;
      final options = <ScheduleDeckOption>[
        for (final title in ['Пометка', 'Задание', 'Пропуск'])
          (title, Icons.add, 'Записи дня', () {}),
      ];
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              source = context;
              return const Scaffold();
            },
          ),
        ),
      );
      final route = scheduleActionDeckRoute(source, options, date: date);
      Navigator.of(source).push(route);
      await t.pump();
      final row = find.byKey(const ValueKey('schedule-action-row-1'));
      final height = t.getSize(row).height;
      bool cornerPainted() {
        final clip = t.renderObject<RenderPhysicalShape>(
          find.descendant(of: row, matching: find.byType(PhysicalShape)).first,
        );
        return clip.clipper!.getClip(clip.size).contains(const Offset(4, 4));
      }

      expect(cornerPainted(), isTrue);
      var sawRound = false;
      for (var i = 0; i < 44; i++) {
        await t.pump(const Duration(microseconds: 8333));
        sawRound |= !cornerPainted();
        expect(t.getSize(row).height, height);
      }
      expect(sawRound, isTrue);
      await t.pumpAndSettle();
      expect(cornerPainted(), isTrue);
      // User drags down then returns to the exact open state. No second
      // animation or underlying page pop is allowed after release.
      final g = await t.startGesture(
        t.getCenter(find.byType(BottomSheet)).translate(0, -95),
      );
      await g.moveBy(const Offset(0, 26));
      await t.pump();
      await g.moveBy(const Offset(0, -26));
      await t.pump();
      await g.cancel();
      await t.pumpAndSettle();
      expect(cornerPainted(), isTrue);
      expect(route.isCurrent, isTrue);
      Navigator.of(source).pop();
      await t.pumpAndSettle();
      expect(row, findsNothing);
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    're-grabbing a weekly edge preserves tilt; accessibility flattens it',
    (t) async {
      final events = <int>[];
      Widget show({bool reduced = false}) => panel(
        WeekSwipe(
          onShift: events.add,
          header: const SizedBox(width: double.infinity, height: 48),
          agenda: const ColoredBox(key: ValueKey('page'), color: Colors.indigo),
        ),
        reduced: reduced,
      );
      await t.pumpWidget(show());
      final page = find.byKey(const ValueKey('page'));
      final edge = find.byKey(const ValueKey('week-page-lift'));
      final full = t.getRect(page);
      double r() => t.widget<SchedulePageEdge>(edge).radius;
      final g = await t.startGesture(full.center);
      await g.moveBy(const Offset(-30, 0));
      await t.pump();
      await g.moveBy(const Offset(-21, 0));
      await t.pump();
      expect(r(), lessThan(-8));
      final held = r();
      await t.pump(const Duration(milliseconds: 60));
      expect(r(), held);
      await t.pumpWidget(show(reduced: true));
      expect(r(), 0);
      await g.moveBy(const Offset(-9, 0));
      await t.pump();
      await t.pumpWidget(show());
      expect(
        r(),
        0,
        reason: 'restoring motion must not replay old finger travel',
      );
      await g.moveBy(const Offset(-10, 0));
      await t.pump();
      final regrab = r();
      expect(regrab, inExclusiveRange(held, 0.0));
      await g.cancel();
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      expect(r(), inInclusiveRange(regrab, 0));
      await t.pumpWidget(show(reduced: true));
      expect(r(), 0);
      expect(t.getRect(page), full);
      expect(events, isEmpty);
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets('header motion change preserves the live focused subtree', (
    t,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    Widget screen(bool reduce, double height) => panel(
      DayHeaderSize(
        child: SizedBox(
          height: height,
          child: TextField(key: field, focusNode: focus),
        ),
      ),
      reduced: reduce,
    );
    await t.pumpWidget(screen(false, 56));
    focus.requestFocus();
    await t.pump();
    final editor = t.state(find.byKey(field));
    await t.pumpWidget(screen(false, 92));
    await t.pump(const Duration(milliseconds: 40));
    await t.pumpWidget(screen(true, 92));
    expect(t.getSize(find.byType(DayHeaderSize)).height, 92);
    expect(t.state(find.byKey(field)), same(editor));
    expect(focus.hasFocus, isTrue);
    await t.pumpWidget(screen(false, 92));
    expect(t.state(find.byKey(field)), same(editor));
  });
}
