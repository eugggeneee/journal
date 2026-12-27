import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../../../core/haptics.dart';
import '../../app/scope.dart';
import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/reveal.dart';
import '../animation/selection_mark.dart';
import '../foundation/journal_theme.dart';
import '../components/shapes.dart';
import '../components/widgets.dart';
import '../sheets/select_sheet.dart';
import '../sheets/sheet.dart';

/// Чип выбора (ChoiceChip Material 3) с вибрацией.
class ChoiceTag extends StatelessWidget {
  const ChoiceTag({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.labelMaxWidth,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;
  final double? labelMaxWidth;

  @override
  Widget build(BuildContext context) => PressScale.contour(
    builder: (context, pressure, child) => ChoiceChip(
      label: child!,
      labelStyle: context.tt.labelMedium?.copyWith(
        color: selected
            ? context.cs.onPrimaryContainer
            : context.cs.onSurfaceVariant,
      ),
      avatar: icon == null
          ? null
          : Icon(
              icon,
              size: 16,
              color: selected
                  ? context.cs.onPrimaryContainer
                  : context.cs.onSurfaceVariant,
            ),
      selected: selected,
      showCheckmark: false,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      selectedColor: context.cs.primaryContainer,
      shape: RoundedRectangleBorder(
        borderRadius: ContactInk.corners(
          context,
          BorderRadius.circular(JournalLayout.shapeXs),
          pressure,
        ),
      ),
      side: BorderSide(
        color: selected ? const Color(0x00000000) : context.cs.outlineVariant,
      ),
      onSelected: (_) {
        Haptics.selection();
        onTap();
      },
    ),
    child: labelMaxWidth == null
        ? Text(label)
        : ConstrainedBox(
            constraints: BoxConstraints(maxWidth: labelMaxWidth!),
            child: Text(label, softWrap: true, maxLines: 2),
          ),
  );
}

/// «Сегодня» / «Вчера» / выбор любой даты.
class DayChips extends StatelessWidget {
  const DayChips({super.key, required this.date, required this.onChanged});
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = today();
    final y = addDays(t, -1);
    final custom = !sameDay(date, t) && !sameDay(date, y);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        ChoiceTag(
          label: 'Сегодня',
          icon: Icons.today_rounded,
          selected: sameDay(date, t),
          onTap: () => onChanged(t),
        ),
        ChoiceTag(
          label: 'Вчера',
          icon: Icons.history_rounded,
          selected: sameDay(date, y),
          onTap: () => onChanged(y),
        ),
        ChoiceTag(
          label: custom
              ? '${weekdayShort(date)}, ${shortDate(date)}'
              : 'Выбрать дату',
          icon: Icons.calendar_month_rounded,
          selected: custom,
          onTap: () async {
            final d = await pickDay(context, date);
            if (d != null) onChanged(dateOnly(d));
          },
        ),
      ],
    );
  }
}

// ───────────────────────── поле выбора (нижняя шторка) ─────────────────────────

/// Строка-поле Material 3: значок слева, подпись, текущее значение и «стрелки» справа.
/// Нажатие открывает шторку или экран выбора — сама строка ничего не знает о выборе.
class FieldTile extends StatelessWidget {
  const FieldTile({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.leading,
    this.valueLabel,
    this.placeholder = 'Выберите',
    this.trailing,
  });
  final String label;
  final VoidCallback? onTap;
  final IconData? icon;

  /// Свой виджет вместо значка (например, образец цвета темы).
  final Widget? leading;
  final String? valueLabel;
  final String placeholder;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final has = valueLabel != null && valueLabel!.isNotEmpty;
    final enabled = onTap != null;
    final VoidCallback? tap = enabled
        ? () {
            Haptics.selection();
            FocusManager.instance.primaryFocus?.unfocus();
            onTap!();
          }
        : null;
    return Semantics(
      button: true,
      enabled: enabled,
      label: '$label: ${has ? valueLabel : placeholder}',
      onTap: tap,
      excludeSemantics: true,
      child: ContactSurface(
        enabled: enabled,
        color: cs.surfaceContainerLow,
        radius: BorderRadius.circular(JournalLayout.cardRadius),
        child: InkWell(
          onTap: tap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 72),
            child: Padding(
              padding: const JournalInsets.fromLTRB(14, 12, 12, 12),
              child: Row(
                children: [
                  SizedBox(
                    width: 48,
                    height: 48,
                    child: leading != null
                        ? Center(child: leading)
                        : Builder(
                            builder: (context) => DecoratedBox(
                              decoration: ShapeDecoration(
                                color: cs.surfaceContainer,
                                shape: ContactInk.shapeOf(
                                  context,
                                  MaterialShapeBorder(
                                    shape: MaterialShapes.clover8Leaf,
                                  ),
                                ),
                              ),
                              child: Icon(
                                icon,
                                size: 22,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          label,
                          style: context.tt.titleMedium?.copyWith(
                            color: cs.onSurface,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          has ? valueLabel! : placeholder,
                          style: context.tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  trailing ??
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 24,
                        color: cs.onSurfaceVariant,
                      ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Поле выбора Material 3: нажали — снизу открылась шторка со всеми вариантами
/// (при длинном списке — с поиском). Ничего не обрезается и не нужно листать по горизонтали.
class SelectField<T> extends StatelessWidget {
  const SelectField({
    super.key,
    required this.label,
    required this.icon,
    required this.options,
    required this.onSelected,
    this.value,
    this.valueLabel,
    this.placeholder = 'Выберите',
    this.sheetTitle,
    this.sheetSubtitle,
    this.actions = const [],
  });
  final String label;
  final IconData icon;
  final T? value;
  final String? valueLabel;
  final String placeholder;
  final String? sheetTitle;
  final String? sheetSubtitle;
  final List<MenuOption<T>> options;
  final List<MenuAction> actions;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => FieldTile(
    label: label,
    icon: icon,
    valueLabel: valueLabel,
    placeholder: placeholder,
    onTap: () => showSelectSheet<T>(
      context,
      title: sheetTitle ?? label,
      subtitle: sheetSubtitle,
      options: options,
      value: value,
      actions: actions,
      onSelected: onSelected,
    ),
  );
}

/// Кнопка-фильтр над списком: показывает текущий выбор, по нажатию открывает шторку.
/// Когда фильтр включён, подсвечивается и получает крестик сброса.
class FilterButton extends StatelessWidget {
  const FilterButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
    this.onClear,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final fg = active ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final clearable = active && onClear != null;
    return PressScale.contour(
      builder: (context, pressure, child) => Material(
        animationDuration: Duration.zero,
        color: active ? cs.primaryContainer : const Color(0x00000000),
        shape: RoundedRectangleBorder(
          borderRadius: ContactInk.corners(
            context,
            BorderRadius.circular(JournalLayout.shapeXs),
            pressure,
          ),
          side: BorderSide(
            color: active ? const Color(0x00000000) : cs.outlineVariant,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: child,
      ),
      child: InkWell(
        onTap: () {
          Haptics.selection();
          onTap();
        },
        // Длинное название предмета плавно растягивает кнопку, а не переставляет её рывком.
        child: MotionSize(
          duration: context.motion(Motion.short),
          curve: Motion.standard,
          alignment: AlignmentDirectional.centerStart.resolve(
            Directionality.of(context),
          ),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: JournalLayout.touchTarget,
            ),
            child: Padding(
              padding: JournalInsets.fromLTRB(12, 0, clearable ? 0 : 8, 0),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18, color: fg),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      label,
                      style: context.tt.labelLarge?.copyWith(
                        color: active ? cs.onPrimaryContainer : cs.onSurface,
                        fontWeight: JournalType.emphasis,
                      ),
                    ),
                  ),
                  if (clearable)
                    Semantics(
                      button: true,
                      label: 'Сбросить фильтр',
                      excludeSemantics: true,
                      onTap: () {
                        Haptics.selection();
                        onClear!();
                      },
                      child: InkResponse(
                        radius: 20,
                        onTap: () {
                          Haptics.selection();
                          onClear!();
                        },
                        child: SizedBox.square(
                          dimension: JournalLayout.touchTarget,
                          child: Icon(Icons.close_rounded, size: 18, color: fg),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Выбор предмета: нижняя шторка — сначала предметы из расписания дня, затем все остальные.
class SubjectPicker extends StatelessWidget {
  const SubjectPicker({
    super.key,
    required this.selected,
    required this.onSelect,
    this.suggested = const [],
    this.label = 'Предмет',
  });
  final String selected;
  final ValueChanged<String> onSelect;
  final List<String> suggested;
  final String label;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final first = <String>[];
    for (final s in suggested) {
      if (!first.contains(s)) first.add(s);
    }
    final rest = <String>[];
    for (final s in store.knownSubjects()) {
      if (!first.contains(s)) rest.add(s);
    }
    if (selected.isNotEmpty &&
        !first.contains(selected) &&
        !rest.contains(selected))
      rest.insert(0, selected);

    return SelectField<String>(
      label: label,
      icon: Icons.menu_book_rounded,
      value: selected.isEmpty ? null : selected,
      valueLabel: selected.isEmpty ? null : selected,
      placeholder: 'Выберите предмет',
      sheetTitle: 'Выбор предмета',
      options: [
        for (final s in first)
          MenuOption(
            s,
            s,
            icon: Icons.event_note_rounded,
            section: 'По расписанию',
          ),
        for (final s in rest)
          MenuOption(
            s,
            s,
            icon: Icons.menu_book_outlined,
            section: first.isEmpty ? null : 'Все предметы',
          ),
      ],
      onSelected: onSelect,
      actions: [
        MenuAction(
          icon: Icons.add_rounded,
          label: 'Новый предмет…',
          onTap: () async {
            final v = await promptText(
              context,
              title: 'Новый предмет',
              hint: 'Название',
            );
            if (v == null || v.trim().isEmpty) return;
            store.addExtraSubject(v.trim());
            onSelect(v.trim());
          },
        ),
      ],
    );
  }
}

/// Выбор типа работы нижней шторкой.
class KindPicker extends StatelessWidget {
  const KindPicker({
    super.key,
    required this.kind,
    required this.kinds,
    required this.onChanged,
  });
  final String kind;
  final List<String> kinds;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final list = [...kinds];
    if (kind.isNotEmpty && !list.contains(kind)) list.insert(0, kind);
    return SelectField<String>(
      label: 'Тип работы',
      sheetTitle: 'Тип работы',
      icon: Icons.assignment_rounded,
      value: kind.isEmpty ? '' : kind,
      valueLabel: kind,
      placeholder: 'Не указан',
      options: [
        const MenuOption(
          '',
          'Не указан',
          icon: Icons.remove_circle_outline_rounded,
        ),
        for (final k in list) MenuOption(k, k, icon: Icons.assignment_outlined),
      ],
      onSelected: onChanged,
    );
  }
}

// ───────────────────────── кнопки-«квадраты» ─────────────────────────

/// Номер пары или отметки: выбранная плитка принимает форму cookie9.
class ChoiceSquare extends StatelessWidget {
  const ChoiceSquare({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    required this.tone,
    required this.accent,
    this.size = 52,
    this.marked = false,
    this.semantics,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Tone tone;
  final Color accent;
  final double size;
  final bool marked;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final selectedInk = (accent == cs.primary
        ? cs.onPrimary
        : onColorFor(accent));
    final extent = size
        .clamp(JournalLayout.touchTarget, double.infinity)
        .toDouble();
    return Semantics(
      button: true,
      selected: selected,
      label: semantics ?? label,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          MotionValue(
            target: selected ? 1 : 0,
            speed: MotionSpeed.fast,
            builder: (context, amount, _) {
              // Круг соединяет две разные семьи контуров. В точке
              // склейки обе касательные нулевые, цифра остаётся на месте.
              final t = amount.clamp(0.0, 1.0);
              double ease(double x) => x * x * (3 - 2 * x);
              final fill = Color.lerp(tone.bg, accent, t)!;
              final ink = t == 0
                  ? tone.fg
                  : t == 1
                  ? selectedInk
                  : onColorFor(fill);
              return PressScale.contour(
                builder: (context, pressure, child) {
                  final contour = t < .32
                      ? RoundedRectangleBorder(
                          borderRadius: contactCorners(
                            BorderRadius.circular(
                              JournalLayout.shapeL +
                                  (extent / 2 - JournalLayout.shapeL) *
                                      ease(t / .32),
                            ),
                            pressure * (1 - ease(t / .32)),
                          ),
                        )
                      : ShapeBorder.lerp(
                          MaterialShapeBorder(shape: MaterialShapes.circle),
                          expressiveShape(JournalShape.cookie),
                          ease((t - .32) / .68) *
                              (1 - .55 * pressure.clamp(0.0, 1.0)),
                        )!;
                  // The stamp presses into the page and flares sideways.
                  // Selection and the finger exchange weight, never two
                  // transforms on top of the number.
                  final transfer = 4 * t * (1 - t);
                  final load = pressure + .68 * transfer * (1 - pressure);
                  final shape = load == 0 ? contour : _Stamp(contour, load);
                  return Material(
                    animationDuration: Duration.zero,
                    color: fill,
                    shape: shape,
                    child: InkWell(
                      customBorder: shape,
                      onTap: () {
                        Haptics.selection();
                        onTap();
                      },
                      child: child,
                    ),
                  );
                },
                child: SizedBox.square(
                  dimension: extent,
                  child: Center(
                    child: Padding(
                      padding: const JournalInsets.all(8),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ExcludeSemantics(
                          child: Text(
                            label,
                            style: context.tt.titleLarge?.copyWith(color: ink),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
          if (marked)
            Positioned(
              top: 0,
              right: 0,
              child: IgnorePointer(
                child: Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: absenceAccent(context, excused: false),
                    shape: BoxShape.circle,
                    border: Border.all(color: cs.surfaceContainerLow, width: 2),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Only transform ink. Even the widest key stays within half of the 8 dp
/// gutter. The text, focus node and coordinate system of the tap stay put.
class _Stamp extends ShapeBorder {
  const _Stamp(this.outline, this.load);
  final ShapeBorder outline;
  final double load;

  @override
  EdgeInsetsGeometry get dimensions => outline.dimensions;

  @override
  ShapeBorder scale(double t) => _Stamp(outline.scale(t), load);

  Path _press(Path path, Rect rect, TextDirection? direction) {
    final t = load.clamp(-.25, 1.15);
    final matrix = Matrix4.identity()
      ..setEntry(0, 0, 1 + .055 * t)
      ..setEntry(1, 1, 1 - .185 * t)
      ..setEntry(0, 1, (direction == TextDirection.rtl ? -.04 : .04) * t);
    return path
        .shift(-rect.center)
        .transform(matrix.storage)
        .shift(rect.center + Offset(0, 1.75 * t));
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _press(
    outline.getOuterPath(rect, textDirection: textDirection),
    rect,
    textDirection,
  );

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) => _press(
    outline.getInnerPath(rect, textDirection: textDirection),
    rect,
    textDirection,
  );

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {}
}

/// Клавиатура 1–10: отдельный тон для каждого числа, выбор отмечен формой.
class GradePad extends StatelessWidget {
  const GradePad({super.key, required this.value, required this.onChanged});
  final int? value;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      const gap = 8.0;
      final columns =
          ((box.maxWidth + gap) ~/ (JournalLayout.touchTarget + gap)).clamp(
            1,
            5,
          );
      final size = ((box.maxWidth - gap * (columns - 1)) / columns)
          .clamp(JournalLayout.touchTarget, 68.0)
          .toDouble();
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (var v = 1; v <= 10; v++)
            ChoiceSquare(
              label: '$v',
              semantics: 'Отметка $v',
              size: size,
              selected: value == v,
              tone: gradeTone(context, v),
              accent: gradeAccent(context, v),
              onTap: () => onChanged(v),
            ),
        ],
      );
    },
  );
}

// ───────────────────────── причина пропуска ─────────────────────────

/// В обеих колонках за высоту отвечает самый длинный текст.
class ExcuseChoices extends StatelessWidget {
  const ExcuseChoices({
    super.key,
    required this.onChoice,
    this.selected,
    this.enabled = true,
  });
  final ValueChanged<bool> onChoice;
  final bool? selected;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    Widget tile(bool excused, double width, {bool compact = false}) =>
        ExcuseTile(
          excused: excused,
          selected: selected == excused,
          enabled: enabled,
          compact: compact,
          layoutWidth: width,
          emphasis: selected == null || selected == excused,
          onTap: () => onChoice(excused),
        );
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        // Keep the paired actions aligned at the usual phone text size,
        // and give each action the full width at large accessibility sizes.
        if (box.maxWidth < scaler.scale(272)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              tile(false, box.maxWidth, compact: true),
              const SizedBox(height: 8),
              tile(true, box.maxWidth, compact: true),
            ],
          );
        }
        final cellWidth = (box.maxWidth - 8) / 2;
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tile(false, cellWidth)),
              const SizedBox(width: 8),
              Expanded(child: tile(true, cellWidth)),
            ],
          ),
        );
      },
    );
  }
}

/// Большая плитка «без уважительной» / «по уважительной».
/// В быстрой шторке нажатие сразу сохраняет; в форме правки плитка показывает выбранное состояние.
class ExcuseTile extends StatelessWidget {
  const ExcuseTile({
    super.key,
    required this.excused,
    required this.onTap,
    this.selected = false,
    this.enabled = true,
    this.emphasis = true,
    this.compact = false,
    this.layoutWidth,
  });
  final bool excused;
  final VoidCallback onTap;
  final bool selected;
  final bool enabled;
  final bool emphasis;
  final bool compact;
  final double? layoutWidth;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final accent = absenceTone(context, excused: excused);
    final tone = emphasis ? accent : neutralTone(context);
    final title = excused ? 'По уважительной' : 'Без уважительной';
    final sub = excused ? 'Справка, болезнь' : 'Обычный пропуск';
    final reasonIcon = CookieIcon(
      icon: excused ? Icons.verified_user_outlined : Icons.event_busy_rounded,
      bg: emphasis ? accent.fg : cs.surfaceContainerLow,
      fg: emphasis ? accent.bg : cs.onSurfaceVariant,
      size: compact ? 40 : 44,
    );
    final mark = SelectionMark(selected: selected, color: tone.fg, size: 22);
    final titleStyle = context.tt.titleSmall?.copyWith(
      color: tone.fg,
      fontWeight: JournalType.heading,
    );
    final bodyStyle = context.tt.bodySmall?.copyWith(color: tone.fg);
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    double longestWord(String label, TextStyle? style) {
      final fullStyle = DefaultTextStyle.of(context).style.merge(style);
      var max = 0.0;
      for (final word in RegExp(r'[^\s]+').allMatches(label)) {
        painter
          ..text = TextSpan(text: word[0], style: fullStyle)
          ..layout();
        if (painter.width > max) max = painter.width;
      }
      return max.ceilToDouble() + 1;
    }

    final titleWidth = longestWord(title, titleStyle);
    final subWidth = longestWord(sub, bodyStyle);
    painter.dispose();
    final available = (layoutWidth ?? double.infinity) - 24;
    // Reserve the mark before selection so neither line wraps on tap.
    final inlineWidth = available - 50 - 28;
    final inline =
        compact && inlineWidth >= titleWidth && inlineWidth >= subWidth;
    final labelWidth = inline ? inlineWidth : available;
    Widget intactLabel(String label, TextStyle? style, double wordWidth) {
      final text = Text(label, style: style);
      if (labelWidth >= wordWidth) return text;
      // If even one natural word exceeds the available width, scale only
      // that label just enough to keep it whole; do not lower system text scale.
      return FittedBox(
        alignment: AlignmentDirectional.centerStart,
        fit: BoxFit.scaleDown,
        child: SizedBox(width: wordWidth, child: text),
      );
    }

    final labels = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        intactLabel(title, titleStyle, titleWidth),
        const SizedBox(height: 2),
        intactLabel(sub, bodyStyle, subWidth),
      ],
    );
    final Widget content = inline
        ? Row(
            children: [
              reasonIcon,
              const SizedBox(width: 10),
              Expanded(child: labels),
              const SizedBox(width: 6),
              mark,
            ],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [reasonIcon, mark],
              ),
              const SizedBox(height: 8),
              labels,
            ],
          );
    return Semantics(
      button: true,
      selected: selected,
      enabled: enabled,
      child: AnimatedOpacity(
        opacity: enabled ? 1 : 0.4,
        duration: context.motion(Motion.short),
        child: PressScale.contour(
          enabled: enabled,
          builder: (context, pressure, child) => Material(
            animationDuration: Duration.zero,
            color: tone.bg,
            borderRadius: ContactInk.corners(
              context,
              BorderRadius.circular(JournalLayout.cardRadius),
              pressure,
            ),
            clipBehavior: Clip.antiAlias,
            child: child,
          ),
          child: InkWell(
            onTap: enabled
                ? () {
                    Haptics.selection();
                    onTap();
                  }
                : null,
            child: Padding(
              padding: const JournalInsets.all(12),
              child: content,
            ),
          ),
        ),
      ),
    );
  }
}
