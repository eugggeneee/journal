import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/grades/subject_page.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:journal/ui/kit/components/artwork_patterns.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

typedef _Draw = void Function(Canvas, Size, int variant, Color base, Color ink);

Future<Uint8List> _raster(
  Size size,
  Color base,
  Color ink,
  int variant,
  _Draw draw,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Offset.zero & size, Paint()..color = base);
  canvas.save();
  canvas.clipRect(Offset.zero & size);
  draw(canvas, size, variant, base, ink);
  canvas.restore();
  final picture = recorder.endRecording();
  final image = await picture.toImage(size.width.toInt(), size.height.toInt());
  try {
    final data = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!;
    return data.buffer.asUint8List();
  } finally {
    image.dispose();
    picture.dispose();
  }
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance(), y = b.computeLuminance();
  return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => JournalArtwork.debugVariantOverride = null);

  test('one stable launch seed, deterministic test override, ten choices', () {
    const families = [
      'home.hero',
      'home.metrics',
      'schedule.active',
      'grades.hero',
      'absence.hero',
      'settings.hero',
      'empty.state',
    ];
    final choices = {
      for (final key in families) key: JournalArtwork.variant(key),
    };
    for (final (key, value) in choices.entries.map((e) => (e.key, e.value))) {
      expect(value, inInclusiveRange(0, JournalArtwork.variants - 1));
      for (var i = 0; i < 200; i++) {
        expect(JournalArtwork.variant(key), value);
      }
    }
    for (var variant = 0; variant < JournalArtwork.variants; variant++) {
      JournalArtwork.debugVariantOverride = variant;
      for (final family in families) {
        expect(JournalArtwork.variant(family), variant);
      }
    }
    JournalArtwork.debugVariantOverride = null;
    expect({
      for (final key in families) key: JournalArtwork.variant(key),
    }, choices);
  });

  // Independent rendering proof. No screenshots of a reinterpretation of
  // production paths: these are the exact paint functions used by the app.
  for (final brightness in Brightness.values) {
    test(
      'nine new vectors are distinct, tonal and readable in $brightness',
      () async {
        final cs = AppTheme.themeFor('default', brightness).colorScheme;
        final cases = <(String, Size, Color, Color, Color, _Draw)>[
          (
            'hero-open',
            const Size(402, 580),
            cs.primaryContainer,
            cs.onPrimaryContainer,
            cs.onPrimaryContainer,
            (canvas, size, v, base, ink) => JournalArtPatterns.hero(
              canvas,
              size,
              variant: v,
              ink: ink,
              open: 1,
              strain: 0,
            ),
          ),
          (
            'hero-fold',
            const Size(402, 220),
            cs.primaryContainer,
            cs.onPrimaryContainer,
            cs.onPrimaryContainer,
            (canvas, size, v, base, ink) => JournalArtPatterns.hero(
              canvas,
              size,
              variant: v,
              ink: ink,
              open: 0,
              strain: 0,
            ),
          ),
          for (var category = 0; category < 3; category++)
            (
              'metric-$category',
              const Size(61, 52),
              Color.lerp(
                cs.surfaceContainerLow,
                cs.primaryContainer,
                (brightness == Brightness.dark
                    ? [.46, .29, .37]
                    : [.44, .27, .35])[category],
              )!,
              cs.primary,
              cs.onSurface,
              (canvas, size, v, base, ink) => JournalArtPatterns.metric(
                canvas,
                size,
                category: category,
                variant: v,
                ink: ink,
                visibility: 1,
              ),
            ),
          (
            'lesson-open',
            const Size(370, 68),
            cs.primary,
            cs.onPrimary,
            cs.onPrimary,
            (canvas, size, v, base, ink) => JournalArtPatterns.lesson(
              canvas,
              size,
              variant: v,
              base: base,
              ink: ink,
              bow: 0,
            ),
          ),
          (
            'lesson-fold',
            const Size(370, 78),
            cs.primary,
            cs.onPrimary,
            cs.onPrimary,
            (canvas, size, v, base, ink) => JournalArtPatterns.lesson(
              canvas,
              size,
              variant: v,
              base: base,
              ink: ink,
              bow: 0,
            ),
          ),
          (
            'empty-ltr',
            const Size(402, 450),
            cs.surfaceContainerLow,
            cs.onPrimaryContainer,
            cs.onSurface,
            (canvas, size, v, base, ink) => JournalArtPatterns.empty(
              canvas,
              size,
              variant: v,
              ink: ink,
              rtl: false,
              tonal: false,
            ),
          ),
          (
            'empty-rtl',
            const Size(320, 450),
            cs.surfaceContainerLow,
            cs.onPrimaryContainer,
            cs.onSurface,
            (canvas, size, v, base, ink) => JournalArtPatterns.empty(
              canvas,
              size,
              variant: v,
              ink: ink,
              rtl: true,
              tonal: false,
            ),
          ),
        ];
        for (final (name, size, base, ink, foreground, draw) in cases) {
          final signatures = <int>{};
          for (var v = 1; v < JournalArtwork.variants; v++) {
            final pixels = await _raster(size, base, ink, v, draw);
            var signature = 0, changed = 0, invalidChannels = 0;
            var minimumContrast = double.infinity;
            final baseRgb = base.toARGB32() & 0x00ffffff;
            for (var i = 0; i < pixels.length; i += 4) {
              final rgb =
                  (pixels[i] << 16) | (pixels[i + 1] << 8) | pixels[i + 2];
              signature = (signature * 31 + rgb) & 0x7fffffff;
              if (rgb == baseRgb) continue;
              changed++;
              final color = Color(0xff000000 | rgb);
              final contrast = _contrast(foreground, color);
              if (contrast < minimumContrast) minimumContrast = contrast;
              // Keep every pixel inside its two-color, theme-derived range.
              for (var shift in [0, 8, 16]) {
                final a = (baseRgb >> shift) & 255;
                final b = (ink.toARGB32() >> shift) & 255;
                final c = (rgb >> shift) & 255;
                if (c < (a < b ? a : b) - 1 || c > (a > b ? a : b) + 1) {
                  invalidChannels++;
                }
              }
            }
            expect(invalidChannels, 0, reason: '$name/$v leaves theme palette');
            expect(changed, greaterThan(10), reason: '$name/$v is visible');
            expect(
              signatures.add(signature),
              true,
              reason: '$name/$v duplicates another motif',
            );
            expect(
              minimumContrast,
              greaterThanOrEqualTo(4.5),
              reason: '$name/$v foreground contrast',
            );
          }
        }
      },
    );
  }

  testWidgets(
    'empty-state decoration cannot change semantics or high-contrast layout',
    (t) async {
      t.view.physicalSize = const Size(320, 740);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      final taps = <int>[];
      Future<void> mount(int variant, bool highContrast) async {
        JournalArtwork.debugVariantOverride = variant;
        await t.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('default', Brightness.dark),
            builder: (context, navigator) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                highContrast: highContrast,
                textScaler: TextScaler.linear(2),
              ),
              child: navigator!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: ExpressiveState(
                  startAligned: true,
                  highlighted: true,
                  icon: Icons.star_outline_rounded,
                  title: 'Отметок нет',
                  message: 'По этому предмету пока ничего не записано.',
                  action: FilledButton(
                    onPressed: () => taps.add(variant),
                    child: const Text('Добавить отметку'),
                  ),
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
      }

      await mount(0, false);
      final title = t.getRect(find.text('Отметок нет'));
      final action = t.getRect(find.text('Добавить отметку'));
      for (var variant = 1; variant < JournalArtwork.variants; variant++) {
        await mount(variant, false);
        expect(
          find.byKey(const ValueKey('expressive-state-artwork')),
          findsOneWidget,
        );
        expect(t.getRect(find.text('Отметок нет')), title);
        expect(t.getRect(find.text('Добавить отметку')), action);
        expect(t.takeException(), isNull);
      }
      await mount(9, true);
      expect(
        find.byKey(const ValueKey('expressive-state-artwork')),
        findsNothing,
      );
      expect(t.getRect(find.text('Отметок нет')), title);
      expect(t.getRect(find.text('Добавить отметку')), action);
      await t.ensureVisible(find.text('Добавить отметку'));
      await t.tap(find.text('Добавить отметку'));
      expect(taps, [9]);
    },
  );
  final capture = Platform.environment['JOURNAL_ARTWORK_GALLERY_CAPTURE'];
  if (capture != null) {
    for (final brightness in Brightness.values) {
      testWidgets('реальные пустые экраны · $brightness · 10 вариантов', (
        t,
      ) async {
        await (FontLoader(
          'RobotoFlex',
        )..addFont(rootBundle.load('assets/fonts/RobotoFlex.ttf'))).load();
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final repo = ScheduleRepo(store);
        t.view
          ..physicalSize = const Size(402, 874)
          ..devicePixelRatio = 1
          ..padding = const FakeViewPadding(top: 59, bottom: 34)
          ..viewPadding = const FakeViewPadding(top: 59, bottom: 34);
        addTearDown(t.view.reset);
        const captureKey = ValueKey('empty-artwork-capture');
        for (final (label, page, title) in [
          ('tasks-empty', const TasksPage(), 'Добавьте первое задание'),
          (
            'subject-empty',
            const SubjectPage(subject: 'Математика'),
            'Отметок нет',
          ),
        ]) {
          Rect? baseline;
          for (var v = 0; v < JournalArtwork.variants; v++) {
            JournalArtwork.debugVariantOverride = v;
            await t.pumpWidget(
              RepaintBoundary(
                key: captureKey,
                child: MaterialApp(
                  key: ValueKey((label, v)),
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.themeFor('default', brightness),
                  builder: (context, navigator) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: true),
                    child: StoreScope(
                      store: store,
                      repo: repo,
                      child: navigator!,
                    ),
                  ),
                  initialRoute: '/target',
                  routes: {
                    '/': (_) => const Scaffold(),
                    '/target': (_) => page,
                  },
                ),
              ),
            );
            await t.pumpAndSettle();
            expect(find.text(title), findsOneWidget);
            baseline ??= t.getRect(find.text(title));
            expect(t.getRect(find.text(title)), baseline);
            expect(
              find.byKey(const ValueKey('expressive-state-artwork')),
              v == 0 ? findsNothing : findsOneWidget,
            );
            expect(t.takeException(), isNull);
            await t.runAsync(() async {
              final rendered = await t
                  .renderObject<RenderRepaintBoundary>(find.byKey(captureKey))
                  .toImage(pixelRatio: 1);
              try {
                final bytes = (await rendered.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                Directory(capture).createSync(recursive: true);
                File('$capture/art-${v + 1}-$label-${brightness.name}.png')
                    .writeAsBytesSync(bytes.buffer.asUint8List());
              } finally {
                rendered.dispose();
              }
            });
          }
        }
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        await store.flushData();
        store.dispose();
      });
    }
  }
}
