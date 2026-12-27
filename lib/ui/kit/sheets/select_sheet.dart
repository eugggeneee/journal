import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/physical_motion.dart';
import '../animation/reveal.dart';
import '../animation/selection_mark.dart';
import '../foundation/journal_theme.dart';
import 'sheet.dart';

/// Пункт списка выбора. [section] — подпись группы (появляется, когда меняется от пункта к пункту).
class MenuOption<T> {
  const MenuOption(this.value, this.label, {this.icon, this.section});
  final T value;
  final String label;
  final IconData? icon;
  final String? section;
}

/// Действие в конце списка (например, «Новый предмет…»).
class MenuAction {
  const MenuAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final VoidCallback onTap;
}

/// Крупная строка выбора Material 3: выбранная подсвечивается и получает галочку.
/// Длинный текст переносится, а не обрезается.
class OptionTile extends StatelessWidget {
  const OptionTile({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
    this.card = true,
    this.first = true,
    this.last = true,
    this.isAction = false,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  /// Невыбранная строка с лёгкой заливкой (для списков внутри форм).
  final bool card;

  /// Края относятся к видимой группе, в том числе после фильтрации.
  final bool first, last;
  final bool isAction;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurface;
    final top = first
        ? JournalLayout.groupRowRadius
        : JournalLayout.joinedRadius;
    final bottom = last
        ? JournalLayout.groupRowRadius
        : JournalLayout.joinedRadius;
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    return Padding(
      padding: JournalInsets.only(bottom: last ? 0 : JournalLayout.groupGap),
      child: Semantics(
        button: true,
        selected: isAction ? null : selected,
        inMutuallyExclusiveGroup: !isAction,
        child: MotionValue(
          target: selected ? 1 : 0,
          speed: MotionSpeed.standard,
          builder: (context, amount, content) {
            // The outside of a joined group stays put. Its two inside corners
            // roll into the pill at slightly different rates, on a single
            // reversible spring. Content and the touch target stay still.
            final t = amount.clamp(0.0, 1.0);
            final split = 1.48 * t * t * (1 - t) * (1 - t);
            double corner(double start, double phase) =>
                (start + (JournalLayout.shapeXl - start) * phase).clamp(
                  0.0,
                  double.infinity,
                );
            return PressScale.contour(
              builder: (context, pressure, body) => Material(
                animationDuration: Duration.zero,
                color: card
                    ? Color.lerp(
                        cs.surfaceContainerHigh,
                        cs.primaryContainer,
                        t,
                      )
                    : t == 0
                    ? const Color(0x00000000)
                    : cs.primaryContainer.withValues(
                        alpha: cs.primaryContainer.a * t,
                      ),
                borderRadius: ContactInk.corners(
                  context,
                  BorderRadius.vertical(
                    top: Radius.circular(corner(top, amount + split)),
                    bottom: Radius.circular(corner(bottom, amount - split)),
                  ),
                  pressure,
                ),
                clipBehavior: Clip.antiAlias,
                child: body,
              ),
              child: content!,
            );
          },
          child: InkWell(
            onTap: () {
              Haptics.selection();
              onTap();
            },
            child: ConstrainedBox(
              constraints: const BoxConstraints(
                minHeight: JournalLayout.touchTarget + 8,
              ),
              child: LayoutBuilder(
                builder: (context, box) {
                  final compact = box.maxWidth / scale < 180;
                  final labelWidget = Text(
                    label,
                    style: context.tt.titleMedium?.copyWith(color: fg),
                  );
                  final glyph = icon == null
                      ? null
                      : Icon(
                          icon,
                          size: 22,
                          color: selected ? fg : cs.onSurfaceVariant,
                        );
                  final mark = SelectionMark(
                    selected: selected,
                    color: cs.onPrimaryContainer,
                  );
                  // При крупном тексте обе пиктограммы занимают одну строку,
                  // а название не зажимается между ними в узкую колонку.
                  final stacked = compact && glyph != null && scale > 1.4;
                  return Padding(
                    padding: JournalInsets.symmetric(
                      horizontal: compact ? 16 : 20,
                      vertical: 12,
                    ),
                    child: stacked
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [glyph, if (!isAction) mark],
                              ),
                              const SizedBox(height: 8),
                              labelWidget,
                            ],
                          )
                        : Row(
                            children: [
                              if (glyph != null) ...[
                                glyph,
                                SizedBox(width: compact ? 8 : 12),
                              ],
                              Expanded(child: labelWidget),
                              if (!isAction) ...[
                                const SizedBox(width: 8),
                                mark,
                              ],
                            ],
                          ),
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Список вариантов в форме: каждый вариант — своя строка во всю ширину (подходит для 2–4 вариантов).
class ChoiceList<T> extends StatelessWidget {
  const ChoiceList({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });
  final List<MenuOption<T>> options;
  final T? value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final (index, o) in options.indexed)
        OptionTile(
          first: index == 0,
          last: index == options.length - 1,
          label: o.label,
          icon: o.icon,
          card: true,
          selected: value != null && o.value == value,
          onTap: () => onChanged(o.value),
        ),
    ],
  );
}

/// Нижняя шторка выбора: нажали на поле — снизу открылся список со всеми вариантами.
/// Если вариантов много, сверху появляется поиск. На планшете и ПК показывается диалогом.
Future<void> showSelectSheet<T>(
  BuildContext context, {
  required String title,
  required List<MenuOption<T>> options,
  required ValueChanged<T> onSelected,
  T? value,
  String? subtitle,
  List<MenuAction> actions = const [],
  MenuAction? footerAction,
  Widget? leading,
  bool adaptiveChrome = false,
}) => showAdaptiveSheet<void>(
  context,
  (ctx) => _SelectSheet<T>(
    title: title,
    subtitle: subtitle,
    options: options,
    value: value,
    actions: actions,
    footerAction: footerAction,
    leading: leading,
    adaptiveChrome: adaptiveChrome,
    onSelected: (v) {
      if (popCurrentJournalOverlay<void>(ctx)) onSelected(v);
    },
    onAction: (a) {
      if (popCurrentJournalOverlay<void>(ctx)) a.onTap();
    },
  ),
);

class _SelectSheet<T> extends StatefulWidget {
  const _SelectSheet({
    required this.title,
    required this.subtitle,
    required this.options,
    required this.value,
    required this.actions,
    this.footerAction,
    this.leading,
    required this.adaptiveChrome,
    required this.onSelected,
    required this.onAction,
  });
  final String title;
  final String? subtitle;
  final List<MenuOption<T>> options;
  final T? value;
  final List<MenuAction> actions;
  final MenuAction? footerAction;
  final Widget? leading;
  final bool adaptiveChrome;
  final ValueChanged<T> onSelected;
  final ValueChanged<MenuAction> onAction;

  @override
  State<_SelectSheet<T>> createState() => _SelectSheetState<T>();
}

class _SelectSheetState<T> extends State<_SelectSheet<T>> {
  static const _searchFrom = 8;
  final TextEditingController _q = TextEditingController();

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final searchable = widget.options.length > _searchFrom;
    String normalized(String text) =>
        text.trim().toLowerCase().replaceAll('ё', 'е');
    final query = normalized(_q.text);
    // Key by the option's position before filtering, even for equal labels
    // or values: a different result must not inherit another row's spring.
    final visible = [
      for (final (sourceIndex, option) in widget.options.indexed)
        if (query.isEmpty ||
            normalized([?option.section, option.label].join(' '))
                .contains(query))
          (sourceIndex, option),
    ];

    final children = <Widget>[];
    String? lastSection;
    for (final (index, (sourceIndex, o)) in visible.indexed) {
      if (o.section != null && o.section != lastSection) {
        children.add(
          Padding(
            padding: JournalInsets.fromLTRB(8, children.isEmpty ? 4 : 16, 8, 6),
            child: Semantics(
              header: true,
              child: Text(
                o.section!,
                style: context.tt.labelLarge?.copyWith(
                  color: cs.primary,
                  fontWeight: JournalType.emphasis,
                ),
              ),
            ),
          ),
        );
      }
      lastSection = o.section;
      children.add(
        OptionTile(
          key: ValueKey(sourceIndex),
          first: index == 0 || visible[index - 1].$2.section != o.section,
          last:
              index == visible.length - 1 ||
              visible[index + 1].$2.section != o.section,
          label: o.label,
          icon: o.icon,
          selected: widget.value != null && o.value == widget.value,
          onTap: () => widget.onSelected(o.value),
        ),
      );
    }
    if (visible.isEmpty) {
      children.add(
        Padding(
          padding: const JournalInsets.symmetric(vertical: 28),
          child: Center(
            child: Text(
              'Ничего не найдено',
              style: context.tt.bodyMedium?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
        ),
      );
    }
    if (widget.actions.isNotEmpty) {
      children.add(
        Padding(
          padding: const JournalInsets.symmetric(horizontal: 8, vertical: 8),
          child: Divider(height: 1, color: cs.outlineVariant),
        ),
      );
      for (final (index, a) in widget.actions.indexed) {
        children.add(
          OptionTile(
            first: index == 0,
            last: index == widget.actions.length - 1,
            isAction: true,
            label: a.label,
            icon: a.icon,
            selected: false,
            onTap: () => widget.onAction(a),
          ),
        );
      }
    }

    final footerAction = widget.footerAction;
    final fill = searchable || footerAction != null;
    final sheet = SheetScaffold(
      title: widget.title,
      subtitle: widget.subtitle,
      leading: widget.leading,
      adaptiveChrome: widget.adaptiveChrome || searchable,
      fill: fill,
      footer: footerAction == null
          ? null
          : SizedBox(
              width: double.infinity,
              child: FilledButton.tonalIcon(
                icon: Icon(footerAction.icon),
                label: Text(footerAction.label),
                onPressed: () {
                  Haptics.selection();
                  widget.onAction(footerAction);
                },
              ),
            ),
      pinned: searchable
          ? TextField(
              controller: _q,
              onChanged: (_) => setState(() {}),
              textInputAction: TextInputAction.search,
              onSubmitted: (_) {
                if (visible.length == 1)
                  widget.onSelected(visible.single.$2.value);
              },
              decoration: InputDecoration(
                hintText: 'Поиск',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: _q.text.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Очистить',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () => setState(_q.clear),
                      ),
              ),
            )
          : null,
      children: children,
    );
    return fill ? SheetHeight(child: sheet) : sheet;
  }
}
