import 'dart:math' as math;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

/// Геометрия Material 3 Expressive: крупные скругления, сетка отступов кратна 4,
/// а у интерактивных форм есть «покой» и «нажатие» (форма меняется от действия).
abstract final class JournalLayout {
  static const double heroRadius = 48;
  static const double shapeXxl = 48;
  static const double shapeXl = 28;
  static const double shapeL = 20;
  static const double shapeM = 16;
  static const double shapeS = 12;
  static const double shapeXs = 8;
  static const double cardRadius = 28;
  static const double panelRadius = 28;
  static const double tileRadius = 20;
  static const double joinedRadius = 8;

  /// Скругление нажатой кнопки: капсула «схлопывается» в мягкий прямоугольник.
  static const double pressedRadius = 16;
  static const heroShape = BorderRadius.only(
    topLeft: Radius.circular(48),
    topRight: Radius.circular(48),
    bottomLeft: Radius.circular(48),
    bottomRight: Radius.circular(16),
  );
  static const double touchTarget = 48;
  static const double gap = 4;
  static const double inset = 16;
  static const double gutter = 16;
  static const double cardPad = 20;
  static const double groupGap = 2;

  /// Insets for custom composed panels; ordinary groups add no inner gutter.
  static const double groupInset = 8;
  static const double groupRadius = 28;
  // Joined cards now form the outer surface themselves; they have the
  // same outer radius as standalone cards, not the former nested inset.
  static const double groupRowRadius = groupRadius;
  static const double groupSeparation = 20;
  static const double itemGap = 8;
  static const double sectionGap = 24;
  static const double titleGap = 12;

  /// Шаги вертикального ритма: между блоками, разделами и внутри карточек.
  static const double space1 = 4;
  static const double space2 = 8;
  static const double space3 = 12;
  static const double space4 = 16;
  static const double space5 = 24;
  static const double space6 = 32;
  static const rowPadding = EdgeInsets.symmetric(
    horizontal: inset,
    vertical: 12,
  );
}

/// Единственный конструктор отступов UI. Числа остаются в call-site только
/// как параметры токена, а не как прямое создание EdgeInsets в экранах.
class JournalInsets extends EdgeInsets {
  const JournalInsets.only({
    double left = 0,
    double top = 0,
    double right = 0,
    double bottom = 0,
  }) : super.only(left: left, top: top, right: right, bottom: bottom);
  const JournalInsets.fromLTRB(
    double left,
    double top,
    double right,
    double bottom,
  ) : super.fromLTRB(left, top, right, bottom);
  const JournalInsets.symmetric({double vertical = 0, double horizontal = 0})
    : super.symmetric(vertical: vertical, horizontal: horizontal);
  const JournalInsets.all(double value) : super.all(value);
  static const zero = JournalInsets.all(0);
}

abstract final class JournalType {
  static const heading = FontWeight.w900;
  static const emphasis = FontWeight.w700;
  static const countdown = TextStyle(
    fontFamily: 'RobotoFlex',
    fontSize: 128,
    height: 1,
    letterSpacing: -5,
    fontWeight: FontWeight.w900,
    fontVariations: [
      FontVariation('wght', 900),
      FontVariation('wdth', 100),
      FontVariation('opsz', 128),
    ],
    fontFeatures: [FontFeature.tabularFigures()],
  );

  static const displayHero = TextStyle(
    fontFamily: 'RobotoFlex',
    fontSize: 72,
    height: 1,
    letterSpacing: -2,
    fontWeight: FontWeight.w900,
    fontVariations: [FontVariation('wght', 900)],
    fontFeatures: [FontFeature.tabularFigures()],
  );
}

extension BuildContextX on BuildContext {
  ColorScheme get cs => Theme.of(this).colorScheme;
  TextTheme get tt => Theme.of(this).textTheme;
  JournalAccents get accents =>
      Theme.of(this).extension<JournalAccents>() ??
      JournalAccents.fromScheme(cs);
  bool get isDark => Theme.of(this).brightness == Brightness.dark;
  Size get screen => MediaQuery.sizeOf(this);
}

SystemUiOverlayStyle overlayForSurface(Color surface) {
  final icons = ThemeData.estimateBrightnessForColor(surface) == Brightness.dark
      ? SystemUiOverlayStyle.light
      : SystemUiOverlayStyle.dark;
  return icons.copyWith(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarIconBrightness: icons.statusBarIconBrightness,
    systemNavigationBarDividerColor: Colors.transparent,
    systemStatusBarContrastEnforced: false,
    systemNavigationBarContrastEnforced: false,
  );
}

/// Пара цветов «фон — текст» для отметок и статусов.
class Tone {
  const Tone(this.bg, this.fg);
  final Color bg;
  final Color fg;
}

@immutable
class Accent {
  const Accent(this.bg, this.fg, [this.strong]);
  final Color bg;
  final Color fg;
  final Color? strong;

  Tone get tone => Tone(bg, fg);
}

@immutable
class JournalAccents extends ThemeExtension<JournalAccents> {
  const JournalAccents({
    required this.darkWeight,
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.rose,
    required this.mint,
    required this.sun,
  }) : assert(darkWeight >= 0 && darkWeight <= 1);

  /// Fraction of the dark endpoint, including interrupted theme transitions.
  final double darkWeight;

  Accent gradeFamily(num grade) {
    final i = grade.round().clamp(1, 10) - 1;
    return _semanticAccent(_gradeLight[i], _gradeDark[i], darkWeight);
  }

  Tone get absenceArt =>
      _semanticAccent(_absenceArtLight, _absenceArtDark, darkWeight).tone;

  final Accent primary;
  final Accent secondary;
  final Accent tertiary;
  final Accent rose;
  final Accent mint;
  final Accent sun;

  static JournalAccents fromScheme(ColorScheme scheme) {
    Accent from(Color bg, Color fg, Color strong) {
      final original = fg == Colors.black ? const Color(0xFF17171A) : fg;
      final levels = [bg.computeLuminance(), original.computeLuminance()]
        ..sort();
      final readable = (levels.last + .05) / (levels.first + .05) >= 4.5
          ? original
          : onColorFor(bg);
      return Accent(bg, readable, strong);
    }

    final dark = scheme.brightness == Brightness.dark;
    return JournalAccents(
      darkWeight: dark ? 1 : 0,
      primary: from(
        scheme.primaryContainer,
        scheme.onPrimaryContainer,
        scheme.primary,
      ),
      secondary: from(
        scheme.secondaryContainer,
        scheme.onSecondaryContainer,
        scheme.secondary,
      ),
      tertiary: from(
        scheme.tertiaryContainer,
        scheme.onTertiaryContainer,
        scheme.tertiary,
      ),
      rose: dark
          ? const Accent(
              Color(0xFF73342C),
              Color(0xFFFFDAD5),
              Color(0xFFFFB4A9),
            )
          : const Accent(
              Color(0xFFFFDAD5),
              Color(0xFF73342C),
              Color(0xFF904A42),
            ),
      mint: dark
          ? const Accent(
              Color(0xFF005048),
              Color(0xFF9EF2E4),
              Color(0xFF82D5C8),
            )
          : const Accent(
              Color(0xFF9EF2E4),
              Color(0xFF005048),
              Color(0xFF006A60),
            ),
      sun: dark
          ? const Accent(
              Color(0xFF5B4300),
              Color(0xFFFFDF9E),
              Color(0xFFE7C26C),
            )
          : const Accent(
              Color(0xFFFFDF9E),
              Color(0xFF5B4300),
              Color(0xFF775A0B),
            ),
    );
  }

  @override
  JournalAccents copyWith({
    double? darkWeight,
    Accent? primary,
    Accent? secondary,
    Accent? tertiary,
    Accent? rose,
    Accent? mint,
    Accent? sun,
  }) => JournalAccents(
    darkWeight: darkWeight ?? this.darkWeight,
    primary: primary ?? this.primary,
    secondary: secondary ?? this.secondary,
    tertiary: tertiary ?? this.tertiary,
    rose: rose ?? this.rose,
    mint: mint ?? this.mint,
    sun: sun ?? this.sun,
  );

  @override
  JournalAccents lerp(covariant JournalAccents? other, double t) {
    if (other == null) return this;
    Accent mix(Accent a, Accent b) => Accent(
      Color.lerp(a.bg, b.bg, t)!,
      Color.lerp(a.fg, b.fg, t)!,
      Color.lerp(a.strong, b.strong, t),
    );
    return JournalAccents(
      darkWeight: (darkWeight + (other.darkWeight - darkWeight) * t).clamp(
        0.0,
        1.0,
      ),
      primary: mix(primary, other.primary),
      secondary: mix(secondary, other.secondary),
      tertiary: mix(tertiary, other.tertiary),
      rose: mix(rose, other.rose),
      mint: mix(mint, other.mint),
      sun: mix(sun, other.sun),
    );
  }
}

/// A softer, secondary tone for navigation and related exclusive selectors.
Tone navigationTone(ColorScheme scheme) {
  final bg = Color.lerp(
    scheme.secondaryContainer,
    scheme.primaryContainer,
    .72,
  )!;
  double contrast(Color fg) {
    final a = bg.computeLuminance() + .05;
    final b = fg.computeLuminance() + .05;
    return a > b ? a / b : b / a;
  }

  final preferred = scheme.onPrimaryContainer;
  return Tone(bg, contrast(preferred) >= 4.5 ? preferred : onColorFor(bg));
}

/// The reference uses a soft 60×32 capsule on a full-size Material
/// destination. Only the ink shape changes: the touch target stays untouched.
class JournalNavigationCapsule extends ShapeBorder {
  const JournalNavigationCapsule({this.horizontalInset = 2});

  final double horizontalInset;

  @override
  EdgeInsetsGeometry get dimensions => JournalInsets.zero;

  @override
  ShapeBorder scale(double t) =>
      JournalNavigationCapsule(horizontalInset: horizontalInset * t);

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) {
    final inset = horizontalInset.clamp(0.0, rect.width / 2);
    final strip = Rect.fromLTRB(
      rect.left + inset,
      rect.top,
      rect.right - inset,
      rect.bottom,
    );
    return Path()..addRRect(
      RRect.fromRectAndRadius(strip, Radius.circular(strip.shortestSide / 2)),
    );
  }

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      getOuterPath(rect, textDirection: textDirection);

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}

  @override
  bool operator ==(Object other) =>
      other is JournalNavigationCapsule &&
      other.horizontalInset == horizontalInset;

  @override
  int get hashCode => horizontalInset.hashCode;
}

/// Один акцент для пиктограмм. Семантические шкалы отметок и часов независимы.
Tone iconTone(ColorScheme scheme) =>
    JournalAccents.fromScheme(scheme).primary.tone;

// Одна шкала для формы, журнала, графиков и прогноза независимо от seed темы:
// от красного через янтарь и жёлто-зелёный к зелёному. 347° — красный
// перед переходом через 0°. Крайние оттенки также обозначают виды пропуска;
// янтарный тон 4 сохраняет цвет предупреждения о запасе часов.
const _gradeHues = <double>[347, 7, 24, 42, 55, 70, 89, 109, 134, 163];

final _gradeLight = [for (final hue in _gradeHues) _gradePastel(hue, false)];
final _gradeDark = [for (final hue in _gradeHues) _gradePastel(hue, true)];

Accent _gradePastel(double hue, bool dark) {
  Color at(double saturation, double lightness) =>
      HSLColor.fromAHSL(1, hue, saturation, lightness).toColor();
  return dark
      ? Accent(at(.39, .25), at(.64, .88), at(.53, .74))
      : Accent(at(.65, .90), at(.56, .24), at(.38, .36));
}

final _absenceArtLight = _gradePastel(203, false);
final _absenceArtDark = _gradePastel(203, true);

Accent _semanticAccent(Accent light, Accent dark, double t) {
  if (t <= 0) return light;
  if (t >= 1) return dark;
  final bg = Color.lerp(light.bg, dark.bg, t)!;
  final level = bg.computeLuminance();
  final rasterLevel = Color(bg.toARGB32()).computeLuminance();
  final darkInk = rasterLevel > .179;
  // The colored surface travels continuously. Its readable foreground has to
  // cross polarity once; retain as much tint as this actual surface permits.
  final worst = darkInk
      ? math.min(level, rasterLevel)
      : math.max(level, rasterLevel);
  Color readable(Color preferred, double ratio) {
    final limit = darkInk
        ? (worst + .05) / ratio - .05
        : ratio * (worst + .05) - .05;
    bool legible(Color ink) => darkInk
        ? ink.computeLuminance() <= limit
        : ink.computeLuminance() >= limit;
    final rasterInk = Color(preferred.toARGB32());
    if (legible(preferred) && legible(rasterInk)) return preferred;
    var safe = darkInk ? Colors.black : Colors.white;
    var unsafe = preferred;
    for (var i = 0; i < 7; i++) {
      final middle = Color.lerp(safe, unsafe, .5)!;
      if (legible(middle) && legible(Color(middle.toARGB32()))) {
        safe = middle;
      } else {
        unsafe = middle;
      }
    }
    return safe;
  }

  return Accent(
    bg,
    readable(darkInk ? light.fg : dark.fg, 4.5),
    readable(Color.lerp(light.strong, dark.strong, t)!, 3),
  );
}

Accent _gradeFamily(BuildContext context, num grade) =>
    context.accents.gradeFamily(grade);

Accent _hueFamily(BuildContext context, double hue) => switch (hue % 360) {
  < 10 || >= 350 => context.accents.rose,
  < 70 => context.accents.sun,
  < 155 => context.accents.mint,
  < 195 => context.accents.secondary,
  < 285 => context.accents.primary,
  _ => context.accents.tertiary,
};

Tone gradeTone(BuildContext context, num v) => _gradeFamily(context, v).tone;
Color gradeAccent(BuildContext context, num v) =>
    _gradeFamily(context, v).strong!;

/// График сохраняет оттенок отметки и не сливается с любым фоном темы.
Color gradeChartFill(BuildContext context, num v, {Color? background}) {
  final base = background ?? context.cs.primaryContainer;
  final ink = onColorFor(base);
  final accent = gradeAccent(context, v);
  final level = base.computeLuminance();
  for (var step = 0; step < 8; step++) {
    final color = Color.lerp(accent, ink, step / 8)!;
    final luminance = color.computeLuminance();
    final contrast = luminance > level
        ? (luminance + .05) / (level + .05)
        : (level + .05) / (luminance + .05);
    if (contrast >= 3) return color;
  }
  return ink;
}

Tone absenceTone(BuildContext context, {required bool excused}) =>
    gradeTone(context, excused ? 10 : 1);
Color absenceAccent(BuildContext context, {required bool excused}) =>
    gradeAccent(context, excused ? 10 : 1);

// Голубая форма в иллюстрации пустого экрана — не значение шкалы отметок.
Tone absenceEmptyArtTone(BuildContext context) => context.accents.absenceArt;

Tone warnTone(BuildContext context) => context.accents.sun.tone;

/// Пастельные тона из семантических ролей схемы: второй и третий акцент Material 3.
/// Нужны, чтобы цвет на экране не сводился к одному оттенку, но оставался в палитре темы.
Tone secondaryTone(ColorScheme s) =>
    Tone(s.secondaryContainer, s.onSecondaryContainer);
Tone tertiaryTone(ColorScheme s) =>
    Tone(s.tertiaryContainer, s.onTertiaryContainer);
Tone primaryTone(ColorScheme s) =>
    Tone(s.primaryContainer, s.onPrimaryContainer);

/// Нейтральный тон (пока ничего не выбрано).
Tone neutralTone(BuildContext context) =>
    Tone(context.cs.surfaceContainerHighest, context.cs.onSurfaceVariant);

/// Читаемый цвет текста поверх заливки [c].
Color onColorFor(Color c) =>
    c.computeLuminance() > .179 ? Colors.black : Colors.white;

const Color journalWhiteInk = Colors.white;

// Акценты разделов и настроек.
const double kHueBlue = 214;
const double kHueViolet = 268;
const double kHueRose = 340;
const double kHueAmber = 42;
const double kHueGreen = 146;
const double kHueTeal = 180;

/// Пастельный фон и тёмный текст заданного оттенка (светлая и тёмная тема подбираются сами).
Tone hueTone(BuildContext context, double hue) => _hueFamily(context, hue).tone;

/// Насыщенный цвет заданного оттенка: для полос, точек и значков.
Color hueAccent(BuildContext context, double hue) =>
    _hueFamily(context, hue).strong ?? _hueFamily(context, hue).fg;

/// Optional independent feature surface. Regular groups are transparent.
Color journalGroupShell(ColorScheme scheme) =>
    scheme.brightness == Brightness.light
    ? scheme.surfaceContainerLowest
    : scheme.surfaceContainerLow;

Color journalGroupRow(ColorScheme scheme) =>
    scheme.brightness == Brightness.light
    ? scheme.surfaceContainer
    : scheme.surfaceContainerHigh;

/// OLED changes neutral backgrounds only, preserving accent contrast pairs.
ColorScheme oledScheme(ColorScheme base) {
  return base.copyWith(
    surface: Colors.black,
    surfaceDim: Colors.black,
    surfaceContainerLowest: Colors.black,
    surfaceContainerLow: Color.lerp(
      Colors.black,
      base.surfaceContainerLow,
      .55,
    ),
    surfaceContainer: Color.lerp(Colors.black, base.surfaceContainer, .68),
    surfaceContainerHigh: Color.lerp(
      Colors.black,
      base.surfaceContainerHigh,
      .80,
    ),
    surfaceContainerHighest: Color.lerp(
      Colors.black,
      base.surfaceContainerHighest,
      .90,
    ),
  );
}
