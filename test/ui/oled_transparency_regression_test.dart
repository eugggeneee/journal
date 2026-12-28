import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/kit/foundation/platform_transparency.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _toolbarKey = ValueKey('matte-probe');
final _lessons = <LessonSlot>[
  for (final (number, title) in [
    (1, 'Математика'),
    (2, 'История'),
    (3, 'Правоведение'),
    (4, 'Информатика'),
    (5, 'Статистика'),
    (6, 'Экономика'),
    (7, 'Практика'),
  ])
    LessonSlot(
      number: number,
      entries: [LessonEntry(subject: title, room: '214', teacher: 'А. А.')],
    ),
];

class _Repo extends ScheduleRepo {
  _Repo(super.store);

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}

  @override
  Future<DayState> load(DateTime day, {bool force = false}) async => DayState(
    DayStatus.ok,
    schedule: DaySchedule(
      date: day,
      group: store.settings.group,
      fetchedAt: journalNow(),
      slots: _lessons,
    ),
  );
}

Finder _filterOf(Finder chrome) =>
    find.descendant(of: chrome, matching: find.byType(BackdropFilter));

Color _paintOf(WidgetTester tester, Finder chrome) => tester
    .widget<ColoredBox>(
      find
          .descendant(of: _filterOf(chrome), matching: find.byType(ColoredBox))
          .first,
    )
    .color;

void _expectMode(WidgetTester tester, Finder chrome, TransparencyMode mode) {
  expect(chrome, findsOneWidget);
  expect(tester.widget<MatteChrome>(chrome).mode, mode);
  final filter = tester.widget<BackdropFilter>(_filterOf(chrome));
  expect(filter.enabled, mode != TransparencyMode.off);
  final sigma = MatteChrome.sigma(mode, Brightness.dark);
  expect(filter.filter, ui.ImageFilter.blur(sigmaX: sigma, sigmaY: sigma));
  final actual = _paintOf(tester, chrome);
  final nominal = MatteChrome.tintOpacity(mode, Brightness.dark);
  if (mode == TransparencyMode.off) {
    expect(actual.a, 1);
    return;
  }
  expect(actual.a, greaterThanOrEqualTo(nominal - .001));
  expect(actual.a, lessThan(1));
  final scheme = Theme.of(tester.element(chrome)).colorScheme;
  bool legible(Color tint) => [Colors.black, Colors.white].every((background) {
    final blended = Color.alphaBlend(tint, background).computeLuminance();
    return [scheme.onSurface, scheme.onSurfaceVariant].every((foreground) {
      final ink = foreground.computeLuminance();
      final ratio = ink > blended
          ? (ink + .05) / (blended + .05)
          : (blended + .05) / (ink + .05);
      return ratio >= 4.5;
    });
  });
  expect(legible(actual), isTrue);
  // A raw opacity difference is valid only when the exact, pre-existing
  // contrast guard needs its minimal one-percent increment.
  if (actual.a > nominal + .005) {
    expect(legible(actual.withValues(alpha: actual.a - .01)), isFalse);
  }
}

void main() {
  testWidgets('OLED: all dark palettes keep both actual matte densities', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final palettes = [
      AppPalette.auto,
      for (final choice in AppPalette.choices) choice.id,
    ];
    for (final id in palettes) {
      for (final oled in [false, true]) {
        final theme = AppTheme.themeFor(id, Brightness.dark, oled: oled);
        if (oled) {
          expect(theme.colorScheme.surface, Colors.black);
          expect(theme.scaffoldBackgroundColor, Colors.black);
        }
        for (final isTop in [false, true]) {
          final color = isTop
              ? theme.colorScheme.surface
              : theme.colorScheme.surfaceContainerLow;
          for (final mode in TransparencyMode.values) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: MatteChrome(
                  key: _toolbarKey,
                  mode: mode,
                  color: color,
                  child: const SizedBox.expand(),
                ),
              ),
            );
            await tester.pumpAndSettle();
            _expectMode(tester, find.byKey(_toolbarKey), mode);
          }
        }
      }
    }
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets('OLED rendered underlay, not black · ${platform.name}', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 240);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      debugDefaultTargetPlatformOverride = platform;
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
        PlatformTransparency.channel,
        (_) async => false,
      );
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        messenger.setMockMethodCallHandler(PlatformTransparency.channel, null);
      });
      final key = GlobalKey();
      final channels = <(bool, bool, TransparencyMode), (int, int, double)>{};
      for (final oled in [false, true]) {
        final theme = AppTheme.themeFor('default', Brightness.dark, oled: oled);
        for (final isTop in [false, true]) {
          final color = isTop
              ? theme.colorScheme.surface
              : theme.colorScheme.surfaceContainerLow;
          for (final mode in TransparencyMode.values) {
            await tester.pumpWidget(
              MaterialApp(
                theme: theme,
                home: PlatformTransparency(
                  child: RepaintBoundary(
                    key: key,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        const Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: ColoredBox(color: Colors.black)),
                            Expanded(child: ColoredBox(color: Colors.white)),
                          ],
                        ),
                        MatteChrome(
                          key: _toolbarKey,
                          mode: mode,
                          color: color,
                          child: const SizedBox.expand(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            );
            await tester.pumpAndSettle();
            _expectMode(tester, find.byKey(_toolbarKey), mode);
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final result = await tester.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 1);
              try {
                final bytes = (await image.toByteData(
                  format: ui.ImageByteFormat.rawRgba,
                ))!;
                int red(int x) => bytes.getUint8((120 * image.width + x) * 4);
                return (red(315) - red(45), red(183) - red(177));
              } finally {
                image.dispose();
              }
            });
            expect(result, isNotNull);
            final alpha = _paintOf(tester, find.byKey(_toolbarKey)).a;
            channels[(oled, isTop, mode)] = (result!.$1, result.$2, alpha);
            // Pixel transfer must match the effective tint, including a
            // contrast-preserving increment in either neutral palette.
            expect(result.$1, closeTo(255 * (1 - alpha), 2));
            if (mode == TransparencyMode.off) {
              expect(result.$1, 0);
              expect(result.$2, 0);
            } else {
              // White and black backdrops both survive the tint, and their
              // boundary is genuinely blurred, not merely alpha-blended.
              expect(result.$1, greaterThan(25));
              expect(result.$2.abs(), lessThan(result.$1 / 5));
            }
          }
        }
      }
      for (final top in [false, true]) {
        for (final mode in TransparencyMode.values) {
          final oled = channels[(true, top, mode)]!;
          final normal = channels[(false, top, mode)]!;
          expect(
            (oled.$1 - normal.$1).abs(),
            lessThanOrEqualTo(255 * (oled.$3 - normal.$3).abs() + 2),
            reason:
                'same background transmission for the effective tint at $top / $mode',
          );
        }
        expect(
          channels[(true, top, TransparencyMode.expressive)]!.$1,
          greaterThan(channels[(true, top, TransparencyMode.soft)]!.$1 + 15),
        );
      }
      debugPrint('OLED matte rendered deltas ${platform.name}: $channels');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'OLED core tabs/real schedule underlap and accessibility · ${platform.name}',
      (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        tester.view.physicalSize = const Size(402, 874);
        tester.view.devicePixelRatio = 1;
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 12);
        tester.view.viewPadding = tester.view.padding;
        final messenger = tester.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(
          PlatformTransparency.channel,
          (_) async => false,
        );
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            PlatformTransparency.channel,
            null,
          );
          debugDefaultTargetPlatformOverride = null;
          tester.view.reset();
          tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        });
        SharedPreferences.setMockInitialValues({
          'release.checked': DateTime.now().millisecondsSinceEpoch,
        });
        final store = await AppStore.load();
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..autoRefresh = false
          ..followThemeIcon = false
          ..haptics = false
          ..motion = 2
          ..themeColor = 'default'
          ..themeMode = 2
          ..oled = true
          ..transparency = 1
          ..transparencyTopBars = true
          ..transparencyBottomNav = true;
        await tester.pumpWidget(JournalApp(store: store, repo: _Repo(store)));
        Future<void> settle() async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        }

        CoreChromeScope scope() =>
            tester.widget<CoreChromeScope>(find.byType(CoreChromeScope));
        Finder bottom() => find.ancestor(
          of: find.byType(NavigationBar),
          matching: find.byType(MatteChrome),
        );
        Finder top() => find.descendant(
          of: find.byType(SchedulePage),
          matching: find.byType(MatteChrome),
        );
        void checkScopes(
          TransparencyMode desiredTop,
          TransparencyMode desiredBottom,
        ) {
          expect(scope().topMode, desiredTop);
          expect(scope().bottomMode, desiredBottom);
          expect(
            scope().bottomInset,
            desiredBottom == TransparencyMode.off ? 0 : greaterThan(0),
          );
          _expectMode(tester, bottom(), desiredBottom);
        }

        await settle();
        expect(
          Theme.of(tester.element(find.byType(HomePage))).colorScheme.surface,
          Colors.black,
        );
        expect(
          find.descendant(
            of: find.byType(HomePage),
            matching: find.byType(MatteChrome),
          ),
          findsNothing,
        );
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);
        await tester.tap(find.byType(NavigationDestination).at(1));
        await settle();
        final day = find.byWidgetPredicate((w) => w is DayView && w.visible);
        final scrolls = tester
            .stateList<ScrollableState>(
              find.descendant(of: day, matching: find.byType(Scrollable)),
            )
            .where(
              (s) =>
                  s.position.axis == Axis.vertical &&
                  s.position.hasContentDimensions,
            )
            .toList();
        expect(scrolls, isNotEmpty);
        final vertical = scrolls.first.position;
        expect(vertical.maxScrollExtent, greaterThan(0));
        vertical.jumpTo(vertical.maxScrollExtent.clamp(0, 180).toDouble());
        await settle();
        _expectMode(tester, top(), TransparencyMode.soft);
        store.setTransparency(2);
        await settle();
        checkScopes(TransparencyMode.expressive, TransparencyMode.expressive);
        _expectMode(tester, top(), TransparencyMode.expressive);

        store.setTransparencyTopBars(false);
        await settle();
        checkScopes(TransparencyMode.off, TransparencyMode.expressive);
        _expectMode(tester, top(), TransparencyMode.off);
        store.setTransparencyTopBars(true);
        store.setTransparencyBottomNav(false);
        await settle();
        checkScopes(TransparencyMode.expressive, TransparencyMode.off);
        _expectMode(tester, top(), TransparencyMode.expressive);

        store.setTransparencyBottomNav(true);
        store.setTransparency(0);
        await settle();
        checkScopes(TransparencyMode.off, TransparencyMode.off);
        _expectMode(tester, top(), TransparencyMode.off);
        store.setTransparency(1);
        await settle();
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);
        _expectMode(tester, top(), TransparencyMode.soft);

        // Changing only the OLED background must not reset preferences or
        // disable chrome, and the theme itself still becomes truly black again.
        store.setOled(false);
        await settle();
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);
        _expectMode(tester, top(), TransparencyMode.soft);
        expect(
          Theme.of(tester.element(find.byType(SchedulePage)))
              .colorScheme
              .surface,
          isNot(Colors.black),
        );
        store.setOled(true);
        await settle();
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);
        expect(
          Theme.of(tester.element(find.byType(SchedulePage)))
              .colorScheme
              .surface,
          Colors.black,
        );

        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await settle();
        checkScopes(TransparencyMode.off, TransparencyMode.off);
        _expectMode(tester, top(), TransparencyMode.off);
        tester.view.viewInsets = const FakeViewPadding();
        await settle();
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);

        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(highContrast: true);
        await settle();
        checkScopes(TransparencyMode.off, TransparencyMode.off);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await settle();
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);
        tester.platformDispatcher.accessibilityFeaturesTestValue =
            FakeAccessibilityFeatures(accessibleNavigation: true);
        await settle();
        checkScopes(TransparencyMode.off, TransparencyMode.off);
        tester.platformDispatcher.clearAccessibilityFeaturesTestValue();
        await settle();
        checkScopes(TransparencyMode.soft, TransparencyMode.soft);

        if (platform == TargetPlatform.iOS) {
          Future<void> systemPreference(bool reduce) async {
            await messenger.handlePlatformMessage(
              PlatformTransparency.channel.name,
              const StandardMethodCodec().encodeMethodCall(
                MethodCall('changed', reduce),
              ),
              (_) {},
            );
            await settle();
          }

          await systemPreference(true);
          checkScopes(TransparencyMode.off, TransparencyMode.off);
          _expectMode(tester, top(), TransparencyMode.off);
          await systemPreference(false);
          checkScopes(TransparencyMode.soft, TransparencyMode.soft);
          _expectMode(tester, top(), TransparencyMode.soft);
        }
        expect(store.settings.oled, isTrue);
        expect(store.settings.transparency, 1);
        expect(store.settings.transparencyTopBars, isTrue);
        expect(store.settings.transparencyBottomNav, isTrue);
        await tester.pumpWidget(const SizedBox.shrink());
        await settle();
        await store.flushData();
        store.dispose();
      },
    );
  }
}
