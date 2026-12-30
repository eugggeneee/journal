import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _primary = ValueKey('home-primary-pane');
const _overview = ValueKey('home-overview-pane');
const _capture = ValueKey('home-chrome-capture');

class _Repo extends ScheduleRepo {
  _Repo(super.store, this.response, this.refresh);
  final Future<DayState> Function()? refresh;
  final DayState? response;

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    if (force && refresh != null) return refresh!();
    return response ??
        DayState(
          DayStatus.ok,
          schedule: DaySchedule(
            date: date,
            group: store.settings.group,
            fetchedAt: journalNow(),
            slots: const [
              LessonSlot(
                number: 1,
                entries: [
                  LessonEntry(
                    subject: 'Информационные технологии в профессиональной деятельности',
                    room: '201',
                    teacher: 'А. А. Примеров',
                  ),
                ],
              ),
            ],
          ),
        );
  }
}

Future<AppStore> _mount(
  WidgetTester tester, {
  required Brightness brightness,
  required TransparencyMode mode,
  Size size = const Size(402, 874),
  double topInset = 59,
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
  bool contrastingHero = false,
  bool oled = false,
  bool followSystem = false,
  Future<DayState> Function()? refresh,
  TargetPlatform platform = TargetPlatform.iOS,
  DayState? response,
}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('6312');
  store.setAutoRefresh(false);
  for (final id in [kBellWeek, kBellSat]) {
    store.setBellProfile(
      id,
      const BellProfile(slots: {1: BellSlot(start: 0, end: 1439)}),
    );
  }
  final day = studyDay();
  for (var i = 0; i < 3; i++) {
    store.saveTask(
      Task(
        id: 'task-$i',
        due: addDays(day, 1),
        text: 'Подготовить отчёт по результатам практического занятия № $i',
      ),
    );
    store.saveGrade(
      Grade(id: 'grade-$i', value: 9, date: day, subject: 'Информатика $i'),
    );
  }
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = FakeViewPadding(top: topInset, bottom: 20);
  tester.view.viewPadding = tester.view.padding;
  addTearDown(tester.view.reset);
  var theme = AppTheme.themeFor(
    'pink',
    brightness,
    oled: oled,
  ).copyWith(platform: platform);
  if (contrastingHero) {
    theme = theme.copyWith(
      colorScheme: theme.colorScheme.copyWith(
        primaryContainer: const Color(0xfff6f0ff),
        onPrimaryContainer: const Color(0xff222222),
      ),
    );
  }
  await tester.pumpWidget(
    RepaintBoundary(
      key: _capture,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: theme,
        darkTheme: followSystem
            ? AppTheme.themeFor(
                'pink',
                Brightness.dark,
                oled: true,
              ).copyWith(platform: platform)
            : null,
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            disableAnimations: true,
            textScaler: TextScaler.linear(textScale),
          ),
          child: Directionality(
            textDirection: direction,
            child: StoreScope(
              store: store,
              repo: _Repo(store, response, refresh),
              child: navigator!,
            ),
          ),
        ),
        home: Scaffold(
          body: CoreChromeScope(
            topMode: mode,
            bottomMode: TransparencyMode.off,
            bottomInset: 0,
            child: HomePage(onTab: (_) {}, onDay: (_) {}),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

ScrollController _controller(WidgetTester tester, Key pane) => tester
    .widget<CustomScrollView>(
      find.descendant(
        of: find.byKey(pane),
        matching: find.byType(CustomScrollView),
      ),
    )
    .controller!;

Future<void> _stop(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(const SizedBox());
  store.dispose();
}

Future<Uint8List> _frame(WidgetTester t, String label) async =>
    (await t.runAsync(() async {
      final root = t.renderObject<RenderRepaintBoundary>(find.byKey(_capture));
      final picture = await root.toImage();
      try {
        final directory = Platform.environment['JOURNAL_HOME_STATUS_CAPTURE'];
        if (directory != null) {
          Directory(directory).createSync(recursive: true);
          final png = (await picture.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          File('$directory/$label.png')
              .writeAsBytesSync(png.buffer.asUint8List());
        }
        return (await picture.toByteData())!.buffer.asUint8List();
      } finally {
        picture.dispose();
      }
    }))!;

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  testWidgets(
    'pull-to-refresh paints a continuous motif through the status inset',
    (t) async {
      // Variant 04 has a broad, solid lobe which intersects the top edge.
      JournalArtwork.debugVariantOverride = 3;
      addTearDown(() => JournalArtwork.debugVariantOverride = null);
      final waiting = Completer<DayState>();
      var requests = 0;
      final store = await _mount(
        t,
        brightness: Brightness.dark,
        mode: TransparencyMode.expressive,
        refresh: () {
          requests++;
          return waiting.future;
        },
      );
      final surface = find.byType(HeroSurface);
      final header = find.byKey(const ValueKey('home-header-date'));
      final scroll = _controller(t, _primary);
      final hero = t.getRect(surface);
      final date = t.getRect(header);
      final extent = scroll.position.maxScrollExtent;
      final before = await _frame(t, 'refresh-rest');
      final finger = await t.startGesture(const Offset(140, 10));
      for (var i = 0; i < 32; i++) {
        await finger.moveBy(const Offset(0, 12));
        await t.pump(const Duration(milliseconds: 16));
      }
      final pull = -scroll.offset;
      expect(pull, greaterThan(80));
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      final held = await _frame(t, 'refresh-pull');
      // Compare the actual pixels outside both the indicator and the header.
      // The top used to become a solid rectangle down to y = -scroll.offset.
      List<int> pixel(Uint8List bytes, int x, int y) {
        final i = (402 * y + x) * 4;
        return bytes.sublist(i, i + 4);
      }

      final ink = pixel(before, 380, 2);
      expect(ink, isNot(pixel(before, 5, 2)));
      for (var y = 0; y <= pull.ceil() + 3; y++) {
        expect(pixel(held, 380, y), ink, reason: 'art at y=$y, pull=$pull');
      }
      expect(t.getRect(header).top, closeTo(date.top + pull, .001));
      expect(scroll.position.maxScrollExtent, closeTo(extent, .001));
      expect(t.getRect(surface).top, closeTo(0, .001));
      expect(t.getRect(surface).bottom, closeTo(hero.bottom + pull, .001));
      await finger.up();
      for (var i = 0; i < 60; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(t.getRect(surface).top, closeTo(0, .001));
      }
      expect(requests, 1);
      expect(t.getRect(surface), hero);
      await _frame(t, 'refresh-waiting');
      // A resumed foreground reload supersedes the older forced request.
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await t.pump();
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pump();
      waiting.complete(const DayState(DayStatus.error));
      await t.pumpAndSettle();
      expect(find.byType(RefreshProgressIndicator), findsNothing);
      expect(find.text('Не удалось загрузить'), findsNothing);
      expect(t.getRect(surface), hero);
      await _frame(t, 'refresh-resumed');
      await _stop(t, store);
    },
  );

  for (final (theme, oled) in [
    (Brightness.light, false),
    (Brightness.dark, false),
    (Brightness.dark, true),
  ]) {
    testWidgets(
      'all ten artwork surfaces track the pull and fold, $theme OLED=$oled',
      (t) async {
        addTearDown(() => JournalArtwork.debugVariantOverride = null);
        for (var art = 0; art < JournalArtwork.variants; art++) {
          JournalArtwork.debugVariantOverride = art;
          final store = await _mount(
            t,
            brightness: theme,
            oled: oled,
            mode: TransparencyMode.expressive,
            platform: art.isEven ? TargetPlatform.android : TargetPlatform.iOS,
          );
          final scroll = _controller(t, _primary);
          final hero = find.byType(HeroSurface);
          final skin = art == 0
              ? hero
              : find.byKey(const ValueKey('home-hero-artwork'));
          scroll.jumpTo(67);
          await t.pump();
          expect(t.getRect(skin).top, closeTo(-67, .001));
          scroll.jumpTo(0);
          await t.pump();
          final finger = await t.startGesture(const Offset(100, 8));
          for (final folded in [false, true, false]) {
            store.setDayCardFolded(folded);
            await finger.moveBy(const Offset(0, 60));
            await finger.moveBy(const Offset(0, 54));
            await t.pump(const Duration(milliseconds: 16));
            expect(scroll.offset, lessThan(0));
            expect(t.getRect(skin).top, closeTo(0, .001));
            expect(
              t.getRect(skin).bottom,
              closeTo(t.getRect(hero).bottom, .001),
            );
            expect(find.byType(MatteChrome), findsNothing);
            if (Platform.environment.containsKey(
              'JOURNAL_HOME_STATUS_CAPTURE',
            )) {
              final mode = oled ? 'oled' : theme.name;
              final state = folded ? 'folded' : 'expanded';
              await _frame(t, 'pull-$mode-$art-$state');
            }
          }
          await finger.up();
          await t.pumpAndSettle();
          expect(scroll.offset, closeTo(0, .001));
          await _stop(t, store);
        }
      },
    );
  }

  testWidgets(
    'changing the artwork, theme and viewport during overscroll keeps a single hero',
    (t) async {
      JournalArtwork.debugVariantOverride = 0;
      addTearDown(() => JournalArtwork.debugVariantOverride = null);
      addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
      final store = await _mount(
        t,
        brightness: Brightness.light,
        mode: TransparencyMode.soft,
        followSystem: true,
        size: const Size(320, 740),
        textScale: 2,
        response: const DayState(DayStatus.offline),
      );
      final scroll = _controller(t, _primary);
      final finger = await t.startGesture(const Offset(130, 100));
      await finger.moveBy(const Offset(0, 60));
      await finger.moveBy(const Offset(0, 130));
      await t.pump();
      expect(scroll.offset, lessThan(0));
      JournalArtwork.debugVariantOverride = 8;
      t.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      t.view.viewInsets = const FakeViewPadding(bottom: 270);
      await t.pump();
      await t.pump(const Duration(milliseconds: 300));
      final skin = find.byKey(const ValueKey('home-hero-artwork'));
      expect(Theme.of(t.element(skin)).brightness, Brightness.dark);
      expect(t.getRect(skin).top, closeTo(0, .001));
      t.view.resetViewInsets();
      t.view.physicalSize = const Size(1024, 420);
      await t.pump();
      expect(t.getRect(skin).top, closeTo(0, .001));
      await finger.up();
      await t.pumpAndSettle();
      expect(_controller(t, _primary), same(scroll));
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  for (final brightness in Brightness.values) {
    for (final (mode, response) in [
      for (final mode in TransparencyMode.values) (mode, null),
      (TransparencyMode.expressive, const DayState(DayStatus.noGroup)),
      (TransparencyMode.expressive, const DayState(DayStatus.dayOff)),
    ]) {
      testWidgets(
        'true fullscreen: unmasked scrolled pixels at the native status bar: $brightness $mode ${response?.status.name ?? 'lesson'}',
        (t) async {
          final store = await _mount(
            t,
            brightness: brightness,
            mode: mode,
            response: response,
          );
          final scroll = _controller(t, _primary);
          final surface = find.byType(HeroSurface);
          final height = t.getSize(surface).height;
          expect(find.byType(MatteChrome), findsNothing);
          const width = 402;
          final name =
              '${brightness.name}-${mode.name}-${response?.status.name ?? 'lesson'}';
          final before = await _frame(t, '$name-unscrolled');
          const offset = 174;
          expect(height, greaterThan(offset + 100));
          // Recreate the scrolled hero. For each pixel in and below the system
          // status inset, require the same translated source content. The
          // rasterizer rounds the hero's own moving gradient within 2 levels.
          // A tint, blur, gradient, mask or rectangle would change far more.
          scroll.jumpTo(offset.toDouble());
          await t.pumpAndSettle();
          final after = await _frame(t, '$name-scrolled');
          const stride = width * 4;
          var maximumDelta = 0;
          var fringePixels = 0;
          var flatDelta = 0;
          for (var y = 0; y < 100; y++) {
            for (var x = 0; x < width; x++) {
              final srcY = y + offset;
              final src = srcY * stride + x * 4;
              final dst = y * stride + x * 4;
              var delta = 0;
              for (var c = 0; c < 4; c++) {
                final difference = (after[dst + c] - before[src + c]).abs();
                if (difference > delta) delta = difference;
              }
              if (delta > maximumDelta) maximumDelta = delta;
              // Cut-paper path antialiasing may round a few edge pixels
              // differently as the rasterizer clips at the physical top.
              // The active timer keeps its original exact two-level oracle;
              // all states require unchanged flat pixels. A mask/tint would
              // affect the flat interior, not a few genuine source edges.
              final neighbors = <int>[
                if (x > 0) src - 4,
                if (x + 1 < width) src + 4,
                if (srcY > 0) src - stride,
                if (src + stride + 3 < before.length) src + stride,
              ];
              final edge = neighbors.any(
                (neighbor) => List<int>.generate(
                  4,
                  (c) => c,
                ).any((c) => before[neighbor + c] != before[src + c]),
              );
              if (!edge && delta > flatDelta) flatDelta = delta;
              if (delta > 2) fringePixels++;
            }
          }
          expect(
            flatDelta,
            lessThanOrEqualTo(2),
            reason: 'flat top pixels must be actual scrolling content',
          );
          expect(
            maximumDelta,
            lessThanOrEqualTo(response == null ? 2 : 16),
            reason: 'only genuine antialiased edge rounding is allowed',
          );
          expect(
            fringePixels,
            lessThanOrEqualTo(response == null ? 0 : 40),
            reason: 'no more than 0.1% of the 40,200 tested pixels may differ above 2',
          );
          expect(find.byType(MatteChrome), findsNothing);
          scroll.jumpTo(height + 1);
          await t.pumpAndSettle();
          expect(find.byType(MatteChrome), findsNothing);
          scroll.jumpTo(0);
          await t.pumpAndSettle();
          expect(find.byType(MatteChrome), findsNothing);
          expect(t.takeException(), isNull);
          await _stop(t, store);
        },
      );
    }
  }

  testWidgets(
    'native status ink belongs to the actual section, without background paint',
    (t) async {
      final store = await _mount(
        t,
        brightness: Brightness.dark,
        mode: TransparencyMode.expressive,
        contrastingHero: true,
      );
      final surface = find.byType(HeroSurface);
      final height = t.getSize(surface).height;
      final cs = Theme.of(t.element(surface)).colorScheme;
      final scroll = _controller(t, _primary);
      final layer = t
          .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
          .debugLayer!;
      SystemUiOverlayStyle? ink() =>
          layer.find<SystemUiOverlayStyle>(const Offset(201, 28));
      expect(
        overlayForSurface(cs.primaryContainer).statusBarIconBrightness,
        isNot(overlayForSurface(cs.surface).statusBarIconBrightness),
      );
      expect(ink(), overlayForSurface(cs.primaryContainer));
      scroll.jumpTo(-95.25);
      await t.pump();
      expect(ink(), overlayForSurface(cs.primaryContainer));
      scroll.jumpTo(174);
      await t.pumpAndSettle();
      expect(ink(), overlayForSurface(cs.primaryContainer));
      scroll.jumpTo(height + 1);
      await t.pumpAndSettle();
      expect(ink(), overlayForSurface(cs.surface));
      expect(find.byType(MatteChrome), findsNothing);
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  testWidgets(
    'status inset accepts pull gesture but does not activate hidden controls',
    (t) async {
      final store = await _mount(
        t,
        brightness: Brightness.dark,
        mode: TransparencyMode.off,
      );
      final scroll = _controller(t, _primary);
      final pane = find.byKey(_primary);
      final rect = t.getRect(pane);
      // The test binding delivers the gesture even from the system-safe inset.
      // Any opaque hit-test overlay would keep the real scroll controller idle.
      final gesture = await t.startGesture(Offset(rect.center.dx, 10));
      for (var i = 0; i < 32; i++) {
        await gesture.moveBy(const Offset(0, 12));
        await t.pump(const Duration(milliseconds: 16));
      }
      expect(scroll.offset, lessThan(0));
      expect(find.byType(RefreshProgressIndicator), findsOneWidget);
      await gesture.up();
      await t.pumpAndSettle();
      final settings = find.byTooltip('Настройки');
      final button = t.getRect(settings);
      scroll.jumpTo(button.center.dy - 26);
      await t.pumpAndSettle();
      final hiddenCenter = t.getCenter(settings);
      expect(hiddenCenter.dy, closeTo(26, .1));
      await t.tapAt(hiddenCenter);
      await t.pumpAndSettle();
      expect(find.byType(HomePage), findsOneWidget);
      expect(find.byKey(_primary), findsOneWidget);
      expect(find.byTooltip('Настройки'), findsOneWidget);
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  testWidgets(
    'zero top inset leaves the normal fullscreen gesture path unchanged',
    (t) async {
      final store = await _mount(
        t,
        brightness: Brightness.light,
        mode: TransparencyMode.off,
        topInset: 0,
      );
      final scroll = _controller(t, _primary);
      scroll.jumpTo(100);
      await t.pumpAndSettle();
      expect(find.byType(MatteChrome), findsNothing);
      await t.dragFrom(const Offset(180, 10), const Offset(0, 160));
      await t.pumpAndSettle();
      expect(scroll.offset, lessThan(1));
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  testWidgets('full-screen hero folding and scrolling at 320 dp / 200%', (
    t,
  ) async {
    final store = await _mount(
      t,
      brightness: Brightness.light,
      mode: TransparencyMode.off,
      size: const Size(320, 740),
      textScale: 2,
    );
    final surface = find.byType(HeroSurface);
    final scroll = _controller(t, _primary);
    final expanded = t.getSize(surface).height;
    store.setDayCardFolded(true);
    await t.pumpAndSettle();
    final folded = t.getSize(surface).height;
    expect(folded, lessThan(expanded));
    scroll.jumpTo(folded - 35);
    await t.pumpAndSettle();
    expect(find.byType(MatteChrome), findsNothing);
    scroll.jumpTo(0);
    await t.pumpAndSettle();
    store.setDayCardFolded(false);
    await t.pumpAndSettle();
    expect(t.getSize(surface).height, expanded);
    scroll.jumpTo(folded + 1);
    await t.pumpAndSettle();
    expect(find.byType(MatteChrome), findsNothing);
    expect(t.takeException(), isNull);
    await _stop(t, store);
  });

  for (final direction in TextDirection.values) {
    testWidgets('fullscreen landscape panes scroll independently: $direction', (
      t,
    ) async {
      final store = await _mount(
        t,
        brightness: Brightness.dark,
        mode: TransparencyMode.soft,
        size: const Size(1024, 420),
        direction: direction,
        topInset: 24,
      );
      expect(find.byKey(_overview), findsOneWidget);
      final primary = _controller(t, _primary),
          overview = _controller(t, _overview);
      expect(primary, isNot(same(overview)));
      expect(overview.position.maxScrollExtent, greaterThan(1));
      overview.jumpTo(overview.position.maxScrollExtent.clamp(1.0, 40.0));
      await t.pumpAndSettle();
      expect(primary.offset, 0);
      expect(overview.offset, greaterThan(0));
      expect(find.byType(MatteChrome), findsNothing);
      overview.jumpTo(0);
      primary.jumpTo(primary.position.maxScrollExtent.clamp(1.0, 40.0));
      await t.pumpAndSettle();
      expect(overview.offset, 0);
      expect(primary.offset, greaterThan(0));
      expect(find.byType(MatteChrome), findsNothing);
      // Rotate while scrolled: the overview detaches cleanly and the
      // primary still has the same scroll controller.
      t.view.physicalSize = const Size(402, 874);
      t.view.padding = const FakeViewPadding(top: 59, bottom: 20);
      t.view.viewPadding = t.view.padding;
      await t.pumpAndSettle();
      expect(find.byKey(_overview), findsNothing);
      expect(primary.hasClients, isTrue);
      expect(t.takeException(), isNull);
      await _stop(t, store);
    });
  }
}
