import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../app/scope.dart';
import '../kit/animation/reveal.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';
import '../kit/inputs/settings_tiles.dart';
import 'settings_group.dart';
import 'settings_loading.dart';

/// Открывает нижнюю шторку выбора группы (из профиля и меню расписания).
Future<void> openGroupPicker(BuildContext context) {
  final store = StoreScope.of(context);
  final repo = StoreScope.repoOf(context);
  return showGroupSheet(
    context,
    selected: store.settings.group,
    onSelected: (g) {
      store.setGroup(g);
      repo.prefetch(respectSetting: false);
    },
  );
}

/// Шторка выбора группы: поиск, сетка групп с сайта колледжа и ввод номера вручную.
/// На планшете и ПК показывается диалогом по центру.
Future<void> showGroupSheet(
  BuildContext context, {
  required String selected,
  required ValueChanged<String> onSelected,
}) => showAdaptiveSheet<void>(
  context,
  (ctx) => GroupSheet(
    selected: selected,
    onSelected: (g) {
      if (popCurrentJournalOverlay<void>(ctx)) onSelected(g);
    },
  ),
);

class GroupSheet extends StatefulWidget {
  const GroupSheet({super.key, required this.onSelected, this.selected = ''});
  final ValueChanged<String> onSelected;
  final String selected;
  @override
  State<GroupSheet> createState() => _GroupSheetState();
}

class _GroupSheetState extends State<GroupSheet> {
  final TextEditingController _q = TextEditingController();
  List<String> _groups = const [];
  bool _loading = true;
  bool _offline = false;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  @override
  void dispose() {
    _q.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = StoreScope.repoOf(context);
    setState(() => _loading = true);
    final r = await repo.service.listGroups();
    if (!mounted) return;
    setState(() {
      _groups = r.groups;
      _offline = r.offline;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final query = _q.text.trim();
    final filtered = _groups.where((g) => g.contains(query)).toList();
    final manualOk =
        RegExp(r'^\d{3,5}$').hasMatch(query) && !_groups.contains(query);

    final Widget body;
    final String stateKey;
    if (_loading) {
      stateKey = 'loading';
      body = const Padding(
        padding: JournalInsets.symmetric(vertical: 56),
        child: Center(child: SettingsLoading('Загрузка групп')),
      );
    } else if (_offline) {
      stateKey = 'offline';
      body = _Notice(
        icon: Icons.wifi_off_rounded,
        title: 'Нет сети',
        error: true,
        text: 'Нет подключения. Подключитесь к интернету, чтобы увидеть список групп, или введите номер вручную.',
        onRetry: _load,
      );
    } else if (_groups.isEmpty) {
      stateKey = 'empty';
      body = _Notice(
        icon: Icons.error_outline_rounded,
        title: 'Нет списка групп',
        text: 'Не удалось получить список групп с сайта. Введите номер вручную или повторите загрузку.',
        onRetry: _load,
      );
    } else if (filtered.isEmpty) {
      stateKey = 'nomatch';
      body = _Notice(
        icon: Icons.search_rounded,
        title: 'Ничего не найдено',
        text: manualOk
            ? 'Такой группы нет в списке. Можно сохранить её номер вручную.'
            : 'Проверьте номер группы или введите его вручную.',
      );
    } else {
      stateKey = 'grid';
      body = SettingsGroup.controls(
        query.isEmpty
            ? 'Группы на сайте · ${_groups.length}'
            : 'Найдено: ${filtered.length}',
        children: [
          Padding(
            padding: const JournalInsets.all(8),
            child: _GroupGrid(
              groups: filtered,
              selected: widget.selected,
              onTap: widget.onSelected,
            ),
          ),
        ],
      );
    }

    return SheetHeight(
      child: SheetScaffold(
        title: 'Выбор группы',
        leading: SettingsBadge(
          icon: Icons.groups_outlined,
          tone: Tone(cs.primaryContainer, cs.onPrimaryContainer),
        ),
        subtitle: widget.selected.isEmpty
            ? 'Выберите из списка или введите номер'
            : 'Сейчас: ${widget.selected}',
        fill: true,
        adaptiveChrome: true,
        pinned: TextField(
          controller: _q,
          keyboardType: TextInputType.number,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) {
            if (manualOk || _groups.contains(query)) {
              widget.onSelected(query);
            } else if (query.isNotEmpty && filtered.length == 1) {
              widget.onSelected(filtered.single);
            }
          },
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            hintText: 'Номер группы',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    tooltip: 'Очистить',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: () => setState(_q.clear),
                  ),
          ),
        ),
        footer: manualOk
            ? FilledButton(
                onPressed: () {
                  Haptics.selection();
                  widget.onSelected(query);
                },
                child: Text('Использовать группу $query'),
              )
            : null,
        children: [
          Smooth(
            child: KeyedSubtree(key: ValueKey(stateKey), child: body),
          ),
        ],
      ),
    );
  }
}

/// Сетка групп: плитки одинакового размера, число столбцов подстраивается под ширину — ничего не обрезается.
class _GroupGrid extends StatelessWidget {
  const _GroupGrid({
    required this.groups,
    required this.selected,
    required this.onTap,
  });
  final List<String> groups;
  final String selected;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      const gap = 8.0;
      final minWidth = 56 * MediaQuery.textScalerOf(context).scale(1);
      final cols = ((c.maxWidth + gap) / (minWidth + gap)).floor().clamp(2, 8);
      final w = (c.maxWidth - gap * (cols - 1)) / cols;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final g in groups)
            SizedBox(
              key: ValueKey(g),
              width: w,
              child: _GroupTile(
                label: g,
                selected: g == selected,
                onTap: () => onTap(g),
              ),
            ),
        ],
      );
    },
  );
}

class _GroupTile extends StatelessWidget {
  const _GroupTile({
    required this.label,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    // Одинаковая геометрия касания; выбранная капсула компактнее слева.
    final rest =
        (selected
                ? const BorderRadiusDirectional.only(
                    topStart: Radius.circular(17),
                    bottomStart: Radius.circular(17),
                    topEnd: Radius.circular(26),
                    bottomEnd: Radius.circular(26),
                  )
                : BorderRadius.circular(26))
            .resolve(Directionality.of(context));
    void tap() {
      Haptics.selection();
      onTap();
    }

    return Semantics(
      button: true,
      selected: selected,
      label: 'Группа $label',
      onTap: tap,
      excludeSemantics: true,
      child: PressScale.contour(
        builder: (context, pressure, number) {
          final shape = RoundedRectangleBorder(
            borderRadius: ContactInk.corners(context, rest, pressure),
          );
          // One outline owns the surface and its ink; text, focus and hit
          // target stay fixed while the shoulders take the contact.
          return Material(
            animationDuration: Duration.zero,
            color: selected ? cs.primaryContainer : cs.surfaceContainerHigh,
            shape: shape,
            child: InkWell(customBorder: shape, onTap: tap, child: number),
          );
        },
        child: SizedBox(
          height: 52,
          child: Padding(
            padding: const JournalInsets.symmetric(horizontal: 8),
            child: Center(
              child: DefaultTextStyle(
                maxLines: 1,
                style: (context.tt.titleMedium ?? const TextStyle()).copyWith(
                  fontWeight: JournalType.heading,
                  color: selected ? cs.onPrimaryContainer : cs.onSurface,
                ),
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(label)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({
    required this.icon,
    required this.title,
    required this.text,
    this.onRetry,
    this.error = false,
  });
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onRetry;
  final bool error;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final foreground = error ? cs.onErrorContainer : cs.onSurfaceVariant;
    return Padding(
      padding: const JournalInsets.only(top: 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: error ? cs.errorContainer : cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Padding(
          padding: const JournalInsets.all(16),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: foreground),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.tt.titleMedium?.copyWith(
                        color: foreground,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      text,
                      style: context.tt.bodySmall?.copyWith(color: foreground),
                    ),
                    if (onRetry != null) ...[
                      const SizedBox(height: 4),
                      TextButton(
                        onPressed: onRetry,
                        child: const Text('Повторить'),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
