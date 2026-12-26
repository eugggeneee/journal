import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/kit/sheets/select_sheet.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/theme/page_transitions.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() => Motion.level = 0);
  tearDown(() => Motion.level = 0);
  for (final (hz, direction) in [
    (60, TextDirection.ltr),
    (120, TextDirection.rtl),
  ]) {
    testWidgets('Tab title follows its own pane through reversal, $hz Hz', (
      t,
    ) async {
      final pages = [
        for (final title in ['A', 'B', 'C'])
          SizedBox.expand(
            key: ValueKey('page-$title'),
            child: Align(alignment: Alignment.topLeft, child: PageTitle(title)),
          ),
      ];
      var selected = 0, level = 0;
      late StateSetter update;
      await t.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: direction,
            child: StatefulBuilder(
              builder: (_, set) {
                update = set;
                return MotionPolicy(
                  level: level,
                  child: TabSwitcher(index: selected, children: pages),
                );
              },
            ),
          ),
        ),
      );
      double ink(String name) =>
          t.getTopLeft(find.text(name)).dx -
          t.getTopLeft(find.byKey(ValueKey('page-$name'))).dx;
      final base = ink('A');
      final sign = direction == TextDirection.ltr ? 1 : -1;
      final step = Duration(microseconds: (1000000 / hz).round());
      update(() => selected = 2);
      await t.pump();
      var maximum = 0.0;
      for (var i = 0; i < hz ~/ 7; i++) {
        await t.pump(step);
        final dx = (ink('C') - base) * sign;
        expect(dx, inInclusiveRange(0, 8.001));
        if (dx > maximum) maximum = dx;
      }
      expect(maximum, greaterThan(6.5));
      final before = ink('A');
      update(() => selected = 0);
      await t.pump();
      expect(ink('A'), closeTo(before, .001));
      update(() => level = 2);
      await t.pump();
      expect(ink('A'), closeTo(base, .001));
      update(() => level = 0);
      await t.pump();
      await t.pump(step);
      expect(ink('A'), closeTo(base, .001));
      // Calm keeps the established whole-page handoff without the ink lag.
      update(() {
        level = 1;
        selected = 1;
      });
      await t.pump();
      await t.pump(const Duration(milliseconds: 104));
      expect(ink('B'), closeTo(base, .001));
      await t.pumpAndSettle();
      expect(t.hasRunningAnimations, isFalse);
    });
  }

  testWidgets('A fitted title never moves into the adjacent action at 200%', (
    t,
  ) async {
    final clock = AnimationController(vsync: t, value: 1);
    addTearDown(clock.dispose);
    final key = GlobalKey();
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: Center(
              child: SizedBox(
                width: 200,
                child: Row(
                  children: [
                    Expanded(
                      child: JournalRouteTitleTravel(
                        animation: clock,
                        child: PageTitle(
                          'Расписание преподавателя на следующую неделю',
                          key: key,
                        ),
                      ),
                    ),
                    const SizedBox(width: 48, child: Icon(Icons.settings)),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final ink = find.text('Расписание преподавателя на следующую неделю');
    final atRest = t.getRect(ink);
    for (final sample in [.25, .5, .75]) {
      clock.value = sample;
      await t.pump();
      expect(t.getRect(ink), atRest);
      expect(
        t.getRect(ink).right,
        lessThanOrEqualTo(t.getRect(find.byKey(key)).right + .001),
      );
    }
  });

  testWidgets(
    'Routed title uses native progress; reduction never replays over the editor',
    (t) async {
      final level = ValueNotifier<int>(0);
      final nav = GlobalKey<NavigatorState>();
      final text = TextEditingController(text: 'Черновик');
      final focus = FocusNode();
      addTearDown(() {
        level.dispose();
        text.dispose();
        focus.dispose();
      });
      await t.pumpWidget(
        MaterialApp(
          navigatorKey: nav,
          theme: ThemeData(
            pageTransitionsTheme: const PageTransitionsTheme(
              builders: {
                TargetPlatform.android: JournalPageTransitionsBuilder(
                  FadeForwardsPageTransitionsBuilder(),
                ),
              },
            ),
            platform: TargetPlatform.android,
          ),
          builder: (context, child) => ValueListenableBuilder<int>(
            valueListenable: level,
            child: child,
            builder: (_, value, body) =>
                MotionPolicy(level: value, child: body!),
          ),
          home: const Scaffold(),
        ),
      );
      final anchor = GlobalKey();
      final route = MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(key: anchor, children: const [PageTitle('Заголовок')]),
              TextField(controller: text, focusNode: focus),
            ],
          ),
        ),
      );
      nav.currentState!.push(route);
      await t.pump();
      await t.pump(route.transitionDuration * .45);
      double lag() =>
          t.getTopLeft(find.text('Заголовок')).dx -
          t.getTopLeft(find.byKey(anchor)).dx;
      expect(lag(), greaterThan(6));
      focus.requestFocus();
      text.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
      level.value = 2;
      await t.pump();
      expect(lag(), closeTo(0, .01));
      level.value = 0;
      await t.pump(const Duration(milliseconds: 16));
      expect(lag(), closeTo(0, .01));
      await t.pumpAndSettle();
      expect(nav.currentState!.canPop(), isTrue);
      expect(focus.hasFocus, isTrue);
      expect(text.text, 'Черновик');
      expect(
        text.selection,
        const TextSelection(baseOffset: 1, extentOffset: 5),
      );
      nav.currentState!.pop();
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'An open phone sheet morphs a real selection surface without moving its content',
    (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(393, 852);
      addTearDown(t.view.reset);
      final boundary = GlobalKey();
      late StateSetter update;
      var selected = false;
      await t.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('Выбор'),
                onPressed: () => showAdaptiveSheet<void>(
                  context,
                  (_) => SheetScaffold(
                    title: 'Выбрать',
                    children: [
                      StatefulBuilder(
                        builder: (_, set) {
                          update = set;
                          return RepaintBoundary(
                            key: boundary,
                            child: ColoredBox(
                              color: const Color(0xff00ff00),
                              child: OptionTile(
                                first: false,
                                last: false,
                                label: 'Пары',
                                selected: selected,
                                onTap: () => set(() => selected = !selected),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Выбор'));
      await t.pumpAndSettle();
      final tile = find.byType(OptionTile);
      final row = find
          .descendant(of: tile, matching: find.byType(Material))
          .first;
      final shape = () =>
          (t.widget<Material>(row).borderRadius! as BorderRadius);
      final cleanCorner = () => t.runAsync(() async {
        final paint =
            boundary.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = paint.toImageSync();
        try {
          final bytes = (await image.toByteData(
            format: ui.ImageByteFormat.rawRgba,
          ))!;
          final off = (image.width * 4 + 4) * 4;
          return [for (var c = 0; c < 4; c++) bytes.getUint8(off + c)];
        } finally {
          image.dispose();
        }
      });
      final position = t.getRect(find.text('Пары'));
      expect(await cleanCorner(), isNot([0, 255, 0, 255]));
      expect(shape().topLeft.x, JournalLayout.joinedRadius);
      update(() => selected = true);
      await t.pump();
      await t.pump(const Duration(milliseconds: 45));
      final shoulder = shape();
      expect(
        shoulder.topLeft.x,
        inExclusiveRange(JournalLayout.joinedRadius, JournalLayout.shapeXl),
      );
      expect(shoulder.bottomLeft.x, lessThan(shoulder.topLeft.x));
      expect(t.getRect(find.text('Пары')), position);
      update(() => selected = false);
      await t.pump();
      expect(shape().topLeft.x, closeTo(shoulder.topLeft.x, .001));
      await t.pumpAndSettle();
      await t.tap(find.text('Пары'));
      await t.pumpAndSettle();
      expect(await cleanCorner(), [0, 255, 0, 255]);
      expect(shape().topLeft.x, JournalLayout.shapeXl);
      expect(t.getRect(find.text('Пары')), position);
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
      expect(tile, findsNothing);
      expect(t.takeException(), isNull);
    },
  );
}
