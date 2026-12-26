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
        child: JournalRow(
          leading: badge,
          title: title,
          subtitle: subtitle,
          trailing: Text(
            trailing,
            style: context.tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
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
      final dx = direction * 4 * velocity / (7 + velocity.abs());
      return _RecordModeOffset(dx: dx, child: body!);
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
        alignment: Alignment.centerLeft,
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
