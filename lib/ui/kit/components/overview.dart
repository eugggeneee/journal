import 'package:material_ui/material_ui.dart';

import '../animation/motion.dart';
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
        duration: context.motion(Motion.long),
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

/// Верх итоговой карточки: подпись, крупное число (с единицей) и короткие пояснения справа.
class HeroHeader extends StatelessWidget {
  const HeroHeader({
    super.key,
    required this.caption,
    required this.value,
    required this.fg,
    this.unit,
    this.aside = const [],
  });
  final String caption;

  /// Крупное число — обычно [AnimatedNumber].
  final Widget value;
  final Color fg;
  final String? unit;

  /// Одна-две строки справа («12 отметок», «5 предметов»).
  final List<String> aside;

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    final metric = Wrap(
      crossAxisAlignment: WrapCrossAlignment.end,
      spacing: 6,
      children: [
        value,
        if (unit != null)
          Text(unit!, style: tt.titleMedium?.copyWith(color: fg)),
      ],
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          caption,
          style: tt.titleSmall?.copyWith(
            color: fg,
            fontWeight: JournalType.emphasis,
          ),
        ),
        const SizedBox(height: 6),
        SizedBox(
          width: double.infinity,
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 16,
            runSpacing: 4,
            children: [
              metric,
              if (aside.isNotEmpty)
                Text(
                  aside.join(' · '),
                  style: tt.labelLarge?.copyWith(color: fg),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Цветная «таблетка» со значением (средний балл, часы). Цвет и цифры меняются плавно.
class ValuePill extends StatelessWidget {
  const ValuePill({super.key, required this.tone, required this.child});
  final Tone tone;

  /// Содержимое без собственного цвета (обычно [AnimatedNumber]) — цвет текста задаёт таблетка.
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedContainer(
    duration: Motion.short,
    curve: Motion.standard,
    padding: const JournalInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: tone.bg,
      borderRadius: BorderRadius.circular(18),
    ),
    child: AnimatedDefaultTextStyle(
      duration: Motion.short,
      curve: Motion.standard,
      style: (context.tt.titleMedium ?? const TextStyle()).copyWith(
        color: tone.fg,
        fontWeight: JournalType.heading,
      ),
      child: child,
    ),
  );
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
    this.subtitle = '',
    this.onTap,
    this.dismissKey,
    this.onDelete,
    this.onSwipeRight,
    this.swipeRightIcon = Icons.check_rounded,
  });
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
      index: index,
      count: count,
      dismissKey: dismissKey,
      onDelete: onDelete,
      onSwipeRight: onSwipeRight,
      swipeRightIcon: swipeRightIcon,
      onTap: onTap,
      child: JournalRow(
        leading: badge,
        title: title,
        subtitle: subtitle,
        trailing: Text(
          trailing,
          style: context.tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
    );
  }
}

/// Содержимое режима: при смене режима (новый [key]) плавно проявляется, а карточки внутри
/// въезжают каскадом.
class FadeInSlivers extends StatefulWidget {
  const FadeInSlivers({super.key, required this.slivers});
  final List<Widget> slivers;

  @override
  State<FadeInSlivers> createState() => _FadeInSliversState();
}

class _FadeInSliversState extends State<FadeInSlivers>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: Motion.medium,
  );
  late final Animation<double> _fade = _c.drive(
    CurveTween(curve: Curves.easeOut),
  );

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      _c.value = 1;
    } else if (!_started) {
      _c.duration = Motion.short;
      _c.forward(from: .25);
    }
    _started = true;
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => SliverFadeTransition(
    opacity: context.reduceMotion ? kAlwaysCompleteAnimation : _fade,
    sliver: SliverMainAxisGroup(slivers: widget.slivers),
  );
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
