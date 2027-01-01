import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:material_ui/material_ui.dart';

import '../../core/palette.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/foundation/journal_theme.dart';
import 'page_transitions.dart';

/// Тема Material 3 (официальный пакет material_ui).
/// По умолчанию цвета берутся из обоев системы (Material You, Android 12+), а если их нет —
/// из стандартной темы. Пользователь может выбрать любую тему из [AppPalette].
class AppTheme {
  AppTheme._();

  /// Есть ли на устройстве динамические цвета (Material You). Обновляется при запуске.
  static final ValueNotifier<bool> dynamicAvailable = ValueNotifier<bool>(
    false,
  );

  static ColorScheme? _dynLight;
  static ColorScheme? _dynDark;

  static void setDynamic(ColorScheme? light, ColorScheme? dark) {
    if (_dynLight == light && _dynDark == dark) return;
    _dynLight = light;
    _dynDark = dark;
    _schemeCache.clear();
    _themeCache.clear();
    final has = light != null && dark != null;
    if (dynamicAvailable.value != has) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => dynamicAvailable.value = has,
      );
    }
  }

  static ColorScheme? dynamicFor(Brightness b) =>
      b == Brightness.dark ? _dynDark : _dynLight;

  /// Схема для выбранной темы и яркости.
  static ColorScheme schemeFor(String id, Brightness b, {bool oled = false}) {
    final base = _palette(id, b);
    if (!oled || b != Brightness.dark) return base;
    return oledScheme(base);
  }

  static ColorScheme _palette(String id, Brightness b) {
    if (id == AppPalette.auto) {
      return dynamicFor(b) ?? AppPalette.scheme(AppPalette.choices.first, b);
    }
    return AppPalette.scheme(AppPalette.byId(id), b);
  }

  /// Название выбранной темы для подписей.
  static String nameOf(String id, {required bool hasDynamic}) {
    if (id == AppPalette.auto)
      return hasDynamic ? 'По обоям' : AppPalette.choices.first.name;
    return AppPalette.byId(id).name;
  }

  static final Map<String, ColorScheme> _schemeCache = {};
  static final Map<String, ThemeData> _themeCache = {};

  /// ThemeData для темы; пока схема не изменилась, возвращается один и тот же объект
  /// (не пересобирается при каждом изменении отметок и пропусков).
  static ThemeData themeFor(String id, Brightness b, {bool oled = false}) {
    final black = oled && b == Brightness.dark;
    final s = _palette(id, b);
    final key = '$id|${b.name}|${defaultTargetPlatform.name}|$black';
    final cached = _themeCache[key];
    if (cached != null && identical(_schemeCache[key], s)) return cached;
    final t = build(black ? schemeFor(id, b, oled: true) : s);
    _schemeCache[key] = s;
    _themeCache[key] = t;
    return t;
  }

  /// Форма кнопки Material 3 Expressive: в покое капсула, при нажатии — мягкий прямоугольник.
  /// Material сам плавно перетекает между двумя формами.
  static WidgetStateProperty<OutlinedBorder> _pressure(
    BorderRadiusGeometry corners,
  ) => WidgetStateProperty.resolveWith<OutlinedBorder>((states) {
    if (states.contains(WidgetState.disabled)) return const StadiumBorder();
    if (states.contains(WidgetState.pressed)) {
      return RoundedRectangleBorder(borderRadius: corners);
    }
    if (states.contains(WidgetState.selected)) {
      return const RoundedRectangleBorder(
        borderRadius: BorderRadius.all(Radius.circular(16)),
      );
    }
    return const StadiumBorder();
  });

  // One Material ink/focus host. The diagonal compression has direction on a
  // broad action; a small icon needs a rounder, symmetric contact patch.
  static final _morph = _pressure(
    BorderRadius.circular(JournalLayout.pressedRadius),
  );
  static final _primary = _pressure(
    const BorderRadiusDirectional.only(
      topStart: Radius.elliptical(8, 12),
      bottomEnd: Radius.elliptical(8, 12),
      topEnd: Radius.circular(20),
      bottomStart: Radius.circular(20),
    ),
  );
  static final _icon = _pressure(
    const BorderRadius.all(Radius.elliptical(9, 12)),
  );

  // Только пиктограмма, без сжатия подписи, focus ring или области ввода.
  // Material ведёт состояние для пальца, клавиатуры и accessibility actions.
  static Widget _iconFeedback(
    BuildContext context,
    Set<WidgetState> states,
    Widget? child,
  ) {
    final active =
        !states.contains(WidgetState.disabled) &&
        !context.reduceMotion &&
        MotionPolicy.levelOf(context) == 0;
    return MotionValue(
      target: states.contains(WidgetState.pressed) ? 1 : 0,
      enabled: active,
      speed: MotionSpeed.fast,
      child: child,
      builder: (context, amount, icon) => Transform.scale(
        transformHitTests: false,
        scaleX: 1 + .055 * (active ? amount : 0),
        scaleY: 1 - .11 * (active ? amount : 0),
        child: icon,
      ),
    );
  }

  /// Native button physics is an inherited local policy, not a new palette.
  /// Keeping it below MaterialApp's AnimatedTheme avoids starting a color tween
  /// when Reduce Motion is released or only motion intensity changes. The
  /// sampled outer palette still flows through every native button style.
  static Widget nativeButtonMotion(
    BuildContext context, {
    required int level,
    required Widget child,
  }) {
    final theme = Theme.of(context);
    final duration = Motion.buttonDuration(level);
    ButtonStyle? withDuration(ButtonStyle? style) =>
        style?.animationDuration == duration
        ? style
        : (style ?? const ButtonStyle()).copyWith(animationDuration: duration);
    return FilledButtonTheme(
      data: FilledButtonThemeData(
        style: withDuration(theme.filledButtonTheme.style),
      ),
      child: OutlinedButtonTheme(
        data: OutlinedButtonThemeData(
          style: withDuration(theme.outlinedButtonTheme.style),
        ),
        child: TextButtonTheme(
          data: TextButtonThemeData(
            style: withDuration(theme.textButtonTheme.style),
          ),
          child: IconButtonTheme(
            data: IconButtonThemeData(
              style: withDuration(theme.iconButtonTheme.style),
            ),
            child: child,
          ),
        ),
      ),
    );
  }

  static ThemeData build(ColorScheme source) {
    final s = source;
    // Native Material buttons retain focus, ripple and semantics. Their built-in
    // shape transition complements physical press feedback; it never delays actions.
    final buttonDuration = Motion.buttonDuration(0);
    final accents = JournalAccents.fromScheme(s);
    final navigation = navigationTone(s);
    final shape24 = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(JournalLayout.panelRadius),
    );
    final base = ThemeData(colorScheme: s);
    TextStyle role(
      double size,
      double line,
      FontWeight weight, [
      double spacing = 0,
    ]) => TextStyle(
      fontFamily: 'RobotoFlex',
      fontSize: size,
      height: line / size,
      fontWeight: weight,
      letterSpacing: spacing,
      color: s.onSurface,
    );
    const regular = FontWeight.w400;
    const bold = FontWeight.w700;
    const black = FontWeight.w900;
    final type = base.textTheme.copyWith(
      displayLarge: role(128, 128, black, -5),
      displayMedium: role(72, 72, black, -2),
      displaySmall: role(48, 53, black, -1),
      headlineLarge: role(32, 40, black, -.5),
      headlineMedium: role(24, 32, black, -.2),
      headlineSmall: role(24, 32, black, -.2),
      titleLarge: role(20, 26, black),
      titleMedium: role(16, 24, bold),
      titleSmall: role(14, 20, bold, .1),
      bodyLarge: role(16, 24, regular),
      bodyMedium: role(14, 20, regular),
      bodySmall: role(12, 16, regular),
      labelLarge: role(14, 20, bold, .1),
      labelMedium: role(12, 16, bold, .4),
      labelSmall: role(12, 16, bold, .4),
    );
    final actionLabel = type.labelLarge!;
    return base.copyWith(
      extensions: [accents],
      scaffoldBackgroundColor: s.surface,
      textTheme: type,
      // На iOS — жест от края с отменой, на Android — системный predictive back.
      pageTransitionsTheme: PageTransitionsTheme(
        builders: {
          TargetPlatform.android: const JournalPageTransitionsBuilder(
            PredictiveBackPageTransitionsBuilder(),
          ),
          TargetPlatform.iOS: JournalPageTransitionsBuilder(
            const PageTransitionsTheme().builders[TargetPlatform.iOS]!,
          ),
          TargetPlatform.macOS: JournalPageTransitionsBuilder(
            const PageTransitionsTheme().builders[TargetPlatform.iOS]!,
          ),
          TargetPlatform.windows: const JournalPageTransitionsBuilder(
            FadeForwardsPageTransitionsBuilder(),
          ),
          TargetPlatform.linux: const JournalPageTransitionsBuilder(
            FadeForwardsPageTransitionsBuilder(),
          ),
          TargetPlatform.fuchsia: const JournalPageTransitionsBuilder(
            FadeForwardsPageTransitionsBuilder(),
          ),
        },
      ),
      appBarTheme: AppBarTheme(
        systemOverlayStyle: overlayForSurface(s.surface),
        backgroundColor: s.surface,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: s.surfaceContainerLow,
        elevation: 0,
        margin: JournalInsets.zero,
        shape: shape24,
        clipBehavior: Clip.antiAlias,
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 80,
        indicatorShape: const JournalNavigationCapsule(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        elevation: 0,
        shadowColor: const Color(0x00000000),
        surfaceTintColor: const Color(0x00000000),
        backgroundColor: s.surfaceContainerLow,
        indicatorColor: navigation.bg,
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            color: states.contains(WidgetState.selected)
                ? navigation.fg
                : s.onSurfaceVariant,
          ),
        ),
        labelTextStyle: WidgetStateProperty.resolveWith(
          (states) => type.labelMedium!.copyWith(
            fontSize: 13,
            fontWeight: states.contains(WidgetState.selected)
                ? FontWeight.w600
                : FontWeight.w500,
            height: 1.23,
            letterSpacing: .1,
            color: states.contains(WidgetState.selected)
                ? s.onSurface
                : s.onSurfaceVariant,
          ),
        ),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: s.surfaceContainerLow,
        indicatorColor: navigation.bg,
        indicatorShape: const StadiumBorder(),
        selectedIconTheme: IconThemeData(color: navigation.fg),
        unselectedIconTheme: IconThemeData(color: s.onSurfaceVariant),
        selectedLabelTextStyle: type.labelMedium?.copyWith(
          color: s.onSurface,
          fontWeight: FontWeight.w600,
        ),
        unselectedLabelTextStyle: type.labelMedium?.copyWith(
          color: s.onSurfaceVariant,
          fontWeight: FontWeight.w500,
        ),
        useIndicator: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 56),
          padding: const JournalInsets.symmetric(horizontal: 24),
          textStyle: type.titleMedium,
        ).copyWith(shape: _primary, animationDuration: buttonDuration),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 56),
          padding: const JournalInsets.symmetric(horizontal: 24),
          side: BorderSide(color: s.outlineVariant),
          textStyle: type.titleMedium,
        ).copyWith(shape: _morph, animationDuration: buttonDuration),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: const JournalInsets.symmetric(horizontal: 16),
          textStyle: type.titleMedium,
        ).copyWith(shape: _morph, animationDuration: buttonDuration),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: ButtonStyle(
          shape: _icon,
          animationDuration: buttonDuration,
          foregroundBuilder: _iconFeedback,
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: s.primaryContainer,
        foregroundColor: s.onPrimaryContainer,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeM),
        ),
        extendedTextStyle: type.titleMedium,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeS),
        ),
        // Выбранный чип залит цветом, обводка у него прозрачная: размер при выборе не меняется.
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(
            color: states.contains(WidgetState.selected)
                ? const Color(0x00000000)
                : s.outlineVariant,
          ),
        ),
        labelStyle: WidgetStateTextStyle.resolveWith(
          (states) => actionLabel.copyWith(
            color: states.contains(WidgetState.selected)
                ? s.onSecondaryContainer
                : s.onSurface,
          ),
        ),
        showCheckmark: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: s.surfaceContainerHighest.withValues(alpha: 0.6),
        contentPadding: const JournalInsets.symmetric(
          horizontal: 16,
          vertical: 16,
        ),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeM),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeM),
          borderSide: BorderSide.none,
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeM),
          borderSide: BorderSide(color: s.primary, width: 2),
        ),
        // Значок в поле окрашивается вместе с рамкой, когда в поле ввода курсор.
        prefixIconColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.focused)
              ? s.primary
              : s.onSurfaceVariant,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        showDragHandle: true,
        dragHandleSize: const Size(32, 4),
        dragHandleColor: s.onSurfaceVariant.withValues(alpha: 0.4),
        clipBehavior: Clip.antiAlias,
        backgroundColor: s.surfaceContainerLow,
        modalBackgroundColor: s.surfaceContainerLow,
        modalBarrierColor: s.scrim.withValues(alpha: .32),
        surfaceTintColor: const Color(0x00000000),
        elevation: 3,
        modalElevation: 3,
        shadowColor: s.shadow.withValues(alpha: .18),
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(JournalLayout.cardRadius),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: s.surfaceContainerHigh,
        barrierColor: s.scrim.withValues(alpha: .32),
        surfaceTintColor: const Color(0x00000000),
        elevation: 3,
        shadowColor: s.shadow.withValues(alpha: .18),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        insetPadding: const JournalInsets.fromLTRB(16, 0, 16, 12),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeS),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: s.primary,
        refreshBackgroundColor: s.surfaceContainerHigh,
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.shapeM),
        ),
        contentPadding: const JournalInsets.symmetric(
          horizontal: 16,
          vertical: 2,
        ),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          textStyle: actionLabel.copyWith(
            fontSize: 14,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: s.surfaceContainerHigh,
        surfaceTintColor: const Color(0x00000000),
        elevation: 3,
        shadowColor: s.shadow.withValues(alpha: .18),
        menuPadding: const JournalInsets.symmetric(horizontal: 8, vertical: 8),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.panelRadius),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: s.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
        ),
        hourMinuteShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
        ),
        hourMinuteColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? s.primaryContainer
              : s.surfaceContainerHighest,
        ),
        hourMinuteTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? s.onPrimaryContainer
              : s.onSurface,
        ),
        hourMinuteTextStyle: type.displaySmall?.copyWith(
          fontSize: 48,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        dialBackgroundColor: s.surfaceContainerHighest,
        dialHandColor: s.primary,
        dialTextColor: WidgetStateColor.resolveWith(
          (states) =>
              states.contains(WidgetState.selected) ? s.onPrimary : s.onSurface,
        ),
        dayPeriodShape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
        ),
        dayPeriodBorderSide: BorderSide.none,
        dayPeriodColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? s.secondaryContainer
              : s.surfaceContainerHighest,
        ),
        dayPeriodTextColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.selected)
              ? s.onSecondaryContainer
              : s.onSurface,
        ),
      ),
      dividerTheme: DividerThemeData(
        color: s.outlineVariant.withValues(alpha: 0.6),
        space: 1,
        thickness: 1,
      ),
    );
  }
}
