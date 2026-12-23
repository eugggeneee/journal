import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_folio_capture_test.dart' show Demo, pairs;

double ratio(Color a, Color b) {
  final l = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (l.last + .05) / (l.first + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final directory = Platform.environment['JOURNAL_NAV_CAPTURE'];
  test('Navigation capsule geometry, every theme including OLED', () {
    const shape = JournalNavigationCapsule();
    final bounds = shape
        .getOuterPath(const Rect.fromLTWH(0, 0, 64, 32))
        .getBounds();
    expect(bounds, const Rect.fromLTWH(2, 0, 60, 32));
    for (final choice in AppPalette.choices) {
      for (final brightness in Brightness.values) {
        for (final oled in [false, true]) {
          final theme = AppTheme.themeFor(choice.id, brightness, oled: oled);
          final nav = theme.navigationBarTheme;
          final selected = nav.iconTheme!.resolve({
            WidgetState.selected,
          })!.color!;
          final idle = nav.iconTheme!.resolve({})!.color!;
          expect(
            ratio(selected, nav.indicatorColor!),
            greaterThanOrEqualTo(4.5),
            reason: choice.id,
          );
          expect(
            ratio(idle, nav.backgroundColor!),
            greaterThanOrEqualTo(4.5),
            reason: choice.id,
          );
          for (final states in [
            <WidgetState>{},
            {WidgetState.selected},
          ]) {
            final label = nav.labelTextStyle!.resolve(states)!.color!;
            expect(
              ratio(label, nav.backgroundColor!),
              greaterThanOrEqualTo(4.5),
              reason: choice.id,
            );
          }
          expect(theme.navigationRailTheme.indicatorColor, nav.indicatorColor);
        }
      }
    }
  });
  setUpAll(() async {
    if (directory == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final theme in ['light', 'dark']) {
      testWidgets('actual screen nav ${platform.name} $theme', (t) async {
        debugDefaultTargetPlatformOverride = platform;
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = platform == TargetPlatform.iOS
            ? const Size(402, 874)
            : const Size(432, 970);
        t.view.padding = platform == TargetPlatform.iOS
            ? const FakeViewPadding(top: 24, bottom: 12)
            : const FakeViewPadding(top: 24, bottom: 24);
        t.view.viewPadding = t.view.padding;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          t.view.reset();
        });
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
          ..motion = 2;
        store.setThemeMode(theme == 'light' ? 1 : 2);
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((b) => b.id == 'week1').profile,
        );
        final day = DateTime(2026, 12, 22);
        store.putSchedule(
          DaySchedule(
            date: day,
            group: '6312',
            fetchedAt: DateTime(2026, 12, 22, 10, 57),
            slots: pairs,
          ),
        );
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: JournalApp(store: store, repo: Demo(store)),
          ),
        );
        await t.pumpAndSettle();
        final nav = find.byType(NavigationBar);
        final initial = t.getRect(nav);
        for (final (index, tab) in [
          (0, 'home'),
          (1, 'schedule'),
          (2, 'grades'),
          (3, 'absences'),
        ]) {
          await t.tap(find.byType(NavigationDestination).at(index));
          await t.pumpAndSettle();
          expect(t.widget<NavigationBar>(nav).selectedIndex, index);
          expect(t.getRect(nav), initial);
          expect(t.takeException(), isNull, reason: '$tab $theme');
          if (directory != null) {
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await t.runAsync(() async {
              final image = await boundary.toImage(pixelRatio: 2);
              final buf = await image.toByteData(
                format: ui.ImageByteFormat.png,
              );
              Directory(directory).createSync(recursive: true);
              await File('$directory/${platform.name}-$theme-$tab.png')
                  .writeAsBytes(buf!.buffer.asUint8List());
              image.dispose();
            });
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
      }, skip: directory == null);
    }
  }
}
