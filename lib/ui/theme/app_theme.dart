import 'package:material_ui/material_ui.dart';

import '../../core/palette.dart';
import '../kit/foundation/journal_theme.dart';
import 'page_transitions.dart';

/// Тема Material 3 (официальный пакет material_ui).
/// По умолчанию цвета берутся из обоев системы (Material You, Android 12+), а если их нет —
/// из стандартной темы. Пользователь может выбрать любую тему из [AppPalette].
class AppTheme {
  AppTheme._();

  /// Есть ли на устройстве динамические цвета (Material You). Обновляется при запуске.
  static final ValueNotifier<bool> dynamicAvailable = ValueNotifier<bool>(false);

  static ColorScheme? _dynLight;
  static ColorScheme? _dynDark;

  static void setDynamic(ColorScheme? light, ColorScheme? dark) {
    _dynLight = light;
    _dynDark = dark;
    _schemeCache.clear();
    _themeCache.clear();
    final has = light != null && dark != null;
    if (dynamicAvailable.value != has) {
      WidgetsBinding.instance.addPostFrameCallback((_) => dynamicAvailable.value = has);
    }
  }

  static ColorScheme? dynamicFor(Brightness b) => b == Brightness.dark ? _dynDark : _dynLight;

  /// Схема для выбранной темы и яркости.
  static ColorScheme schemeFor(String id, Brightness b) {
    if (id == AppPalette.auto) {
      return dynamicFor(b) ?? AppPalette.scheme(AppPalette.choices.first, b);
    }
    return AppPalette.scheme(AppPalette.byId(id), b);
  }

  /// Название выбранной темы для подписей.
  static String nameOf(String id, {required bool hasDynamic}) {
    if (id == AppPalette.auto) return hasDynamic ? 'По обоям' : AppPalette.choices.first.name;
    return AppPalette.byId(id).name;
  }

  static final Map<String, ColorScheme> _schemeCache = {};
  static final Map<String, ThemeData> _themeCache = {};

  /// ThemeData для темы; пока схема не изменилась, возвращается один и тот же объект
  /// (не пересобирается при каждом изменении отметок и пропусков).
  static ThemeData themeFor(String id, Brightness b) {
    final s = schemeFor(id, b);
    final key = '$id|${b.name}';
    final cached = _themeCache[key];
    if (cached != null && identical(_schemeCache[key], s)) return cached;
    final t = build(s);
    _schemeCache[key] = s;
    _themeCache[key] = t;
    return t;
  }

  /// Форма кнопки Material 3 Expressive: в покое капсула, при нажатии — мягкий прямоугольник.
  /// Material сам плавно перетекает между двумя формами.
  static final WidgetStateProperty<OutlinedBorder> _morph = WidgetStateProperty.resolveWith<OutlinedBorder>(
    (states) => states.contains(WidgetState.pressed)
        ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.pressedRadius))
        : const StadiumBorder(),
  );

  static ThemeData build(ColorScheme source) {
    final s = source;
    final accents = JournalAccents.fromScheme(s);
    final icons = accents.primary.tone;
    final shape24 = RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.panelRadius));
    final base = ThemeData(colorScheme: s);
    final type = base.textTheme.apply(fontFamily: 'RobotoFlex').copyWith(
      displayLarge: base.textTheme.displayLarge?.copyWith(
        fontFamily: 'RobotoFlex',
        fontWeight: FontWeight.w800,
        height: .95,
        fontVariations: const [FontVariation('wght', 850), FontVariation('wdth', 85), FontVariation('opsz', 57)],
      ),
      headlineLarge: base.textTheme.headlineLarge?.copyWith(
        fontFamily: 'RobotoFlex',
        fontWeight: FontWeight.w800,
        fontVariations: const [FontVariation('wght', 800), FontVariation('wdth', 100), FontVariation('opsz', 36)],
      ),
      titleLarge: base.textTheme.titleLarge?.copyWith(
        fontFamily: 'RobotoFlex',
        fontWeight: FontWeight.w700,
        fontVariations: const [FontVariation('wght', 700), FontVariation('wdth', 100), FontVariation('opsz', 22)],
      ),
      bodyLarge: base.textTheme.bodyLarge?.copyWith(
        fontFamily: 'RobotoFlex',
        fontVariations: const [FontVariation('wght', 400), FontVariation('wdth', 100), FontVariation('opsz', 16)],
      ),
      labelLarge: base.textTheme.labelLarge?.copyWith(
        fontFamily: 'RobotoFlex',
        fontWeight: FontWeight.w600,
        fontVariations: const [FontVariation('wght', 650), FontVariation('wdth', 100), FontVariation('opsz', 14)],
      ),
    );
    final actionLabel = type.labelLarge!;
    return base.copyWith(
      extensions: [accents],
      scaffoldBackgroundColor: s.surface,
      textTheme: type,
      // Экраны скользят по горизонтали: вперёд справа налево, назад обратно.
      pageTransitionsTheme: const PageTransitionsTheme(builders: {
        TargetPlatform.android: SlidePageTransitionsBuilder(),
        TargetPlatform.iOS: SlidePageTransitionsBuilder(),
        TargetPlatform.macOS: SlidePageTransitionsBuilder(),
        TargetPlatform.windows: SlidePageTransitionsBuilder(),
        TargetPlatform.linux: SlidePageTransitionsBuilder(),
        TargetPlatform.fuchsia: SlidePageTransitionsBuilder(),
      }),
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
        indicatorShape: const StadiumBorder(),
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        elevation: 0,
        shadowColor: const Color(0x00000000),
        surfaceTintColor: const Color(0x00000000),
        backgroundColor: s.surfaceContainer,
        indicatorColor: icons.bg,
        iconTheme: WidgetStateProperty.resolveWith((states) => IconThemeData(
              color: states.contains(WidgetState.selected) ? icons.fg : s.onSurfaceVariant,
            )),
        labelTextStyle: WidgetStateProperty.resolveWith((states) => base.textTheme.labelMedium!.copyWith(
              fontWeight: states.contains(WidgetState.selected) ? JournalType.emphasis : FontWeight.w500,
              height: 1.25,
              letterSpacing: .1,
              color: states.contains(WidgetState.selected) ? s.onSurface : s.onSurfaceVariant,
            )),
      ),
      navigationRailTheme: NavigationRailThemeData(
        backgroundColor: s.surfaceContainer,
        indicatorColor: icons.bg,
        selectedIconTheme: IconThemeData(color: icons.fg),
        selectedLabelTextStyle: type.labelMedium?.copyWith(color: s.onSurface, fontWeight: FontWeight.w500),
        unselectedLabelTextStyle: type.labelMedium?.copyWith(color: s.onSurfaceVariant, fontWeight: FontWeight.w500),
        useIndicator: true,
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(64, 56),
          padding: const JournalInsets.symmetric(horizontal: 24),
          textStyle: actionLabel.copyWith(fontSize: 16, fontWeight: JournalType.emphasis),
        ).copyWith(shape: _morph),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(64, 56),
          padding: const JournalInsets.symmetric(horizontal: 24),
          side: BorderSide(color: s.outlineVariant),
          textStyle: actionLabel.copyWith(fontSize: 16, fontWeight: JournalType.emphasis),
        ).copyWith(shape: _morph),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(64, 48),
          padding: const JournalInsets.symmetric(horizontal: 16),
          textStyle: actionLabel.copyWith(fontSize: 15, fontWeight: JournalType.emphasis),
        ).copyWith(shape: _morph),
      ),
      iconButtonTheme: IconButtonThemeData(style: ButtonStyle(shape: _morph)),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: s.primaryContainer,
        foregroundColor: s.onPrimaryContainer,
        elevation: 0,
        focusElevation: 0,
        hoverElevation: 0,
        highlightElevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.panelRadius)),
        extendedTextStyle: actionLabel.copyWith(fontSize: 15, fontWeight: JournalType.emphasis),
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        // Выбранный чип залит цветом, обводка у него прозрачная: размер при выборе не меняется.
        side: WidgetStateBorderSide.resolveWith(
          (states) => BorderSide(color: states.contains(WidgetState.selected) ? const Color(0x00000000) : s.outlineVariant),
        ),
        labelStyle: WidgetStateTextStyle.resolveWith((states) => actionLabel.copyWith(
              color: states.contains(WidgetState.selected) ? s.onSecondaryContainer : s.onSurface,
            )),
        showCheckmark: false,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: s.surfaceContainerHighest.withValues(alpha: 0.6),
        contentPadding: const JournalInsets.symmetric(horizontal: 16, vertical: 16),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: s.primary, width: 2)),
        // Значок в поле окрашивается вместе с рамкой, когда в поле ввода курсор.
        prefixIconColor: WidgetStateColor.resolveWith(
          (states) => states.contains(WidgetState.focused) ? s.primary : s.onSurfaceVariant,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        showDragHandle: true,
        dragHandleSize: const Size(36, 4),
        dragHandleColor: s.onSurfaceVariant.withValues(alpha: 0.4),
        clipBehavior: Clip.antiAlias,
        backgroundColor: s.surfaceContainerLow,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        modalElevation: 0,
        shadowColor: const Color(0x00000000),
        shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(JournalLayout.cardRadius))),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: s.surfaceContainerHigh,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        shadowColor: const Color(0x00000000),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.cardRadius)),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        elevation: 0,
        insetPadding: const JournalInsets.fromLTRB(12, 0, 12, 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: s.primary,
        refreshBackgroundColor: s.surfaceContainerHigh,
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        contentPadding: const JournalInsets.symmetric(horizontal: 16, vertical: 2),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: SegmentedButton.styleFrom(
          textStyle: actionLabel.copyWith(fontSize: 14, fontWeight: FontWeight.w600),
        ),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: s.surfaceContainerHigh,
        surfaceTintColor: const Color(0x00000000),
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
          side: BorderSide(color: s.outlineVariant),
        ),
      ),
      timePickerTheme: TimePickerThemeData(
        backgroundColor: s.surfaceContainerHigh,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.cardRadius)),
        hourMinuteShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.tileRadius)),
        dayPeriodShape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.tileRadius)),
      ),
      dividerTheme: DividerThemeData(color: s.outlineVariant.withValues(alpha: 0.6), space: 1, thickness: 1),
    );
  }
}
