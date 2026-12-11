import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../kit/foundation/journal_theme.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_steps.dart';
import 'settings_home.dart';

/// Кнопка «Настройки» в шапке вкладки: открывает экран настроек поверх вкладок.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, this.color});

  /// Цвет значка, если кнопка стоит на цветной поверхности (шапка главной).
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Настройки',
    style: IconButton.styleFrom(
      backgroundColor: color == null
          ? context.cs.surfaceContainerHigh
          : color!.withValues(alpha: .10),
      foregroundColor: color ?? context.cs.onSurfaceVariant,
      minimumSize: const Size.square(JournalLayout.touchTarget),
      shape: MaterialShapeBorder(shape: MaterialShapes.cookie12Sided),
    ),
    icon: const Icon(Icons.settings_rounded),
    onPressed: () {
      Haptics.selection();
      Navigator.of(
        context,
      ).push(MaterialPageRoute<void>(builder: (_) => const SettingsHomePage()));
      TourScope.report(context, TourTarget.settings);
    },
  );
}
