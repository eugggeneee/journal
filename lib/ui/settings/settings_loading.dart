import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';

/// An unknown-duration operation is not a percentage. Under reduced motion a
/// stationary hourglass occupies the same space as Journal's stock ring.
class SettingsLoading extends StatelessWidget {
  const SettingsLoading(this.label, {super.key});
  final String label;

  @override
  Widget build(BuildContext context) {
    final quiet =
        context.reduceMotion ||
        MediaQuery.accessibleNavigationOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    final theme = Theme.of(context);
    return Semantics(
      container: true,
      liveRegion: true,
      excludeSemantics: true,
      label: label,
      child: quiet
          ? ConstrainedBox(
              constraints:
                  theme.progressIndicatorTheme.constraints ??
                  const BoxConstraints(minWidth: 36, minHeight: 36),
              child: Icon(
                Icons.hourglass_empty_rounded,
                size: 28,
                color:
                    theme.progressIndicatorTheme.color ??
                    theme.colorScheme.primary,
              ),
            )
          : const CircularProgressIndicator(),
    );
  }
}
