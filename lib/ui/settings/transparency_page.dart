import 'package:material_ui/material_ui.dart';

import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/components/expressive.dart';
import '../kit/components/matte_chrome.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/foundation/journal_theme.dart';
import 'settings_group.dart';
import 'settings_pages.dart';

class TransparencyPage extends StatelessWidget {
  const TransparencyPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final settings = store.settings;
    final enabled = settings.transparency != 0;
    return SettingsScaffold(
      title: 'Прозрачность',
      children: [
        _TransparencyPreview(
          level: settings.transparency,
          top: settings.transparencyTopBars,
          bottom: settings.transparencyBottomNav,
        ),
        const SizedBox(height: 20),
        SettingsGroup.controls(
          'Интенсивность',
          children: [
            ExpressiveSwitch<int>(
              segments: const [
                ButtonSegment(value: 0, label: Text('Нет')),
                ButtonSegment(value: 1, label: Text('Мягкая')),
                ButtonSegment(value: 2, label: Text('Выразительная')),
              ],
              value: settings.transparency,
              onChanged: store.setTransparency,
            ),
          ],
        ),
        SettingsGroup(
          'Где применять',
          children: [
            SettingsTile(
              icon: Icons.space_dashboard_outlined,
              title: 'Нижнее меню',
              subtitle: 'Основная навигация',
              plain: true,
              onTap: enabled
                  ? () => store.setTransparencyBottomNav(
                      !settings.transparencyBottomNav,
                    )
                  : null,
              trailing: SettingsSwitch(
                value: settings.transparencyBottomNav,
                onChanged: enabled ? store.setTransparencyBottomNav : null,
              ),
            ),
            SettingsTile(
              icon: Icons.vertical_align_top_rounded,
              title: 'Верхние панели',
              subtitle: 'Основные экраны',
              plain: true,
              onTap: enabled
                  ? () => store.setTransparencyTopBars(
                      !settings.transparencyTopBars,
                    )
                  : null,
              trailing: SettingsSwitch(
                value: settings.transparencyTopBars,
                onChanged: enabled ? store.setTransparencyTopBars : null,
              ),
            ),
          ],
        ),
        const Text('Всплывающие меню, шторки и диалоги всегда непрозрачны.'),
      ],
    );
  }
}

class _TransparencyPreview extends StatelessWidget {
  const _TransparencyPreview({
    required this.level,
    required this.top,
    required this.bottom,
  });
  final int level;
  final bool top, bottom;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    Color tintAt(int level) => level == 0
        ? cs.surfaceContainerLow
        : Color.alphaBlend(
            MatteChrome.tintBase(cs, cs.surfaceContainerLow).withValues(
              alpha: MatteChrome.tintOpacity(
                TransparencyMode.values[level],
                cs.brightness,
              ),
            ),
            cs.primaryContainer,
          );
    Widget panel(bool active, IconData icon) => MotionValue.sampled(
      target: active ? level.toDouble() : 0,
      speed: MotionSpeed.standard,
      child: Icon(icon, color: cs.onSurfaceVariant),
      builder: (context, amount, velocity, glyph) {
        final x = amount.clamp(0.0, 2.0);
        final low = x.floor();
        final color = x == low
            ? tintAt(low)
            : Color.lerp(tintAt(low), tintAt(low + 1), x - low)!;
        // A brief, shallow bend at the edge facing the artwork. Both the
        // icon and the 44 dp panel keep their original positions.
        final bend = MotionPolicy.levelOf(context) == 0
            ? 4 * velocity / (16 + velocity.abs())
            : 0.0;
        const base = Radius.circular(16);
        final facing = Radius.elliptical(16 + bend, 16 - bend);
        final upper = icon == Icons.menu_rounded;
        return Container(
          key: ValueKey('transparency-preview-panel-${icon.codePoint}'),
          height: 44,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.vertical(
              top: upper ? base : facing,
              bottom: upper ? facing : base,
            ),
          ),
          child: glyph,
        );
      },
    );

    return Semantics(
      label: 'Предпросмотр интенсивности прозрачности',
      child: ExcludeSemantics(
        child: Container(
          decoration: BoxDecoration(
            color: cs.surfaceContainer,
            borderRadius: BorderRadius.circular(28),
          ),
          padding: const JournalInsets.all(12),
          child: Column(
            children: [
              panel(top, Icons.menu_rounded),
              const SizedBox(height: 8),
              Container(
                height: 76,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: cs.primaryContainer,
                  borderRadius: BorderRadius.circular(22),
                ),
                alignment: Alignment.center,
                child: Icon(
                  Icons.blur_on_rounded,
                  color: cs.onPrimaryContainer,
                  size: 36,
                ),
              ),
              const SizedBox(height: 8),
              panel(bottom, Icons.home_rounded),
            ],
          ),
        ),
      ),
    );
  }
}
