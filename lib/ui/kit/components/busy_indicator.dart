import 'package:material_ui/material_ui.dart';

import '../animation/motion.dart';
import '../foundation/journal_theme.dart';

/// Real indeterminate progress. In reduced motion we show an immobile
/// hourglass, not a fictional percentage and not a paused spinner.
class JournalBusyIndicator extends StatelessWidget {
  const JournalBusyIndicator({
    super.key,
    required this.label,
    this.size = 36,
    this.strokeWidth = 4,
  });

  final String label;
  final double size;
  final double strokeWidth;

  @override
  Widget build(BuildContext context) {
    final still =
        context.reduceMotion ||
        MediaQuery.accessibleNavigationOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    return Semantics(
      label: label,
      liveRegion: true,
      child: ExcludeSemantics(
        child: SizedBox.square(
          dimension: size,
          child: still
              ? Icon(
                  Icons.hourglass_top_rounded,
                  size: size * .72,
                  color: context.cs.onSurfaceVariant,
                )
              : CircularProgressIndicator(strokeWidth: strokeWidth),
        ),
      ),
    );
  }
}
