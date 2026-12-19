part of 'home_page.dart';

enum _HomeFocus {
  tasks('Задания', Icons.task_alt_rounded, ValueKey('home-focus-tasks')),
  schedule(
    'Расписание',
    Icons.calendar_month_rounded,
    ValueKey('home-focus-schedule'),
  );

  const _HomeFocus(this.label, this.icon, this.controlKey);
  final String label;
  final IconData icon;
  final ValueKey<String> controlKey;

  bool includes(String block) => switch (this) {
    tasks => block == kBlockTasks || block == kBlockRecent,
    schedule => block == kBlockTomorrow || block == kBlockWeek,
  };
}

class _HomeFocusSelector extends StatelessWidget {
  const _HomeFocusSelector({required this.value, required this.onChanged});

  final _HomeFocus value;
  final ValueChanged<_HomeFocus> onChanged;

  @override
  Widget build(BuildContext context) => FocusTraversalGroup(
    child: LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final vertical = box.maxWidth / scale < 188;
        Widget option(_HomeFocus focus, {required bool first}) =>
            _HomeFocusOption(
              focus: focus,
              selected: focus == value,
              first: first,
              vertical: vertical,
              onTap: () {
                if (focus == value) return;
                Haptics.selection();
                onChanged(focus);
              },
            );
        final start = option(_HomeFocus.tasks, first: true);
        final end = option(_HomeFocus.schedule, first: false);
        return vertical
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  start,
                  const SizedBox(height: JournalLayout.groupGap),
                  end,
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: start),
                    const SizedBox(width: JournalLayout.groupGap),
                    Expanded(child: end),
                  ],
                ),
              );
      },
    ),
  );
}

class _HomeFocusOption extends StatelessWidget {
  const _HomeFocusOption({
    required this.focus,
    required this.selected,
    required this.first,
    required this.vertical,
    required this.onTap,
  });

  final _HomeFocus focus;
  final bool selected;
  final bool first;
  final bool vertical;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    const outer = Radius.circular(JournalLayout.shapeXl);
    const inner = Radius.circular(JournalLayout.joinedRadius);
    final leading = first ? outer : inner;
    final trailing = first ? inner : outer;
    final joined = vertical
        ? BorderRadius.vertical(top: leading, bottom: trailing)
        : BorderRadiusDirectional.only(
            topStart: leading,
            bottomStart: leading,
            topEnd: trailing,
            bottomEnd: trailing,
          ).resolve(Directionality.of(context));

    final bg = selected ? cs.primaryContainer : cs.surfaceContainerHigh;
    final fg = selected ? cs.onPrimaryContainer : cs.onSurface;
    final iconBg = selected ? cs.primary : cs.surfaceContainer;
    final iconFg = selected ? cs.onPrimary : cs.onSurfaceVariant;

    return Semantics(
      key: focus.controlKey,
      button: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: 'Режим главной: ${focus.label}',
      excludeSemantics: true,
      onTap: onTap,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: selected ? 1 : 0),
        duration: context.motion(Motion.shape),
        curve: Motion.standard,
        builder: (context, amount, child) {
          final shape = RoundedRectangleBorder(
            borderRadius: BorderRadius.lerp(
              joined,
              const BorderRadius.all(outer),
              amount,
            )!,
          );
          return Material(
            color: bg,
            shape: shape,
            clipBehavior: Clip.antiAlias,
            child: InkWell(customBorder: shape, onTap: onTap, child: child),
          );
        },
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const JournalInsets.symmetric(horizontal: 8, vertical: 8),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                CookieIcon(icon: focus.icon, size: 36, bg: iconBg, fg: iconFg),
                const SizedBox(width: JournalLayout.space2),
                Flexible(
                  child: Text(
                    focus.label,
                    style: context.tt.labelLarge?.copyWith(
                      color: fg,
                      fontWeight: JournalType.emphasis,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
