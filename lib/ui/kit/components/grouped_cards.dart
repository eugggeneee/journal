part of 'widgets.dart';

BorderRadius segmentRadius(
  int i,
  int n, {
  double outer = JournalLayout.cardRadius,
  double inner = JournalLayout.joinedRadius,
}) => BorderRadius.vertical(
  top: Radius.circular(i == 0 ? outer : inner),
  bottom: Radius.circular(i == n - 1 ? outer : inner),
);

/// A heading and joined cards on the page itself, without a second panel.
/// The enclosing page supplies its gutter; margin adds only an explicit gap.
class JournalGroup extends StatelessWidget {
  const JournalGroup({
    super.key,
    required this.children,
    this.header,
    this.footer,
    this.margin = JournalInsets.zero,
  });
  final List<Widget> children;
  final Widget? header, footer;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty && header == null && footer == null) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: margin,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (header != null) JournalGroupHeading(child: header!),
          for (var i = 0; i < children.length; i++)
            if (children[i] is JournalGroupContent)
              children[i]
            else
              JournalGroupRow(
                key: children[i].key is LocalKey
                    ? _GroupChildKey(children[i].key!)
                    : null,
                first: i == 0 || children[i - 1] is JournalGroupContent,
                last:
                    i == children.length - 1 ||
                    children[i + 1] is JournalGroupContent,
                child: children[i],
              ),
          if (footer != null)
            Padding(
              padding: const JournalInsets.fromLTRB(8, 8, 8, 4),
              child: footer!,
            ),
        ],
      ),
    );
  }
}

/// Use for controls/grids that already draw their own shape. As a direct
/// child of JournalGroup it receives neither a surface nor a clip; it owns
/// its own spacing. Ordinary rows on either side finish their own shape.
class JournalGroupContent extends StatelessWidget {
  const JournalGroupContent({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => child;
}

/// Строка строит собственный SegmentCard через Builder/ListenableBuilder.
/// Сохраняет общие скругления и зазор, не рисуя вторую подложку.
class JournalGroupSurface extends StatelessWidget {
  const JournalGroupSurface({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}

/// Private key namespace: moving a keyed row preserves its state, but its
/// child's public key (and any GlobalKey) still occurs exactly once.
class _GroupChildKey extends ValueKey<Key> {
  const _GroupChildKey(super.value);
}

/// Optional page margin around a lazy collection; never paints a background.
class JournalSliverGroup extends StatelessWidget {
  const JournalSliverGroup({
    super.key,
    required this.sliver,
    this.margin = JournalInsets.zero,
  });
  final Widget sliver;
  final EdgeInsetsGeometry margin;

  @override
  Widget build(BuildContext context) => margin == JournalInsets.zero
      ? sliver
      : SliverPadding(padding: margin, sliver: sliver);
}

class JournalGroupHeading extends StatelessWidget {
  const JournalGroupHeading({super.key, required this.child});
  final Widget child;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.fromLTRB(4, 4, 4, 4),
    child: Semantics(header: true, child: child),
  );
}

/// Картинки, InkWell и Dismissible остаются настоящими дочерними элементами:
/// слой добавляет только цвет/геометрию, не перехватывая фокус или жесты.
class JournalGroupRow extends StatelessWidget {
  const JournalGroupRow({
    super.key,
    required this.first,
    required this.last,
    required this.child,
    this.ownsSurface = false,
  });
  final bool first, last;
  final Widget child;

  /// A SegmentCard behind a record wrapper owns the sole painted surface.
  /// The row provides its section boundaries and gap, never a second clip.
  final bool ownsSurface;
  @override
  Widget build(BuildContext context) {
    final isSegment =
        ownsSurface || child is SegmentCard || child is JournalGroupSurface;
    final bounds = _GroupRowBounds(
      first: first,
      last: last,
      isSegment: isSegment,
      child: isSegment
          ? child
          : _GroupCorners(
              first: first,
              last: last,
              outer: JournalLayout.groupRowRadius,
              child: child,
              builder: (context, radius, content) => Material(
                // Пружина уже вычислила видимый контур этого кадра.
                animationDuration: Duration.zero,
                color: journalGroupRow(context.cs),
                borderRadius: JointTension.shape(context, radius),
                clipBehavior: Clip.antiAlias,
                child: content,
              ),
            ),
    );
    return MotionValue(
      target: last ? 0.0 : JournalLayout.groupGap,
      domain: MotionDomain.effects,
      speed: MotionSpeed.fast,
      child: bounds,
      builder: (context, gap, content) => Padding(
        padding: JournalInsets.only(
          bottom: gap.clamp(0, JournalLayout.groupGap).toDouble(),
        ),
        child: content,
      ),
    );
  }
}

/// Retarget each edge independently: adding or removing a neighbour doesn't
/// restart the other corner, and never changes the row's hit region.
class _GroupCorners extends StatelessWidget {
  const _GroupCorners({
    required this.first,
    required this.last,
    required this.outer,
    required this.child,
    required this.builder,
  });
  final bool first, last;
  final double outer;
  final Widget child;
  final Widget Function(BuildContext, BorderRadius, Widget?) builder;
  @override
  Widget build(BuildContext context) => MotionValue(
    target: first ? outer : JournalLayout.joinedRadius,
    speed: MotionSpeed.standard,
    builder: (context, top, _) => MotionValue(
      target: last ? outer : JournalLayout.joinedRadius,
      speed: MotionSpeed.standard,
      child: child,
      builder: (context, bottom, content) => builder(
        context,
        BorderRadius.vertical(
          top: Radius.circular(math.max(0.0, top)),
          bottom: Radius.circular(math.max(0.0, bottom)),
        ),
        content,
      ),
    ),
  );
}

class _GroupRowBounds extends InheritedWidget {
  const _GroupRowBounds({
    required this.first,
    required this.last,
    required this.isSegment,
    required super.child,
  });
  final bool first, last, isSegment;
  @override
  bool updateShouldNotify(_GroupRowBounds oldWidget) =>
      oldWidget.first != first ||
      oldWidget.last != last ||
      oldWidget.isSegment != isSegment;
}

/// Элемент «сегментированного списка» Material 3 Expressive: крайние карточки скруглены сильнее,
/// между карточками — тонкий зазор. Умеет смахиваться: влево — удалить, вправо — своё действие.
/// Значок под карточкой растёт вместе со смахиванием, а когда порог пройден, откликается вибрацией.
class SegmentCard extends StatefulWidget {
  const SegmentCard({
    super.key,
    required this.index,
    required this.count,
    required this.child,
    this.color,
    this.onTap,
    this.onLongPress,
    this.borderRadius,
    this.dismissKey,
    this.onDelete,
    this.onSwipeRight,
    this.swipeRightIcon = Icons.check_rounded,
    this.appear = true,
  });
  final int index;
  final int count;
  final Widget child;
  final Color? color;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final BorderRadius? borderRadius;
  final Key? dismissKey;
  final VoidCallback? onDelete;
  final VoidCallback? onSwipeRight;
  final IconData swipeRightIcon;

  /// Плавное появление при первом показе (выключается, когда карточку анимирует родитель).
  final bool appear;

  @override
  State<SegmentCard> createState() => _SegmentCardState();
}

class _SegmentCardState extends State<SegmentCard> {
  /// Доля смахивания 0…1 (порог срабатывания у Dismissible — 0,4 ширины).
  final ValueNotifier<double> _swipe = ValueNotifier<double>(0);

  @override
  void dispose() {
    _swipe.dispose();
    super.dispose();
  }

  void _onUpdate(DismissUpdateDetails d) {
    if (d.reached && !d.previousReached) Haptics.selection();
    _swipe.value = d.progress;
  }

  Widget _swipeBackground({
    required Color bg,
    required Color fg,
    required IconData icon,
    required Alignment alignment,
  }) => Container(
    color: bg,
    alignment: alignment,
    padding: const JournalInsets.symmetric(horizontal: 24),
    child: ValueListenableBuilder<double>(
      valueListenable: _swipe,
      builder: (context, progress, child) {
        final t = (progress / 0.4).clamp(0.0, 1.0).toDouble();
        if (context.reduceMotion) return child!;
        return Opacity(
          opacity: t,
          child: Transform.scale(
            scale: 0.6 + 0.4 * Motion.spring.transform(t),
            child: child,
          ),
        );
      },
      child: Icon(icon, color: fg),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final bounds = context
        .dependOnInheritedWidgetOfExactType<_GroupRowBounds>();
    final aligned =
        bounds != null &&
        (bounds.isSegment ||
            (bounds.first == (widget.index == 0) &&
                bounds.last == (widget.index == widget.count - 1)));
    final first = aligned ? bounds.first : widget.index == 0;
    final last = aligned ? bounds.last : widget.index == widget.count - 1;
    final outer = aligned
        ? JournalLayout.groupRowRadius
        : JournalLayout.cardRadius;
    final d = context.motion(Motion.short);
    Widget inner = InkWell(onTap: widget.onTap, child: widget.child);
    final onLong = widget.onLongPress;
    if (onLong != null) {
      // Удержание срабатывает быстрее стандартных полусекунды: отметка пропуска не заставляет ждать.
      inner = RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          LongPressGestureRecognizer:
              GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                () => LongPressGestureRecognizer(duration: kQuickHold),
                (r) => r.onLongPress = () {
                  Haptics.selection();
                  onLong();
                },
              ),
        },
        child: inner,
      );
    }
    Widget body = Material(
      color:
          widget.color ??
          (bounds == null ? cs.surfaceContainerLow : journalGroupRow(cs)),
      child: inner,
    );
    if (widget.dismissKey != null) {
      body = Dismissible(
        key: widget.dismissKey!,
        direction: widget.onSwipeRight != null
            ? DismissDirection.horizontal
            : DismissDirection.endToStart,
        movementDuration: context.motion(Motion.medium),
        resizeDuration: context.reduceMotion ? null : Motion.short,
        onUpdate: _onUpdate,
        background: _swipeBackground(
          bg: cs.primaryContainer,
          fg: cs.onPrimaryContainer,
          icon: widget.swipeRightIcon,
          alignment: Alignment.centerLeft,
        ),
        secondaryBackground: _swipeBackground(
          bg: cs.errorContainer,
          fg: cs.onErrorContainer,
          icon: Icons.delete_outline_rounded,
          alignment: Alignment.centerRight,
        ),
        confirmDismiss: (dir) async {
          if (dir == DismissDirection.startToEnd) {
            widget.onSwipeRight?.call();
            return false;
          }
          return true;
        },
        onDismissed: (_) => widget.onDelete?.call(),
        child: body,
      );
    }
    // Когда рядом появляется или исчезает карточка, скругления и зазоры меняются плавно.
    final explicitRadius = widget.borderRadius;
    Widget clip(BorderRadius rest, Widget? content) => PressScale.contour(
      enabled: widget.onTap != null || widget.onLongPress != null,
      builder: (context, pressure, child) => ClipRRect(
        borderRadius: ContactInk.corners(
          context,
          JointTension.shape(context, rest),
          pressure,
        ),
        child: child,
      ),
      child: content!,
    );
    final shape = explicitRadius == null
        ? _GroupCorners(
            first: first,
            last: last,
            outer: outer,
            child: body,
            builder: (context, radius, content) => clip(radius, content),
          )
        : TweenAnimationBuilder<BorderRadius?>(
            tween: BorderRadiusTween(end: explicitRadius),
            duration: d,
            curve: Motion.standard,
            builder: (context, radius, child) =>
                clip(radius ?? explicitRadius, child),
            child: body,
          );
    final card = MotionValue(
      target: aligned || widget.index == widget.count - 1
          ? 0.0
          : JournalLayout.groupGap,
      domain: MotionDomain.effects,
      speed: MotionSpeed.fast,
      child: shape,
      builder: (context, gap, content) => Padding(
        padding: JournalInsets.only(
          bottom: gap.clamp(0, JournalLayout.groupGap).toDouble(),
        ),
        child: content,
      ),
    );
    return widget.appear ? Appear(index: widget.index, child: card) : card;
  }
}

/// Значок в цветном квадрате: тот же размер и скругление, что у номеров пар и отметок. Основа строк списков.
///
/// Правило подложки: значок стоит на цветной подложке, когда строка ведёт на другой экран или это главное
/// действие. Переключатели, справочные строки и значки на уже закрашенных поверхностях рисуются
/// без подложки ([plain]) — только цветной значок. Так экран не превращается в ряд одинаковых плиток.
class IconBox extends StatelessWidget {
  const IconBox({
    super.key,
    required this.icon,
    this.size = 44,
    this.glyphSize = 24,
    this.tone,
    this.plain = false,
    this.color,
  });
  final IconData icon;
  final double glyphSize;
  final double size;

  /// Свои цвета подложки и значка (например, пастельный тон раздела). По умолчанию — акцент темы.
  final Tone? tone;

  /// Без подложки: значок занимает тот же квадрат, поэтому текст в строках не сдвигается.
  final bool plain;

  /// Цвет значка без подложки; по умолчанию берётся из [tone] или акцента темы.
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final t = tone ?? iconTone(context.cs);
    if (plain) {
      return SizedBox(
        width: size,
        height: size,
        child: Center(
          child: MotionChange(
            value: icon,
            child: Icon(icon, size: glyphSize, color: color ?? t.fg),
          ),
        ),
      );
    }
    return AnimatedContainer(
      key: ValueKey(
        context.reduceMotion || PalettePaintScope.directOf(context),
      ),
      duration: context.paletteMotion(Motion.short),
      curve: Motion.effects,
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: t.bg,
        borderRadius: BorderRadius.circular(size * 14 / 44),
      ),
      child: MotionChange(
        value: icon,
        child: Icon(icon, size: glyphSize, color: color ?? t.fg),
      ),
    );
  }
}

/// Одна геометрия для равноправных действий и показателей внутри группы.
class GroupTile extends StatelessWidget {
  const GroupTile({
    super.key,
    required this.index,
    required this.count,
    required this.color,
    required this.child,
    required this.onTap,
  });
  final int index, count;
  final Color color;
  final Widget child;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final rest = BorderRadiusDirectional.horizontal(
      start: Radius.circular(
        index == 0 ? JournalLayout.panelRadius : JournalLayout.joinedRadius,
      ),
      end: Radius.circular(
        index == count - 1
            ? JournalLayout.panelRadius
            : JournalLayout.joinedRadius,
      ),
    ).resolve(Directionality.of(context));
    return PressScale.contour(
      builder: (context, pressure, content) => ConnectedBand.paintCell(
        context,
        index,
        color,
        ContactInk.corners(context, rest, pressure),
        InkWell(
          onTap: onTap,
          // A rectangular splash would lag behind the yielding seam.
          splashFactory: ConnectedBand.respondsToTouch(context)
              ? NoSplash.splashFactory
              : null,
          highlightColor: ConnectedBand.respondsToTouch(context)
              ? const Color(0x00000000)
              : null,
          borderRadius: ContactInk.corners(context, rest, pressure),
          child: content,
        ),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: JournalLayout.touchTarget),
        child: child,
      ),
    );
  }
}

class JournalRow extends StatelessWidget {
  const JournalRow({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.titleBadge,
    this.trailing,
    this.onTap,
    this.compact = false,
    this.alignMultiline = false,
    this.padding = JournalLayout.rowPadding,
  });
  final bool compact;
  // Значок и действие в высоких строках настроек стоят у начала текста,
  // а не посередине длинного описания. Короткая строка сохраняет центр.
  final bool alignMultiline;
  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? titleBadge;
  final Widget? trailing;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;

  Widget _title(BuildContext context) => Text(
    title,
    style: (compact ? context.tt.titleSmall : context.tt.titleMedium)?.copyWith(
      fontWeight: JournalType.emphasis,
      height: 1.2,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final row = Padding(
      padding: padding,
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          // На узком месте дата/число часов переносится целиком в колонку
          // записи, чтобы длинная подпись не вытеснила её заголовок.
          final stacked = trailing is Text && box.maxWidth / scale < 275;
          final labels = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (titleBadge case final badge?)
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [_title(context), badge],
                )
              else
                _title(context),
              if (subtitle?.isNotEmpty == true)
                Padding(
                  padding: const JournalInsets.only(top: 2),
                  child: Text(
                    subtitle!,
                    style:
                        (compact ? context.tt.bodySmall : context.tt.bodyMedium)
                            ?.copyWith(
                              color: context.cs.onSurfaceVariant,
                              height: 1.25,
                            ),
                  ),
                ),
              if (stacked)
                Padding(
                  padding: const JournalInsets.only(top: 4),
                  child: trailing!,
                ),
            ],
          );
          // При крупном шрифте на телефоне даже одно слово может не умещаться
          // между иконкой и действием. Заголовок получает всю ширину, а кнопка
          // остаётся самостоятельной (без MergeSemantics/второй зоны нажатия).
          if ((scale >= 1.6 && box.maxWidth / scale < 235) ||
              (alignMultiline &&
                  trailing != null &&
                  box.maxWidth / scale < 250)) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    leading,
                    if (trailing != null && !stacked)
                      trailing!
                    else if (trailing == null && onTap != null)
                      Icon(
                        Icons.chevron_right_rounded,
                        color: context.cs.onSurfaceVariant,
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                labels,
              ],
            );
          }
          Widget aligned(Widget child) => alignMultiline
              ? ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: JournalLayout.touchTarget,
                  ),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    heightFactor: 1,
                    child: child,
                  ),
                )
              : child;
          return Row(
            crossAxisAlignment: alignMultiline
                ? CrossAxisAlignment.start
                : CrossAxisAlignment.center,
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(child: aligned(labels)),
              if (!stacked && (trailing != null || onTap != null)) ...[
                const SizedBox(width: 8),
                aligned(
                  trailing is Text
                      ? ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .42,
                          ),
                          child: trailing!,
                        )
                      : trailing ??
                            Icon(
                              Icons.chevron_right_rounded,
                              color: context.cs.onSurfaceVariant,
                            ),
                ),
              ],
            ],
          );
        },
      ),
    );
    if (onTap == null) return row;
    return PressScale(
      child: InkWell(
        borderRadius: BorderRadius.circular(JournalLayout.panelRadius),
        onTap: () {
          Haptics.selection();
          onTap!();
        },
        child: row,
      ),
    );
  }
}
