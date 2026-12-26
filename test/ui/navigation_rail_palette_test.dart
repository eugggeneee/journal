import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends ScheduleRepo {
  _Repo(super.store);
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

class _RailRig {
  _RailRig(this.t, this.wide);
  final WidgetTester t;
  final bool wide;
  final paint = GlobalKey();
  late ValueChanged<double> sample;
  Finder slot(int i) => find.byKey(ValueKey('compact-phone-rail-$i'));
  Finder pill(int i) => find.descendant(
    of: slot(i),
    matching: find.byWidgetPredicate(
      (w) =>
          w is DecoratedBox &&
          w.decoration is BoxDecoration &&
          (w.decoration as BoxDecoration).borderRadius ==
              BorderRadius.circular(wide ? 20 : 16),
    ),
  );
  Color ink(int i) =>
      (t.widget<DecoratedBox>(pill(i)).decoration as BoxDecoration).color!;
  Color sampledInk(int i) =>
      navigationTone(Theme.of(t.element(slot(i))).colorScheme).bg;
  void expectSample(int i) {
    final actual = ink(i), expected = sampledInk(i);
    expect(actual.r, closeTo(expected.r, .000001));
    expect(actual.g, closeTo(expected.g, .000001));
    expect(actual.b, closeTo(expected.b, .000001));
  }

  void geometry(int i) {
    expect(t.getSize(slot(i)), Size(wide ? 168 : 56, 48));
    expect(t.getSize(pill(i)), Size(wide ? 152 : 44, wide ? 40 : 32));
  }

  bool selected(int i) =>
      t.getSemantics(slot(i)).getSemanticsData().flagsCollection.isSelected ==
      ui.Tristate.isTrue;
  Future<void> capture(String name) async {
    final output = Platform.environment['JOURNAL_RAIL_CAPTURE'];
    if (output == null) return;
    final boundary =
        paint.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    await t.runAsync(() async {
      final image = await boundary.toImage(pixelRatio: 1);
      try {
        final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
        final path = File('$output/$name.png');
        await path.parent.create(recursive: true);
        await path.writeAsBytes(
          bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        );
      } finally {
        image.dispose();
      }
    });
  }
}

Future<_RailRig> _mount(
  WidgetTester t, {
  required bool rtl,
  required bool wide,
}) async {
  final rig = _RailRig(t, wide);
  debugDefaultTargetPlatformOverride = wide
      ? TargetPlatform.android
      : TargetPlatform.iOS;
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = wide ? const Size(1280, 800) : const Size(853, 393);
  t.view.padding = wide
      ? const FakeViewPadding(bottom: 24)
      : const FakeViewPadding(left: 44, right: 36, bottom: 20);
  t.view.viewPadding = t.view.padding;
  addTearDown(() {
    debugDefaultTargetPlatformOverride = null;
    t.view.reset();
  });
  const clean =
      '{"app":"journal","version":3,"settings":{"followThemeIcon":false},"grades":[],"absences":[],"marks":[],"tasks":[]}';
  SharedPreferences.setMockInitialValues({
    'data_v1': clean,
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = '6312'
    ..onboarded = true
    ..autoRefresh = false
    ..haptics = false
    ..motion = 0;
  addTearDown(store.dispose);
  final from = AppTheme.themeFor('default', Brightness.light);
  final to = AppTheme.themeFor('red', Brightness.dark);
  var progress = 0.0;
  // Actual ThemeData samples with the same roles as the app's global palette
  // interpolation. No second AnimatedTheme in this harness: the only place
  // permitted to retarget selection is the rail under test.
  await t.pumpWidget(
    MaterialApp(
      theme: from,
      home: StoreScope(
        store: store,
        repo: _Repo(store),
        child: StatefulBuilder(
          builder: (context, update) {
            rig.sample = (next) => update(() => progress = next);
            return Theme(
              data: ThemeData.lerp(from, to, progress),
              child: Directionality(
                textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                child: RepaintBoundary(key: rig.paint, child: const Shell()),
              ),
            );
          },
        ),
      ),
    ),
  );
  await t.pumpAndSettle();
  return rig;
}

void main() {
  setUpAll(() async {
    if (Platform.environment['JOURNAL_RAIL_CAPTURE'] == null) return;
    for (final (name, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(path))).load();
    }
  });
  tearDown(() => Motion.level = 0);
  for (final (rtl, wide) in [(false, false), (true, true)]) {
    testWidgets(
      'Rail paint follows every palette sample, RTL=$rtl wide=$wide',
      (t) async {
        final r = await _mount(t, rtl: rtl, wide: wide);
        r.expectSample(0);
        expect(r.ink(0).a, 1);
        for (final v in [.22, .49, .73, 1.0, .37, 0.0]) {
          r.sample(v);
          await t.pump(); // no time for an independent color tween
          r.expectSample(0);
          expect(r.ink(0).a, 1);
          r.geometry(0);
        }
        final semantics = t.ensureSemantics();
        final down = await t.startGesture(t.getCenter(r.slot(1)));
        await t.pump(const Duration(milliseconds: 35));
        expect(r.selected(0), isTrue);
        expect(r.selected(1), isFalse);
        await down.up();
        await t.pump();
        await t.pump(const Duration(milliseconds: 42));
        expect(r.selected(1), isTrue);
        final a = r.ink(1).a;
        expect(a, inExclusiveRange(0, 1));
        r.sample(.87);
        await t.pump();
        r.expectSample(1);
        expect(
          r.ink(1).a,
          closeTo(a, .004),
          reason: 'palette tick does not restart selection flight',
        );
        await t.pumpAndSettle();
        expect(r.ink(1), r.sampledInk(1));
        expect(r.ink(0).a, 0);
        r.geometry(1);
        semantics.dispose();
        expect(t.takeException(), isNull);
      },
    );

    testWidgets(
      'Rail rest geometry, hit target, native selection and capture RTL=$rtl wide=$wide',
      (t) async {
        final s = t.ensureSemantics();
        final r = await _mount(t, rtl: rtl, wide: wide);
        final profile = '${rtl ? "rtl" : "ltr"}-${wide ? "tablet" : "phone"}';
        for (var i = 0; i < 4; i++) r.geometry(i);
        final rail = t.getRect(
          find.byKey(const ValueKey('compact-phone-rail')),
        );
        expect(
          rtl ? rail.right : rail.left,
          rtl
              ? t.view.physicalSize.width - t.view.padding.right
              : t.view.padding.left,
        );
        expect(r.selected(0), isTrue);
        expect(r.ink(0), r.sampledInk(0));
        await r.capture('$profile-default');
        r.sample(1);
        await t.pumpAndSettle();
        await t.tap(r.slot(1));
        await t.pumpAndSettle();
        expect(r.selected(0), isFalse);
        expect(r.selected(1), isTrue);
        expect(r.ink(1), r.sampledInk(1));
        expect(r.ink(0).a, 0);
        expect(r.slot(1).hitTestable(), findsOneWidget);
        for (var i = 0; i < 4; i++) r.geometry(i);
        await r.capture('$profile-dark-red');
        s.dispose();
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Rail selection settles immediately on reduced motion and retains last selection',
    (t) async {
      final r = await _mount(t, rtl: false, wide: false);
      final semantics = t.ensureSemantics();
      await t.tap(r.slot(2));
      await t.pump();
      await t.pump(const Duration(milliseconds: 42));
      expect(r.ink(2).a, inExclusiveRange(0, 1));
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(r.selected(2), isTrue);
      expect(r.ink(2), r.sampledInk(2));
      expect(r.ink(0).a, 0);
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pump();
      expect(r.ink(2), r.sampledInk(2));
      await t.tap(r.slot(3));
      await t.pumpAndSettle();
      expect(r.selected(3), isTrue);
      expect(r.ink(3), r.sampledInk(3));
      semantics.dispose();
      expect(t.takeException(), isNull);
    },
  );
}
