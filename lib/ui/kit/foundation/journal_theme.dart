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
    required this.primary,
    required this.secondary,
    required this.tertiary,
    required this.rose,
    required this.mint,
    required this.sun,
  });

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
    Accent? primary,
    Accent? secondary,
    Accent? tertiary,
    Accent? rose,
    Accent? mint,
    Accent? sun,
  }) => JournalAccents(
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
      primary: mix(primary, other.primary),
      secondary: mix(secondary, other.secondary),
      tertiary: mix(tertiary, other.tertiary),
      rose: mix(rose, other.rose),
      mint: mix(mint, other.mint),
      sun: mix(sun, other.sun),
    );
  }
}

/// Один акцент для пиктограмм. Семантические шкалы отметок и часов независимы.
Tone iconTone(ColorScheme scheme) =>
    JournalAccents.fromScheme(scheme).primary.tone;

Accent _gradeFamily(BuildContext context, num grade) =>
    switch (grade.round().clamp(1, 10)) {
      <= 2 => context.accents.rose,
      <= 4 => context.accents.sun,
      5 => context.accents.secondary,
      6 => context.accents.primary,
      <= 8 => context.accents.tertiary,
      _ => context.accents.mint,
    };

Accent _hueFamily(BuildContext context, double hue) => switch (hue % 360) {
  < 10 || >= 350 => context.accents.rose,
  < 70 => context.accents.sun,
  < 155 => context.accents.mint,
  < 195 => context.accents.secondary,
  < 285 => context.accents.primary,
  _ => context.accents.tertiary,
};

Tone gradeTone(BuildContext context, num v) => _gradeFamily(context, v).tone;
Color gradeAccent(BuildContext context, num v) {
  final family = _gradeFamily(context, v);
  final strong = family.strong;
  if (strong != null) {
    final levels = [strong.computeLuminance(), family.bg.computeLuminance()]
      ..sort();
    if ((levels.last + .05) / (levels.first + .05) >= 3) return strong;
  }
  final fg = family.fg;
  final levels = [fg.computeLuminance(), family.bg.computeLuminance()]..sort();
  return (levels.last + .05) / (levels.first + .05) >= 3
      ? fg
      : onColorFor(family.bg);
}

Color gradeChartFill(BuildContext context, num v) =>
    _gradeFamily(context, v).bg;
Tone absenceTone(BuildContext context, {required bool excused}) =>
    (excused ? context.accents.mint : context.accents.rose).tone;
Color absenceAccent(BuildContext context, {required bool excused}) =>
    (excused ? context.accents.mint : context.accents.rose).strong ??
    (excused ? context.accents.mint : context.accents.rose).fg;
Tone warnTone(BuildContext context) => context.accents.sun.tone;
Color warnAccent(BuildContext context) =>
    context.accents.sun.strong ?? context.accents.sun.fg;

/// Те же ступени интенсивности используются в календаре и его легенде.
/// Тон строится от семантических ролей схемы, поэтому календарь одинаково
/// хорошо выглядит во всех 20 темах, в тёмном режиме и на динамических цветах.
Color absenceDayFill(BuildContext context, double intensity) {
  final t = intensity.clamp(0.0, 1.0).toDouble();
  if (t <= 0) return context.cs.surfaceContainerHigh;
  final rose = context.accents.rose;
  final steps = [
    Color.lerp(rose.bg, context.cs.surfaceContainerHigh, .55)!,
    Color.lerp(rose.bg, context.cs.surfaceContainerHigh, .25)!,
    rose.bg,
    Color.lerp(rose.bg, rose.strong, .28)!,
  ];
  return steps[(t * 3.99).floor().clamp(0, 3)];
}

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

/// Тонкий контур вокруг белой надписи только на заливках, где он нужен.
/// Сама заливка остаётся неизменной во всех палитрах.
List<Shadow> whiteInkOutline(Color background) {
  final ratio = 1.05 / (background.computeLuminance() + .05);
  if (ratio >= 4.5) return const [];
  return const [
    Shadow(color: Colors.black, offset: Offset(-.75, 0)),
    Shadow(color: Colors.black, offset: Offset(.75, 0)),
    Shadow(color: Colors.black, offset: Offset(0, -.75)),
    Shadow(color: Colors.black, offset: Offset(0, .75)),
    Shadow(color: Colors.black, offset: Offset(-.54, -.54)),
    Shadow(color: Colors.black, offset: Offset(.54, -.54)),
    Shadow(color: Colors.black, offset: Offset(-.54, .54)),
    Shadow(color: Colors.black, offset: Offset(.54, .54)),
  ];
}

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
