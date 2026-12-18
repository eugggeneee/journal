import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/theme_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('OLED keeps all accents, light schemes and cached normal themes', () {
    for (final id in [
      AppPalette.auto,
      for (final c in AppPalette.choices) c.id,
    ]) {
      final original = AppTheme.themeFor(id, Brightness.dark);
      final black = AppTheme.themeFor(id, Brightness.dark, oled: true);
      expect(black.colorScheme.surface, Colors.black);
      expect(black.colorScheme.primary, original.colorScheme.primary);
      expect(black.colorScheme.onSurface.computeLuminance(), greaterThan(.5));
      expect(black.colorScheme.surfaceContainer, isNot(Colors.black));
      expect(AppTheme.themeFor(id, Brightness.dark), same(original));
      expect(
        AppTheme.themeFor(id, Brightness.light, oled: true),
        same(AppTheme.themeFor(id, Brightness.light)),
      );
    }
  });

  testWidgets('OLED is off by default and survives reopening the app', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    expect(store.settings.oled, isFalse);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        child: const MaterialApp(home: ThemePage()),
      ),
    );
    final row = find.text('Режим OLED');
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(store.settings.oled, isTrue);
    final restored = await AppStore.load();
    addTearDown(restored.dispose);
    expect(restored.settings.oled, isTrue);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(store.settings.oled, isFalse);
  });
}
