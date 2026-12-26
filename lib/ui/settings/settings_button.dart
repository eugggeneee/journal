import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../kit/animation/reveal.dart';
import '../kit/foundation/journal_theme.dart';
import 'settings_home.dart';

/// Кнопка «Настройки» в шапке вкладки: открывает экран настроек поверх вкладок.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, this.color});

  /// Цвет значка, если кнопка стоит на цветной поверхности (шапка главной).
  final Color? color;

  @override
  Widget build(BuildContext context) => PressScale.contour(
    builder: (context, pressure, child) => Transform.scale(
      scale: 1 - .04 * pressure,
      transformHitTests: false,
      child: IconButton(
        tooltip: 'Настройки',
        style: IconButton.styleFrom(
          backgroundColor: color == null
              ? context.cs.surfaceContainerHigh
              : color!.withValues(alpha: .10),
          foregroundColor: color ?? context.cs.onSurfaceVariant,
          minimumSize: const Size.square(JournalLayout.touchTarget),
          shape: OutlinedBorder.lerp(
            MaterialShapeBorder(shape: MaterialShapes.cookie12Sided),
            MaterialShapeBorder(shape: MaterialShapes.square),
            pressure.clamp(0, 1),
          ),
        ).copyWith(animationDuration: Duration.zero),
        icon: child!,
        onPressed: () {
          // A repeated callback before the next frame still belongs to the old
          // route. Suppress only that stale callback, not subsequent valid taps.
          if (ModalRoute.of(context)?.isCurrent == false) return;
          Haptics.selection();
          Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const SettingsHomePage()),
          );
        },
      ),
    ),
    child: const Icon(Icons.settings_rounded),
  );
}
