import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/home/countdown_roll.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Optional actual production-component close-up. 120 Hz simulated Flutter
/// frames, never a native-device performance claim.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final root = Platform.environment['JOURNAL_COUNTDOWN_CAPTURE_DIR'];
  final allFrames =
      Platform.environment['JOURNAL_COUNTDOWN_CAPTURE_ALL'] == '1';
  setUpAll(() async {
    if (root == null) return;
    for (final (name, path) in [
      ('RobotoFlex', 'RobotoFlex.ttf'),
      ('JournalTimerDigits', 'JournalTimerDigits-Regular.ttf'),
    ]) {
      await (FontLoader(
        name,
      )..addFont(rootBundle.load('assets/fonts/$path'))).load();
    }
  });
  for (final theme in Brightness.values) {
    testWidgets('actual soft countdown glyph frame sequence · ${theme.name}', (
      t,
    ) async {
      Motion.level = 0;
      final scheme = AppTheme.themeFor('default', theme).colorScheme;
      final face = TextStyle(
        color: scheme.onPrimaryContainer,
        fontFamily: 'JournalTimerDigits',
        fontSize: 134,
        height: 1,
        letterSpacing: -2,
        fontFeatures: const [FontFeature.tabularFigures()],
      );
      final measure = TextPainter(
        text: TextSpan(text: '88', style: face),
        textDirection: TextDirection.ltr,
      )..layout();
      final width = measure.width, height = measure.height;
      measure.dispose();
      final current = ValueNotifier<(String, int)>(('42', 42));
      addTearDown(current.dispose);
      const key = ValueKey('actual-countdown-capture');
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('default', theme),
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: RepaintBoundary(
                key: key,
                child: ColoredBox(
                  color: scheme.primaryContainer,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: width,
                          height: height,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: AlignmentDirectional.bottomStart,
                            child: ValueListenableBuilder<(String, int)>(
                              valueListenable: current,
                              builder: (_, v, _) => CountdownRoll(
                                value: v.$1,
                                minutes: v.$2,
                                style: face,
                                opticalWidth: width,
                                textScaler: TextScaler.noScaling,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 9),
                        Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DecoratedBox(
                              decoration: BoxDecoration(
                                color: scheme.onPrimaryContainer.withValues(
                                  alpha: .12,
                                ),
                                borderRadius: BorderRadius.circular(14),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 10,
                                  vertical: 5,
                                ),
                                child: Text(
                                  'мин  до пары',
                                  style: TextStyle(
                                    color: scheme.onPrimaryContainer,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      const cadence = Duration(microseconds: 8333);
      Future<void> frame(String scenario, int i) async {
        final directory = Directory('$root/${theme.name}/$scenario')
          ..createSync(recursive: true);
        expect(t.takeException(), isNull);
        await t.runAsync(() async {
          final image = await t
              .renderObject<RenderRepaintBoundary>(find.byKey(key))
              .toImage(pixelRatio: 2);
          try {
            final data = await image.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '${directory.path}/frame-${i.toString().padLeft(3, '0')}.png',
            ).writeAsBytes(data!.buffer.asUint8List());
          } finally {
            image.dispose();
          }
        });
      }

      for (final (name, a, b) in [
        ('42-41', ('42', 42), ('41', 41)),
        ('10-9', ('10', 10), ('9', 9)),
        ('61-60', ('1:01', 61), ('60', 60)),
      ]) {
        current.value = a;
        await t.pumpAndSettle();
        current.value = b;
        await t.pump();
        await frame(name, 0);
        for (var i = 1; i <= 82; i++) {
          await t.pump(cadence);
          // All frames are actual 120 Hz samples; capture one in four for
          // compact close-up proof, plus the exact settling endpoint.
          if (allFrames || i % 4 == 0 || i == 75 || i == 82)
            await frame(name, i);
        }
        await t.pumpAndSettle();
        expect(t.hasRunningAnimations, isFalse);
      }
      current.value = ('11', 11);
      await t.pumpAndSettle();
      current.value = ('10', 10);
      await t.pump();
      for (var i = 0; i < 94; i++) {
        if (i == 14) {
          current.value = ('9', 9);
          await t.pump();
        } else if (i == 27) {
          current.value = ('10', 10);
          await t.pump();
        } else
          await t.pump(cadence);
        if (allFrames || i % 4 == 0 || i == 13 || i == 14 || i == 26 || i == 27)
          await frame('interruption', i);
      }
      await t.pumpAndSettle();
      await frame('interruption', 94);
      expect(t.hasRunningAnimations, isFalse);
    }, skip: root == null);
  }
}
