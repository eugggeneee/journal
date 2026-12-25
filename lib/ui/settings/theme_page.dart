import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../kit/components/widgets.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/inputs/selectors.dart';
import 'theme_widgets.dart';
import 'settings_group.dart';
import 'transparency_page.dart';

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
            const SubHeader(
              'Оформление',
              subtitle: 'Тема, прозрачность и значок',
            ),
            Inset(
              children: [
                const ThemePreview(),
                const SizedBox(height: 12),
                SettingsGroup(
                  'Режим',
                  children: [
                    const JournalGroupContent(child: ThemeSelector()),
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
                  ],
                ),
                SettingsGroup.controls(
                  'Цвет',
                  children: [const ThemeColorField(), const ThemeQuickColors()],
                ),
                SettingsGroup(
                  'Прозрачность',
                  children: [
                    SettingsTile(
                      icon: Icons.blur_on_rounded,
                      title: 'Прозрачность',
                      subtitle: const [
                        'Нет',
                        'Мягкая',
                        'Выразительная',
                      ][store.settings.transparency],
                      showChevron: true,
                      onTap: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const TransparencyPage(),
                        ),
                      ),
                    ),
                  ],
                ),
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
