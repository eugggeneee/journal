import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../kit/components/widgets.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/inputs/selectors.dart';
import 'theme_widgets.dart';

/// Экран «Тема и значок»: режим (светлая/тёмная), цвет и значок приложения.
class ThemePage extends StatelessWidget {
  const ThemePage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      backgroundColor: cs.surface,
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            const SubHeader('Оформление', subtitle: 'Тема и значок'),
            Inset(
              children: [
                const ThemePreview(),
                const SectionHeader('Режим'),
                const ThemeSelector(),
                const SizedBox(height: 8),
                SettingsTile(
                  icon: Icons.contrast_rounded,
                  title: 'Режим OLED',
                  subtitle: 'Чёрный фон в тёмной теме. Цвет акцентов сохраняется.',
                  plain: true,
                  onTap: () => store.setOled(!store.settings.oled),
                  trailing: SettingsSwitch(
                    value: store.settings.oled,
                    onChanged: store.setOled,
                  ),
                ),
                const SectionHeader('Цвет'),
                const ThemeColorField(),
                const SizedBox(height: 12),
                const ThemeQuickColors(),
                const SectionHeader('Значок приложения'),
                const AppIconSection(),
              ],
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 32 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
