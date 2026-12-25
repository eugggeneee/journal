import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final brightness in Brightness.values) {
    testWidgets(
      'main chrome is matte; high contrast and focus force opacity: $brightness',
      (tester) async {
        final theme = AppTheme.themeFor(AppPalette.auto, brightness);
        Future<BackdropFilter> paint(
          TransparencyMode mode, {
          bool highContrast = false,
          double keyboard = 0,
        }) async {
          await tester.pumpWidget(
            MaterialApp(
              theme: theme,
              home: MediaQuery(
                data: MediaQueryData(
                  highContrast: highContrast,
                  viewInsets: EdgeInsets.only(bottom: keyboard),
                ),
                child: MatteChrome(
                  mode: mode,
                  color: theme.colorScheme.surfaceContainerLow,
                  child: const SizedBox.expand(),
                ),
              ),
            ),
          );
          return tester.widget<BackdropFilter>(find.byType(BackdropFilter));
        }

        expect((await paint(TransparencyMode.soft)).enabled, isTrue);
        expect((await paint(TransparencyMode.expressive)).enabled, isTrue);
        expect((await paint(TransparencyMode.off)).enabled, isFalse);
        expect(
          (await paint(
            TransparencyMode.expressive,
            highContrast: true,
          )).enabled,
          isFalse,
        );
        expect(
          (await paint(TransparencyMode.soft, keyboard: 250)).enabled,
          isFalse,
        );
        expect(
          MatteChrome.sigma(TransparencyMode.expressive, brightness),
          greaterThan(MatteChrome.sigma(TransparencyMode.soft, brightness)),
        );
      },
    );
  }
}
