import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(super.store);
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async =>
      const DayState(DayStatus.dayOff);
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

final _badge = find.byWidgetPredicate(
  (w) => w is CookieIcon && w.icon == Icons.more_vert_rounded,
  description: 'Schedule More CookieIcon',
);
const _frame = Duration(microseconds: 16667);

ColorScheme _scheme(WidgetTester t) => Theme.of(t.element(_badge)).colorScheme;
ColorScheme _dark(WidgetTester t) =>
    t.widget<MaterialApp>(find.byType(MaterialApp)).darkTheme!.colorScheme;
Color _rendered(WidgetTester t) =>
    (t
                .renderObject<RenderDecoratedBox>(
                  find
                      .descendant(
                        of: _badge,
                        matching: find.byWidgetPredicate(
                          (w) =>
                              w is DecoratedBox &&
                              w.decoration is ShapeDecoration,
                        ),
                      )
                      .first,
                )
                .decoration
            as ShapeDecoration)
        .color!;
Color _desired(WidgetTester t) {
  final icon = t.widget<CookieIcon>(_badge);
  return icon.bg ?? iconTone(_scheme(t)).bg;
}

double _delta(Color a, Color b) =>
    255 *
    math.sqrt(
      (a.r - b.r) * (a.r - b.r) +
          (a.g - b.g) * (a.g - b.g) +
          (a.b - b.b) * (a.b - b.b),
    );

Future<AppStore> _mount(WidgetTester t, {GlobalKey? boundary}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(393, 852);
  addTearDown(t.view.reset);
  addTearDown(() => Motion.level = 0);
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
  SharedPreferences.setMockInitialValues({
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = '6312'
    ..onboarded = true
    ..themeColor = 'default'
    ..autoRefresh = false
    ..haptics = false
    ..motion = 0;
  store.setThemeMode(1);
  await t.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: JournalApp(store: store, repo: _LocalRepo(store)),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(
    find.descendant(
      of: find.byType(NavigationBar),
      matching: find.text('Расписание'),
    ),
  );
  await t.pumpAndSettle();
  expect(_badge, findsOneWidget);
  expect(_rendered(t), _desired(t));
  return store;
}

Future<Uint8List> _pixels(WidgetTester t, GlobalKey key) async =>
    (await t.runAsync(() async {
      final rb =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await rb.toImage(pixelRatio: 1);
      try {
        return (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!
            .buffer
            .asUint8List();
      } finally {
        image.dispose();
      }
    }))!;

Future<void> _paletteStart(WidgetTester t, AppStore store) async {
  store.setThemeMode(2);
  await t.pump();
  for (var i = 0; i < 5; i++) {
    await t.pump(_frame);
  }
  expect(_scheme(t), isNot(_dark(t)));
  expect(t.hasRunningAnimations, isTrue);
}

void main() {
  for (final mode in ['App-Off', 'OS-Reduce']) {
    testWidgets(
      'actual palette interruption settles visual surface and timers: $mode',
      (t) async {
        final boundary = GlobalKey();
        final store = await _mount(t, boundary: boundary);
        await _paletteStart(t, store);
        final startDistance = _delta(_scheme(t).surface, _dark(t).surface);
        if (mode == 'App-Off') {
          store.setMotion(2);
        } else {
          t.platformDispatcher.accessibilityFeaturesTestValue =
              const FakeAccessibilityFeatures(disableAnimations: true);
        }
        await t.pump();
        await t.pump();
        final actual = _scheme(t);
        final target = _dark(t);
        final pending = t.binding.transientCallbackCount;
        // ignore: avoid_print
        print(
          '$mode immediately: surface delta before=$startDistance after=${_delta(actual.surface, target.surface)}; badge lag=${_delta(_rendered(t), _desired(t))}; callbacks=$pending',
        );
        expect(
          actual == target,
          isTrue,
          reason: 'Reduce Motion finishes the actual palette immediately.',
        );
        expect(_rendered(t), _desired(t));
        final firstPaint = await _pixels(t, boundary);
        // Flutter Material has fixed-duration default text/shadow controllers
        // which cannot be replaced without replacing the Material/Scaffold.
        // Verify there is no lingering palette owner or local hue tween.
        for (final element
            in find
                .byWidgetPredicate((w) => w is ImplicitlyAnimatedWidget)
                .evaluate()) {
          final state = (element as StatefulElement).state;
          if (state is ImplicitlyAnimatedWidgetState) {
            // ignore: invalid_use_of_protected_member
            if (state.controller.isAnimating) {
              expect(
                element.widget is AnimatedPhysicalModel ||
                    element.widget is AnimatedDefaultTextStyle,
                isTrue,
                reason:
                    'Unexpected active local animation: ${element.widget.runtimeType}',
              );
              expect(
                (element.widget as ImplicitlyAnimatedWidget).duration,
                lessThanOrEqualTo(const Duration(milliseconds: 200)),
              );
            }
          }
        }
        if (mode == 'App-Off') {
          store.setMotion(0);
        } else {
          t.platformDispatcher.clearAccessibilityFeaturesTestValue();
        }
        await t.pump();
        await t.pump();
        expect(_scheme(t), target);
        expect(_rendered(t), _desired(t));
        // ignore: avoid_print
        print('$mode re-enable callbacks=${t.binding.transientCallbackCount}');
        expect(
          t.binding.transientCallbackCount,
          lessThanOrEqualTo(pending),
          reason: 'A policy change alone must not start another flight.',
        );
        for (var i = 0; i < 16; i++) {
          await t.pump(_frame);
          expect(_scheme(t), target);
          expect(_rendered(t), _desired(t));
        }
        expect(t.hasRunningAnimations, isFalse);
        final finalPaint = await _pixels(t, boundary);
        var pixelsChanged = 0;
        var maxChannel = 0;
        for (var i = 0; i < firstPaint.length; i += 4) {
          final dr = (firstPaint[i] - finalPaint[i]).abs();
          final dg = (firstPaint[i + 1] - finalPaint[i + 1]).abs();
          final db = (firstPaint[i + 2] - finalPaint[i + 2]).abs();
          final delta = math.max(dr, math.max(dg, db));
          if (delta > 0) pixelsChanged++;
          maxChannel = math.max(maxChannel, delta);
        }
        // ignore: avoid_print
        print(
          '$mode actual pixels changed after native settle: $pixelsChanged/${firstPaint.length ~/ 4}, max channel delta=$maxChannel',
        );
        expect(
          pixelsChanged,
          0,
          reason: 'Native finite callbacks must not change any on-screen palette pixels.',
        );
        expect(maxChannel, 0);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
      },
    );
  }

  testWidgets(
    'actual palette reversal retains a focused task editor and its route',
    (t) async {
      final store = await _mount(t);
      showTaskSheet(t.element(find.byType(SchedulePage)), subject: 'Алгебра');
      await t.pumpAndSettle();
      final field = find.byType(TextField).first;
      await t.showKeyboard(field);
      final editable = find.descendant(
        of: field,
        matching: find.byType(EditableText),
      );
      final editing = t.state<EditableTextState>(editable);
      const draft = TextEditingValue(
        text: 'Практическая работа',
        selection: TextSelection(baseOffset: 3, extentOffset: 8),
      );
      t.testTextInput.updateEditingValue(draft);
      await t.pump();
      final controller = editing.widget.controller;
      final focus = editing.widget.focusNode;
      final route = ModalRoute.of(editing.context);
      final nav = Navigator.of(editing.context);
      ColorScheme palette() => Theme.of(editing.context).colorScheme;
      final light = palette();
      expect(focus.hasFocus, isTrue);
      void retained() {
        expect(t.state(editable), same(editing));
        expect(editing.widget.controller, same(controller));
        expect(controller.value, draft);
        expect(editing.widget.focusNode, same(focus));
        expect(focus.hasFocus, isTrue);
        expect(ModalRoute.of(editing.context), same(route));
        expect(Navigator.of(editing.context), same(nav));
      }

      store.setThemeMode(2);
      await t.pump();
      for (var i = 0; i < 5; i++) {
        await t.pump(_frame);
      }
      final first = palette();
      expect(first, isNot(light));
      expect(first, isNot(_dark(t)));
      retained();
      store.setThemeMode(1);
      await t.pump();
      expect(
        palette(),
        first,
        reason: 'Reverse starts at the currently painted palette.',
      );
      retained();
      await t.pump(_frame);
      final reverse = palette();
      expect(
        _delta(reverse.surface, light.surface),
        lessThan(_delta(first.surface, light.surface)),
      );
      retained();
      store.setThemeMode(2);
      await t.pump();
      expect(palette(), reverse);
      await t.pump(_frame);
      store.setMotion(2);
      await t.pump();
      await t.pump();
      expect(palette(), _dark(t));
      retained();
      store.setMotion(0);
      await t.pump();
      retained();
      Navigator.of(editing.context).pop();
      await t.pumpAndSettle();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );

  testWidgets(
    'actual CookieIcon paint has no hue lag at outer palette endpoint',
    (t) async {
      final store = await _mount(t);
      store.setThemeMode(2);
      await t.pump();
      var maxLag = 0.0;
      var finish = -1;
      var finalLag = 0.0;
      var callbacks = -1;
      for (var i = 1; i < 50; i++) {
        await t.pump(_frame);
        final lag = _delta(_rendered(t), _desired(t));
        maxLag = math.max(maxLag, lag);
        if (_scheme(t) == _dark(t)) {
          finish = i;
          finalLag = lag;
          callbacks = t.binding.transientCallbackCount;
          break;
        }
      }
      // ignore: avoid_print
      print(
        'normal palette: end frame=$finish; max sRGB delta=$maxLag; endpoint delta=$finalLag; callbacks=$callbacks',
      );
      expect(finish, greaterThan(0));
      expect(
        maxLag,
        lessThan(1.0),
        reason: 'Every sampled palette frame must use the current painted hue.',
      );
      expect(
        finalLag,
        lessThan(1.0),
        reason:
            'Painted badge should already match the completed outer palette.',
      );
      await t.pumpAndSettle();
      expect(_rendered(t), _desired(t));
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );
}
