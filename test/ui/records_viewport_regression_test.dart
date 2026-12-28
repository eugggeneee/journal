import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/empty_records.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/kit/foundation/platform_transparency.dart';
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

const _proof = String.fromEnvironment('RECORDS_VIEWPORT_PROOF');
const _root = ValueKey('records-viewport-proof');

Future<void> _capture(WidgetTester t, String name) async {
  if (_proof.isEmpty) return;
  await t.runAsync(() async {
    final directory = Directory(_proof)..createSync(recursive: true);
    final image = await t
        .renderObject<RenderRepaintBoundary>(find.byKey(_root))
        .toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('${directory.path}/$name.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    // Use production typography: line breaks differ from Ahem at 200%.
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final (platform, size, padding, scale, palette) in [
    (
      TargetPlatform.iOS,
      const Size(393, 852),
      const FakeViewPadding(top: 62, bottom: 34),
      1.0,
      'default',
    ),
    (
      TargetPlatform.iOS,
      const Size(320, 568),
      const FakeViewPadding(top: 24, bottom: 24),
      2.0,
      'default',
    ),
    (
      TargetPlatform.android,
      const Size(320, 480),
      const FakeViewPadding(top: 24, bottom: 24),
      2.0,
      'default',
    ),
    (
      TargetPlatform.android,
      const Size(432, 970),
      const FakeViewPadding(top: 24, bottom: 24),
      1.0,
      'default',
    ),
    (
      TargetPlatform.iOS,
      const Size(393, 852),
      const FakeViewPadding(top: 62, bottom: 34),
      1.0,
      'pink',
    ),
    (
      TargetPlatform.iOS,
      const Size(853, 393),
      const FakeViewPadding(left: 44, right: 44, bottom: 20),
      2.0,
      'default',
    ),
  ]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'empty records never hide actions · $platform $size $scale $brightness $palette',
        (t) async {
          debugDefaultTargetPlatformOverride = platform;
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          t.view.padding = padding;
          t.view.viewPadding = padding;
          t.platformDispatcher.textScaleFactorTestValue = scale;
          final messenger = t.binding.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(
            PlatformTransparency.channel,
            (_) async => false,
          );
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            t.view.reset();
            t.platformDispatcher.clearTextScaleFactorTestValue();
            messenger.setMockMethodCallHandler(
              PlatformTransparency.channel,
              null,
            );
            Motion.level = 0;
          });
          SharedPreferences.setMockInitialValues({
            'release.checked': DateTime.now().millisecondsSinceEpoch,
          });
          final store = await AppStore.load();
          store.settings
            ..group = '6312'
            ..onboarded = true
            ..followThemeIcon = false
            ..autoRefresh = false
            ..haptics = false
            ..themeColor = palette
            ..themeMode = brightness == Brightness.light ? 1 : 2
            ..motion = 2
            ..transparency = 2
            ..transparencyBottomNav = true;
          await t.pumpWidget(
            RepaintBoundary(
              key: _root,
              child: JournalApp(store: store, repo: _LocalRepo(store)),
            ),
          );
          await t.pumpAndSettle();
          final landscape = size.width > size.height;
          for (final (tab, text, label, editorTitle) in [
            (2, 'Добавить отметку', 'Добавить отметку', 'Новая отметка'),
            (3, 'Пропуск', 'Пропуск', 'Новый пропуск'),
          ]) {
            final nav = find.byType(NavigationBar);
            final target = landscape
                ? find.byKey(ValueKey('compact-phone-rail-$tab'))
                : find.byType(NavigationDestination).at(tab);
            await t.tap(target);
            await t.pumpAndSettle();
            final empty = find.byType(EmptyRecords);
            expect(empty, findsOneWidget);
            final inset = CoreChromeScope.bottomInsetOf(t.element(empty));
            if (!landscape) expect(inset, greaterThan(0));
            final bottom = landscape
                ? size.height - padding.bottom
                : t.getTopLeft(nav).dy - 1;
            final action = find.descendant(
              of: empty,
              matching: find.text(text),
            );
            final button = find.ancestor(
              of: action,
              matching: find.byType(FilledButton),
            );
            await _capture(
              t,
              '${platform.name}-${size.width.toInt()}-${brightness.name}${palette == 'default' ? '' : '-$palette'}-tab$tab',
            );
            expect(t.takeException(), isNull);
            final scroll = find.descendant(
              of: empty,
              matching: find.byType(Scrollable),
            );
            if (scale >= 1.6 && size.width == 320 && size.height == 480) {
              expect(scroll, findsOneWidget);
              final heading = find.descendant(
                of: empty,
                matching: find.text(
                  tab == 2 ? 'Пока нет отметок' : 'Пропусков нет',
                ),
              );
              // Полный запрошенный размер: FittedBox больше не сжимает
              // текст в реальном коротком окне.
              expect(
                t.getRect(heading).height,
                closeTo(t.getSize(heading).height, .01),
              );
            }
            await t.ensureVisible(action);
            await t.pumpAndSettle();
            expect(action.hitTestable(), findsOneWidget, reason: label);
            expect(
              t.getRect(button).bottom,
              lessThanOrEqualTo(bottom - 8),
              reason: 'button under navigation',
            );
            if (tab == 3) {
              final details = find.descendant(
                of: empty,
                matching: find.text('Подробнее о семестре'),
              );
              final detailsButton = find.ancestor(
                of: details,
                matching: find.byType(TextButton),
              );
              // Should be shown at rest on a normal portrait, and at least reachable after scroll on short windows.
              if (size == const Size(393, 852)) {
                expect(details.hitTestable(), findsOneWidget);
                expect(
                  t.getRect(detailsButton).bottom,
                  lessThanOrEqualTo(bottom - 12),
                );
              }
              await t.ensureVisible(details);
              await t.pumpAndSettle();
              if (scale >= 1.6) {
                await _capture(
                  t,
                  '${platform.name}-${size.width.toInt()}-${brightness.name}-details-visible',
                );
              }
              expect(details.hitTestable(), findsOneWidget);
              expect(
                t.getRect(detailsButton).bottom,
                lessThanOrEqualTo(bottom - 8),
              );
              await t.tap(details);
              await t.pumpAndSettle();
              expect(find.text('Период'), findsOneWidget);
              Navigator.of(t.element(find.text('Период'))).pop();
              await t.pumpAndSettle();
            }
            await t.ensureVisible(action);
            await t.pumpAndSettle();
            await t.tap(action);
            await t.pumpAndSettle();
            expect(find.text(editorTitle), findsOneWidget);
            Navigator.of(t.element(find.text(editorTitle))).pop();
            await t.pumpAndSettle();
            expect(t.takeException(), isNull);
          }
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
        },
      );
    }
  }
}
