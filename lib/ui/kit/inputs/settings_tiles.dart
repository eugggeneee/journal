import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/reveal.dart';
import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/tab_switcher.dart';
import '../foundation/journal_theme.dart';
import '../components/widgets.dart';
import '../components/shapes.dart';

/// Строка настроек в стиле Material: значок слева, заголовок, пояснение и действие справа.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = false,
    this.plain = false,
    this.tone,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  /// Значок без подложки (переключатели и справочные строки).
  final bool plain;

  /// Пастельный тон подложки или цвета значка.
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final row = BadgeRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      showChevron: showChevron,
      plain: plain,
      tone: tone,
    );
    if (onTap == null) return row;
    return PressScale.contour(
      enabled: !plain,
      builder: (_, _, child) => child!,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// Переключатель Material 3 с галочкой на включённом положении.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MotionValue(
    enabled: MotionPolicy.levelOf(context) == 0,
    target: value ? 1 : 0,
    builder: (context, amount, child) {
      final neck = 4 * amount * (1 - amount);
      return Transform.scale(
        scaleX: 1 + .095 * neck,
        scaleY: 1 - .16 * neck,
        transformHitTests: false,
        child: child,
      );
    },
    child: Switch(
      value: value,
      onChanged: switch (onChanged) {
        final callback? => (v) {
          Haptics.selection();
          callback(v);
        },
        null => null,
      },
      thumbIcon: WidgetStateProperty.resolveWith<Icon?>(
        (states) => states.contains(WidgetState.selected)
            ? const Icon(Icons.check_rounded)
            : null,
      ),
    ),
  );
}

/// Строка настроек с нейтральной выразительной подложкой значка.
/// Кладётся внутрь [SegmentCard].
class BadgeRow extends StatelessWidget {
  const BadgeRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.titleBadge,
    this.trailing,
    this.showChevron = true,
    this.plain = false,
    this.tone,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? titleBadge;
  final Widget? trailing;
  final bool showChevron;
  final bool plain;
  final Tone? tone;

  @override
  Widget build(BuildContext context) => JournalRow(
    leading: SettingsBadge(icon: icon, tone: tone, plain: plain),
    alignMultiline: true,
    title: title,
    titleBadge: titleBadge,
    subtitle: subtitle,
    trailing:
        trailing ??
        (showChevron
            ? Icon(
                Icons.chevron_right_rounded,
                color: context.cs.onSurfaceVariant,
              )
            : null),
  );
}

/// Нейтральная по умолчанию форма ведущего значка в настройках.
class SettingsBadge extends StatelessWidget {
  const SettingsBadge({
    super.key,
    required this.icon,
    this.tone,
    this.size = 48,
    this.plain = false,
  });
  final IconData icon;
  final Tone? tone;
  final double size;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final colors = tone ?? Tone(cs.surfaceContainerHigh, cs.onSurfaceVariant);
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: ContactInk.shapeOf(
            context,
            expressiveShape(JournalShape.cookie),
          ),
          color: plain ? const Color(0x00000000) : colors.bg,
        ),
        child: Center(
          child: Icon(icon, size: size * .5, color: colors.fg),
        ),
      ),
    );
  }
}

/// Цветной акцент настроек с фоновыми формами, не перехватывающими нажатия.
class SettingsHeroArtwork extends StatelessWidget {
  const SettingsHeroArtwork({
    super.key,
    required this.child,
    required this.color,
  });
  final Color color;
  final Widget child;

  static const radius = BorderRadius.only(
    topLeft: Radius.circular(48),
    topRight: Radius.circular(48),
    bottomRight: Radius.circular(48),
    bottomLeft: Radius.circular(16),
  );

  @override
  Widget build(BuildContext context) {
    Widget shape(double size, double alpha, double flex) => IgnorePointer(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: color.withValues(alpha: alpha),
            shape: ContactInk.shapeOf(
              context,
              ShapeBorder.lerp(
                expressiveShape(JournalShape.softCookie),
                expressiveShape(JournalShape.flower),
                flex,
              )!,
            ),
          ),
        ),
      ),
    );
    final route = JournalRouteTitleTravel.routeOf(context);
    return AnimatedBuilder(
      animation: route,
      child: child,
      builder: (context, content) {
        final t = route.value;
        final bend = 4 * t * (1 - t);
        final flex = MotionPolicy.levelOf(context) == 0 && !context.reduceMotion
            ? bend * bend
            : 0.0;
        // Обе розетки следуют системному жесту, включая отмену.
        return ClipRRect(
          borderRadius: BorderRadius.lerp(
            radius,
            const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(48),
              bottomLeft: Radius.circular(52),
              bottomRight: Radius.circular(12),
            ),
            flex,
          )!,
          child: Stack(
            children: [
              Positioned(
                right: -16 + 86 * flex,
                top: -64 + 14 * flex,
                child: shape(144, .12, flex),
              ),
              Positioned(
                right: -28 - 32 * flex,
                bottom: -64 + 22 * flex,
                child: shape(144, .09, flex * t),
              ),
              content!,
            ],
          ),
        );
      },
    );
  }
}

/// Полноразмерный лист настроек: общая высота для палитры, справки и редакторов.
class SettingsDetailSheet extends StatelessWidget {
  const SettingsDetailSheet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: (context.screen.height * .88).clamp(0.0, 760.0).toDouble(),
    child: child,
  );
}
