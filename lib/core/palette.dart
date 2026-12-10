import 'package:material_ui/material_ui.dart';

part 'palette_choices.dart';

/// Цветовая тема приложения: название и «семечко», из которого Material 3 строит всю схему.
class ThemeChoice {
  const ThemeChoice(this.id, this.name, this.seed, {this.mono = false});
  final String id;
  final String name;
  final Color seed;

  /// Чёрно-белая схема Material (без оттенков).
  final bool mono;
}

/// Палитра тем: стандартная, чёрно-белая и основные цвета Material Design.
/// Порядок и id совпадают со значками в assets/icons (см. assets/icons/icons.json).
class AppPalette {
  AppPalette._();

  /// Особое значение: «как в системе» — на Android 12+ цвета берутся из обоев (Material You),
  /// на остальных устройствах это стандартная тема.
  static const String auto = 'auto';

  static const String standardId = 'default';

  static const List<ThemeChoice> choices = _themeChoices;

  static String launcherFor(String id, Color? wallpaper) {
    if (id != auto || wallpaper == null) return byId(id).id;
    final target = HSLColor.fromColor(wallpaper);
    if (target.saturation < .09) return 'mono';
    double distance(ThemeChoice choice) {
      final color = HSLColor.fromColor(choice.seed);
      final hue = (color.hue - target.hue).abs();
      return (hue > 180 ? 360 - hue : hue) +
          (color.saturation - target.saturation).abs() * 12;
    }

    return choices
        .where((c) => !c.mono)
        .reduce((a, b) => distance(a) <= distance(b) ? a : b)
        .id;
  }

  static bool has(String id) => choices.any((c) => c.id == id);

  /// Неизвестный id (например, из чужой резервной копии) заменяется стандартной темой.
  static ThemeChoice byId(String id) {
    for (final c in choices) {
      if (c.id == id) return c;
    }
    return choices.first;
  }

  static final Map<String, ColorScheme> _cache = {};

  static ColorScheme scheme(ThemeChoice c, Brightness b) =>
      _cache.putIfAbsent('${c.id}|${b.name}', () {
        final generated = ColorScheme.fromSeed(
          seedColor: c.seed,
          brightness: b,
          // Светлая заливка сохраняет оттенок выбранного образца даже у жёлтой и лаймовой тем.
          primaryContainer: b == Brightness.light
              ? Color.lerp(c.seed, Colors.white, .74)
              : c.mono
              ? Colors.grey.shade800
              : null,
          onPrimaryContainer: c.mono
              ? (b == Brightness.light ? Colors.black : Colors.grey.shade100)
              : null,
          dynamicSchemeVariant: c.mono
              ? DynamicSchemeVariant.monochrome
              : DynamicSchemeVariant.tonalSpot,
        );
        if (c.id != standardId) return generated;
        return b == Brightness.dark
            ? _standardDark(generated)
            : _standardLight(generated);
      });
}

// Цветовые роли стандартной палитры из Journal beta.7, страница «Система».
ColorScheme _standardLight(ColorScheme base) => base.copyWith(
  primary: const Color(0xFF4F5B92),
  onPrimary: const Color(0xFFFFFFFF),
  primaryContainer: const Color(0xFFCCD4F6),
  onPrimaryContainer: const Color(0xFF374379),
  secondary: const Color(0xFF5A5D72),
  secondaryContainer: const Color(0xFFDFE1F9),
  tertiary: const Color(0xFF76546E),
  tertiaryContainer: const Color(0xFFFFD7F3),
  error: const Color(0xFFBA1A1A),
  errorContainer: const Color(0xFFFFDAD6),
  onErrorContainer: const Color(0xFF93000A),
  surface: const Color(0xFFFBF8FF),
  surfaceContainerLow: const Color(0xFFF5F2FA),
  surfaceContainer: const Color(0xFFEFEDF4),
  surfaceContainerHigh: const Color(0xFFE9E7EF),
  surfaceContainerHighest: const Color(0xFFE3E1E9),
  onSurface: const Color(0xFF1B1B21),
  onSurfaceVariant: const Color(0xFF45464F),
  outline: const Color(0xFF767680),
  outlineVariant: const Color(0xFFC6C5D0),
  inverseSurface: const Color(0xFF303036),
  onInverseSurface: const Color(0xFFF2F0F7),
);

ColorScheme _standardDark(ColorScheme base) => base.copyWith(
  primary: const Color(0xFFB8C3FF),
  onPrimary: const Color(0xFF202C61),
  primaryContainer: const Color(0xFF374379),
  onPrimaryContainer: const Color(0xFFDDE1FF),
  secondary: const Color(0xFFC3C5DD),
  secondaryContainer: const Color(0xFF424659),
  tertiary: const Color(0xFFE4BAD9),
  tertiaryContainer: const Color(0xFF5C3D56),
  error: const Color(0xFFFFB4AB),
  errorContainer: const Color(0xFF93000A),
  onErrorContainer: const Color(0xFFFFDAD6),
  surface: const Color(0xFF121318),
  surfaceContainerLow: const Color(0xFF1B1B21),
  surfaceContainer: const Color(0xFF1F1F25),
  surfaceContainerHigh: const Color(0xFF292A2F),
  surfaceContainerHighest: const Color(0xFF34343A),
  onSurface: const Color(0xFFE3E1E9),
  onSurfaceVariant: const Color(0xFFC6C5D0),
  outline: const Color(0xFF90909A),
  outlineVariant: const Color(0xFF45464F),
  inverseSurface: const Color(0xFFE3E1E9),
  onInverseSurface: const Color(0xFF303036),
);
