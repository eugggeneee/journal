import 'package:material_ui/material_ui.dart';

import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/reveal.dart';
import '../foundation/journal_theme.dart';
import '../inputs/pickers.dart';
import 'shapes.dart';
import 'widgets.dart';

// Общий «скелет» страниц «Отметки» и «Пропуски»: итоговая карточка, переключатель режимов,
// фильтр, карточки предметов и строки журнала. Страницы отличаются только данными и цветами.

/// The leading and trailing edges of one flexible accent. Their difference is
/// zero at both endpoints. Because both springs keep their *positions and
/// velocities* on interruption, the visible contour doesn't reset or acquire
/// a kink when another record is selected. Never use the lag for data or text.
class RecordShapeLag extends StatelessWidget {
  const RecordShapeLag({
    super.key,
    required this.target,
    required this.compliance,
    required this.builder,
    this.child,
  }) : assert(compliance > 0);

  final double target, compliance;
  final ValueWidgetBuilder<double> builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) => MotionValue(
    target: target,
    speed: MotionSpeed.fast,
    child: child,
    builder: (_, leading, content) => MotionValue(
      target: target,
      speed: MotionSpeed.slow,
      child: content,
      builder: (context, trailing, child) {
        final lag = leading - trailing;
        return builder(context, lag / (compliance + lag.abs()), child);
      },
    ),
  );
}

/// Keep the material handoff alive when EmptyRecordsPage is replaced by the
/// populated scaffold (or restored by Undo). Only illustration ink observes
/// it; the current labels, actions, focus and scroll geometry need no replicas.
class RecordPresence extends StatelessWidget {
  const RecordPresence({
    super.key,
    required this.populated,
    required this.child,
  });
  final bool populated;
  final Widget child;

  @override
  Widget build(BuildContext context) => RecordShapeLag(
    target: populated ? 1 : 0,
    compliance: .18,
    child: child,
    builder: (_, lag, body) => _PresenceInk(lag: lag, child: body!),
  );

  static ShapeBorder shapeOf(BuildContext context, ShapeBorder resting) {
    final lag =
        context.dependOnInheritedWidgetOfExactType<_PresenceInk>()?.lag ?? 0;
    if (lag == 0) return resting;
    return ShapeBorder.lerp(
      resting,
      expressiveShape(JournalShape.cookie),
      .74 * lag * lag,
    )!;
  }
}

class _PresenceInk extends InheritedWidget {
  const _PresenceInk({required this.lag, required super.child});
  final double lag;
  @override
  bool updateShouldNotify(_PresenceInk old) => old.lag != lag;
}

/// Итоговая карточка страницы: тональная поверхность с общей формой и внутренними отступами.
class HeroCard extends StatelessWidget {
  const HeroCard({
    super.key,
    required this.tone,
    required this.child,
    this.padding = const JournalInsets.all(JournalLayout.cardPad),
    this.expressive = true,
  });

  final Tone tone;
  final Widget child;
  final JournalInsets padding;
  final bool expressive;

  @override
  Widget build(BuildContext context) => Appear(
    child: ClipRRect(
      borderRadius: expressive
          ? JournalLayout.heroShape
          : BorderRadius.circular(JournalLayout.cardRadius),
      child: AnimatedContainer(
        duration: context.paletteMotion(Motion.long),
        curve: Motion.effects,
        color: tone.bg,
        child: Stack(
          children: [
            if (expressive)
              PositionedDirectional(
                top: -64,
                end: -44,
                child: IgnorePointer(
                  child: Container(
                    width: 224,
                    height: 224,
                    decoration: ShapeDecoration(
                      color: tone.fg.withValues(alpha: .075),
                      shape: expressiveShape(JournalShape.softCookie),
                    ),
                  ),
                ),
              ),
            Padding(padding: padding, child: child),
          ],
        ),
      ),
    ),
  );
}

/// Цветная «таблетка» со значением (средний балл, часы). Цвет и цифры меняются плавно.
class ValuePill extends StatelessWidget {
  const ValuePill({super.key, required this.tone, required this.child});
  final Tone tone;

  /// Содержимое без собственного цвета (обычно [AnimatedNumber]) — цвет текста задаёт таблетка.
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final active = TickerMode.valuesOf(context).enabled;
    final snap = context.reduceMotion || !active;
    final duration = snap ? Duration.zero : context.paletteMotion(Motion.short);
    return AnimatedContainer(
      // A zero implicit duration alone can't stop an in-flight transition.
      // This display has no editable state: settle its color and value on
      // the same frame when motion is reduced or this surface is hidden.
      key: ValueKey(snap),
      duration: duration,
      curve: Motion.standard,
      padding: const JournalInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: tone.bg,
        borderRadius: BorderRadius.circular(18),
      ),
      child: AnimatedDefaultTextStyle(
        duration: duration,
        curve: Motion.standard,
        style: (context.tt.titleMedium ?? const TextStyle()).copyWith(
          color: tone.fg,
          fontWeight: JournalType.heading,
        ),
        child: child,
      ),
    );
  }
}

/// Одна форма действия добавления в дочерних журналах. На узком экране
/// с крупным шрифтом не перекрываем длинной кнопкой содержимое, сохраняя
/// полную доступную подпись и стандартную зону нажатия.
class RecordAddFab extends StatelessWidget {
  const RecordAddFab({
    super.key,
    required this.label,
    required this.action,
    required this.onPressed,
  });

  final String label, action;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final width =
        MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    const icon = Icon(Icons.add_rounded);
    if (scale >= 1.6 && width / scale < 230) {
      return FloatingActionButton(
        heroTag: null,
        tooltip: action,
        onPressed: onPressed,
        child: icon,
      );
    }
    return FloatingActionButton.extended(
      heroTag: null,
      tooltip: action,
      onPressed: onPressed,
      icon: icon,
      label: Text(label),
    );
  }
}

/// Карточка предмета в обзоре: название, подпись, график снизу и значение справа.
class OverviewCard extends StatelessWidget {
  const OverviewCard({
    super.key,
    required this.index,
    required this.count,
    required this.title,
    required this.subtitle,
    required this.bottom,
    required this.trailing,
    this.onTap,
  });
  final int index;
  final int count;
  final String title;
  final String subtitle;
  final Widget bottom;
  final Widget trailing;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return SegmentCard(
      index: index,
      count: count,
      onTap: onTap,
      child: Padding(
        padding: const JournalInsets.fromLTRB(18, 14, 14, 14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: context.tt.titleMedium?.copyWith(
                      fontWeight: JournalType.emphasis,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: context.tt.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 10),
                  bottom,
                ],
              ),
            ),
            const SizedBox(width: 12),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// Строка журнала: значок слева, название и пояснение, справа короткая подпись (дата, часы).
/// Смахивание влево удаляет, вправо — своё действие (если задано).
class EntryTile extends StatelessWidget {
  const EntryTile({
    super.key,
    required this.index,
    required this.count,
    required this.badge,
    required this.title,
    required this.trailing,
    this.edit,
    this.appear = true,
    this.subtitle = '',
    this.onTap,
    this.dismissKey,
    this.onDelete,
    this.onSwipeRight,
    this.swipeRightIcon = Icons.check_rounded,
  });
  final bool appear;
  final int index;
  final int count;
  final Widget badge;
  final Widget? edit;
  final String title;
  final String subtitle;
  final String trailing;
  final VoidCallback? onTap;
  final Key? dismissKey;
  final VoidCallback? onDelete;
  final VoidCallback? onSwipeRight;
  final IconData swipeRightIcon;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return SegmentCard(
      appear: appear,
      index: index,
      count: count,
      dismissKey: dismissKey,
      onDelete: onDelete,
      onSwipeRight: onSwipeRight,
      swipeRightIcon: swipeRightIcon,
      onTap: onTap,
      child: RecordModeRow(
        child: Semantics(
          hint: edit == null ? null : 'Открыть расписание на дату отметки',
          child: Row(
            children: [
              Expanded(
                child: JournalRow(
                  leading: badge,
                  title: title,
                  subtitle: subtitle,
                  trailing: Text(
                    trailing,
                    style: context.tt.labelLarge?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
              ?edit,
            ],
          ),
        ),
      ),
    );
  }
}

/// Режим меняет только одну ленту. Нет второго списка, полупрозрачных
/// букв и повторного каскада при быстрой смене фильтров.
class RecordModeSlivers extends StatelessWidget {
  const RecordModeSlivers({
    super.key,
    required this.mode,
    required this.slivers,
  });
  final int mode;
  final List<Widget> slivers;

  @override
  Widget build(BuildContext context) => MotionValue.sampled(
    target: mode.toDouble(),
    speed: MotionSpeed.fast,
    child: SliverMainAxisGroup(slivers: slivers),
    builder: (context, _, velocity, body) {
      final direction = Directionality.of(context) == TextDirection.ltr
          ? 1
          : -1;
      final load = velocity / (7 + velocity.abs());
      final flex = MotionPolicy.levelOf(context) == 0 ? 1.32 * load : 0.0;
      final dx = direction * 4 * load;
      return JointTension(
        pull: flex,
        child: _RecordModeOffset(dx: dx, child: body!),
      );
    },
  );
}

class _RecordModeOffset extends InheritedWidget {
  const _RecordModeOffset({required this.dx, required super.child});
  final double dx;
  @override
  bool updateShouldNotify(_RecordModeOffset old) => dx != old.dx;
}

/// На выбор вкладки откликается содержание строк, а не неподвижные заголовки
/// и фильтры. Высота списка, hit targets и координаты прокрутки неизменны.
class RecordModeRow extends StatelessWidget {
  const RecordModeRow({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dx =
        context.dependOnInheritedWidgetOfExactType<_RecordModeOffset>()?.dx ??
        0;
    return Transform.translate(
      offset: Offset(dx, 0),
      transformHitTests: false,
      child: child,
    );
  }
}

/// Кнопка-фильтр над списком журнала — на обеих страницах на одном и том же месте.
class SliverFilterRow extends StatelessWidget {
  const SliverFilterRow({
    super.key,
    required this.label,
    required this.active,
    required this.onTap,
    required this.onClear,
  });
  final String label;
  final bool active;
  final VoidCallback onTap;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const JournalInsets.fromLTRB(16, 8, 16, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: FilterButton(
          icon: Icons.filter_list_rounded,
          label: label,
          active: active,
          onClear: onClear,
          onTap: onTap,
        ),
      ),
    ),
  );
}

/// Короткое сообщение в списке («ничего не найдено»).
class SliverNote extends StatelessWidget {
  const SliverNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => SliverToBoxAdapter(
    child: Padding(
      padding: const JournalInsets.all(32),
      child: Center(
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: context.tt.bodyLarge?.copyWith(
            color: context.cs.onSurfaceVariant,
          ),
        ),
      ),
    ),
  );
}
