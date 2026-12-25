import 'package:material_ui/material_ui.dart';

import 'journal_theme.dart';

/// Low, purposeful elevation for focal cards. Never add decorative outlines.
abstract final class JournalDepth {
  static List<BoxShadow> focalShadows(
    ColorScheme scheme, {
    required bool highContrast,
  }) => highContrast || scheme.brightness == Brightness.dark
      ? const []
      : [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: .08),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ];
  static Color highlightedRow(ColorScheme scheme) =>
      scheme.surfaceContainerHigh;
  static Gradient ornament(Color color) => LinearGradient(
    begin: AlignmentDirectional.topStart,
    end: AlignmentDirectional.bottomEnd,
    colors: [
      color,
      color.withValues(alpha: color.a * .55),
    ],
  );
}

class FocalSurface extends StatelessWidget {
  const FocalSurface({
    super.key,
    required this.borderRadius,
    required this.child,
  });
  final BorderRadius borderRadius;
  final Widget child;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      borderRadius: borderRadius,
      boxShadow: JournalDepth.focalShadows(
        context.cs,
        highContrast: MediaQuery.highContrastOf(context),
      ),
    ),
    child: child,
  );
}
