import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../foundation/platform_transparency.dart';

enum TransparencyMode { off, soft, expressive }

/// Only main screen chrome inherits translucency. Dialogs and nested routes
/// remain standard opaque Material surfaces.
class CoreChromeScope extends InheritedWidget {
  const CoreChromeScope({
    super.key,
    required this.topMode,
    required this.bottomMode,
    required this.bottomInset,
    required super.child,
  });

  final TransparencyMode topMode, bottomMode;
  final double bottomInset;

  static CoreChromeScope? _of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CoreChromeScope>();
  static TransparencyMode topModeOf(BuildContext context) =>
      _of(context)?.topMode ?? TransparencyMode.off;
  static TransparencyMode bottomModeOf(BuildContext context) =>
      _of(context)?.bottomMode ?? TransparencyMode.off;
  static double bottomInsetOf(BuildContext context) =>
      _of(context)?.bottomInset ?? 0;

  @override
  bool updateShouldNotify(CoreChromeScope oldWidget) =>
      topMode != oldWidget.topMode ||
      bottomMode != oldWidget.bottomMode ||
      bottomInset != oldWidget.bottomInset;
}

class MatteChrome extends StatelessWidget {
  const MatteChrome({
    super.key,
    required this.mode,
    required this.color,
    required this.child,
  });

  final TransparencyMode mode;
  final Color color;
  final Widget child;

  static double tintOpacity(TransparencyMode mode, Brightness brightness) =>
      switch ((mode, brightness)) {
        (TransparencyMode.off, _) => 1,
        (TransparencyMode.soft, Brightness.light) => .88,
        (TransparencyMode.expressive, Brightness.light) => .80,
        (TransparencyMode.soft, Brightness.dark) => .86,
        (TransparencyMode.expressive, Brightness.dark) => .76,
      };

  static Color tintBase(ColorScheme scheme, Color color) =>
      scheme.brightness == Brightness.light
      ? Color.lerp(color, const Color(0xffffffff), .16)!
      : Color.lerp(color, scheme.surfaceContainerHigh, .10)!;

  static double sigma(TransparencyMode mode, Brightness brightness) =>
      switch ((mode, brightness)) {
        (TransparencyMode.off, _) => 0,
        (TransparencyMode.soft, Brightness.light) => 26,
        (TransparencyMode.expressive, Brightness.light) => 34,
        (TransparencyMode.soft, Brightness.dark) => 23,
        (TransparencyMode.expressive, Brightness.dark) => 30,
      };

  static double _contrast(Color a, Color b) {
    final x = a.computeLuminance(), y = b.computeLuminance();
    return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final opaque =
        mode == TransparencyMode.off ||
        MediaQuery.highContrastOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        PlatformTransparency.reduceOf(context) ||
        (scheme.brightness == Brightness.dark &&
            scheme.surface == const Color(0xff000000));
    final base = tintBase(scheme, color);
    var alpha = opaque ? 1.0 : tintOpacity(mode, scheme.brightness);
    // Enforce legibility even with the most contrasting content behind the bar.
    for (; alpha < 1; alpha = (alpha + .01).clamp(0.0, 1.0)) {
      final tint = base.withValues(alpha: alpha);
      if ([const Color(0xffffffff), const Color(0xff000000)].every(
        (behind) =>
            _contrast(Color.alphaBlend(tint, behind), scheme.onSurface) >=
                4.5 &&
            _contrast(
                  Color.alphaBlend(tint, behind),
                  scheme.onSurfaceVariant,
                ) >=
                4.5,
      ))
        break;
    }
    final blur = sigma(mode, scheme.brightness);
    return ClipRect(
      child: BackdropFilter(
        enabled: !opaque && alpha < 1,
        filter: ui.ImageFilter.blur(sigmaX: blur, sigmaY: blur),
        child: ColoredBox(
          color: opaque || alpha >= 1 ? color : base.withValues(alpha: alpha),
          child: child,
        ),
      ),
    );
  }
}
