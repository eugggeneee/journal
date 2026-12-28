import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:journal/ui/kit/inputs/settings_tiles.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/settings/theme_page.dart';
import 'package:journal/ui/settings/widget_settings.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(path));
      await loader.load();
    }
  });
  const pages = <(String, Widget)>[
    ('group', SettingsHomePage()),
    ('appearance', ThemePage()),
    ('semester', AbsenceSettingsPage()),
    ('widget catalog', WidgetSettingsPage()),
  ];

  for (final brightness in Brightness.values) {
    testWidgets('Settings artwork: all ten variants, $brightness', (t) async {
      debugDefaultTargetPlatformOverride = brightness == Brightness.light
          ? TargetPlatform.android
          : TargetPlatform.iOS;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(402, 874);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.settings.group = '6312';
      store.settings.onboarded = true;
      final repo = ScheduleRepo(store);
      addTearDown(() {
        JournalArtwork.debugVariantOverride = null;
        debugDefaultTargetPlatformOverride = null;
        t.view.reset();
        store.dispose();
      });

      for (final (name, page) in pages) {
        Rect? original;
        Map<String, Rect>? originalText;
        final pixels = <int>{};
        for (var variant = 0; variant < JournalArtwork.variants; variant++) {
          JournalArtwork.debugVariantOverride = variant;
          final imageKey = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: imageKey,
              child: StoreScope(
                store: store,
                repo: repo,
                child: MaterialApp(
                  key: ValueKey('$name-$variant'),
                  theme: AppTheme.themeFor('auto', brightness),
                  builder: (context, navigator) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: navigator!,
                  ),
                  home: page,
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          expect(t.takeException(), isNull, reason: '$name #$variant');
          final hero = find.byType(SettingsHeroArtwork);
          expect(hero, findsOneWidget);
          final box = t.getRect(hero);
          final texts = <String, Rect>{};
          for (final element
              in find
                  .descendant(of: hero, matching: find.byType(Text))
                  .evaluate()) {
            final widget = element.widget as Text;
            final render = element.renderObject;
            if (render is RenderBox && render.hasSize) {
              texts[widget.data ?? widget.textSpan!.toPlainText()] =
                  render.localToGlobal(Offset.zero) & render.size;
            }
          }
          if (variant == 0) {
            original = box;
            originalText = texts;
          } else {
            expect(box, original, reason: '$name layout changed');
            expect(texts, originalText, reason: '$name foreground moved');
          }
          final image =
              (imageKey.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImageSync(pixelRatio: 1);
          try {
            final bytes = await t.runAsync<ByteData?>(
              () => image.toByteData(format: ui.ImageByteFormat.rawRgba),
            );
            final raw = bytes!.buffer.asUint8List();
            // Artwork is visible in the terminal half of the same card.
            // Compare actual raster regions, not merely widget type names.
            var hash = 0;
            final top = box.top.ceil().clamp(0, image.height);
            final bottom = box.bottom.floor().clamp(0, image.height);
            final left = (box.left + box.width / 2).ceil().clamp(
              0,
              image.width,
            );
            final right = box.right.floor().clamp(0, image.width);
            for (var y = top; y < bottom; y++) {
              for (var x = left; x < right; x++) {
                final i = (y * image.width + x) * 4;
                hash =
                    (hash * 31 +
                        raw[i] +
                        raw[i + 1] * 257 +
                        raw[i + 2] * 65537) &
                    0x7fffffff;
              }
            }
            expect(
              pixels.add(hash),
              isTrue,
              reason: '$name duplicate #$variant',
            );
          } finally {
            image.dispose();
          }
        }
        expect(pixels.length, 10);
      }
    });
  }

  testWidgets('High contrast suppresses all decorative variants', (t) async {
    JournalArtwork.debugVariantOverride = 9;
    addTearDown(() => JournalArtwork.debugVariantOverride = null);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.dark),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(highContrast: true),
          child: navigator!,
        ),
        home: Scaffold(
          body: Center(
            child: Builder(
              builder: (context) => SettingsHeroArtwork(
                color: Theme.of(context).colorScheme.primary,
                child: const SizedBox(
                  width: 280,
                  height: 100,
                  child: Text('Foreground'),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    final hero = find.byType(SettingsHeroArtwork);
    expect(hero, findsOneWidget);
    expect(
      find.descendant(of: hero, matching: find.byType(CustomPaint)),
      findsNothing,
    );
    expect(find.text('Foreground'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
