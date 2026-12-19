part of 'home_page.dart';

enum _HomeFocus {
  tasks('Задания', ValueKey('home-focus-tasks')),
  schedule('Расписание', ValueKey('home-focus-schedule'));

  const _HomeFocus(this.label, this.controlKey);
  final String label;
  final ValueKey<String> controlKey;

  bool includes(String block) => switch (this) {
    tasks => kHomeTaskBlocks.contains(block),
    schedule => kHomeScheduleBlocks.contains(block),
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
        const inset = JournalLayout.space1;
        final vertical = (box.maxWidth - 2 * inset) / scale < 188;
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
        final options = vertical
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
        return DecoratedBox(
          decoration: BoxDecoration(
            color: context.cs.surfaceContainerLow,
            border: Border.all(color: context.cs.outlineVariant),
            borderRadius: BorderRadius.circular(JournalLayout.shapeXl),
          ),
          child: Padding(
            padding: const JournalInsets.all(inset),
            child: options,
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

    final bg = selected ? cs.primary : cs.surfaceContainerHigh;
    final fg = selected ? cs.onPrimary : cs.onSurface;

    return Semantics(
      key: focus.controlKey,
      container: true,
      button: true,
      enabled: true,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      label: 'Режим главной: ${focus.label}',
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
        child: ExcludeSemantics(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 56),
            child: Padding(
              padding: const JournalInsets.symmetric(
                horizontal: JournalLayout.space4,
                vertical: JournalLayout.space2,
              ),
              child: Center(
                child: Text(
                  focus.label,
                  textAlign: TextAlign.center,
                  style: context.tt.titleMedium?.copyWith(
                    color: fg,
                    fontWeight: JournalType.emphasis,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
