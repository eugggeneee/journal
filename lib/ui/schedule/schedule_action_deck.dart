import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';

import '../kit/animation/motion.dart';
import '../kit/components/widgets.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/foundation/journal_theme.dart';

/// The action and the target are supplied by SchedulePage at invocation time.
/// The deck itself never mutates the selected day or checks schedule data.
typedef ScheduleDeckOption = (String, IconData, String, VoidCallback);

/// A genuine bottom sheet on all screen sizes. The framework owns dismissal,
/// scrim, drag physics, keyboard focus and the standard sheet transition.
ModalBottomSheetRoute<int> scheduleActionDeckRoute(
  BuildContext source,
  List<ScheduleDeckOption> options, {
  required DateTime date,
}) {
  final navigator = Navigator.of(source, rootNavigator: true);
  return ModalBottomSheetRoute<int>(
    capturedThemes: InheritedTheme.capture(from: source, to: navigator.context),
    barrierLabel: MaterialLocalizations.of(source).modalBarrierDismissLabel,
    modalBarrierColor: source.cs.scrim.withValues(alpha: .32),
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 640),
    // AppTheme's opaque modalBackgroundColor is surfaceContainerLow.
    // Read it from the live route theme, not a snapshot of the opening day.
    elevation: 0,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
    ),
    clipBehavior: Clip.antiAlias,
    showDragHandle: true,
    sheetAnimationStyle:
        source.reduceMotion || MediaQuery.accessibleNavigationOf(source)
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: Motion.ms(354),
            reverseDuration: Motion.ms(214),
            curve: Motion.sheet,
            reverseCurve: Motion.sheet,
          ),
    builder: (context) => SafeArea(
      top: false,
      left: false,
      right: false,
      child: _ScheduleActionDeck(options: options, date: date),
    ),
  );
}

class _ScheduleActionDeck extends StatelessWidget {
  const _ScheduleActionDeck({required this.options, required this.date});
  final List<ScheduleDeckOption> options;
  final DateTime date;

  @override
  Widget build(BuildContext context) {
    final today = _indices('Переход');
    final daily = _indices('Записи дня');
    final data = _indices('Вид и данные');
    return SizedBox(
      key: const ValueKey('schedule-action-deck'),
      width: double.infinity,
      child: SingleChildScrollView(
        padding: const JournalInsets.fromLTRB(16, 0, 16, 12),
        child: FocusTraversalGroup(
          policy: WidgetOrderTraversalPolicy(),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context),
              if (today.isNotEmpty) ...[
                _DeckFollow(depth: 2, child: _group(context, today)),
                const SizedBox(height: JournalLayout.groupSeparation),
              ],
              _DeckFollow(
                depth: 4,
                child: _group(context, daily, heading: 'Записи дня'),
              ),
              const SizedBox(height: JournalLayout.groupSeparation),
              _DeckFollow(
                depth: 6,
                child: _group(context, data, heading: 'Вид и данные'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<int> _indices(String group) => [
    for (var i = 0; i < options.length; i++)
      if (options[i].$3 == group) i,
  ];

  void _dismiss(BuildContext context, [int? result]) {
    // The animation may keep this old tree mounted after pop. A second
    // action must not accidentally pop the underlying SchedulePage.
    if (!context.mounted || ModalRoute.of(context)?.isCurrent != true) return;
    Navigator.of(context).pop(result);
  }

  Widget _header(BuildContext context) {
    final cs = context.cs;
    final dateText = date.year == studyDay().year
        ? longDate(date)
        : '${longDate(date)} · ${date.year}';
    return Padding(
      padding: const JournalInsets.fromLTRB(4, 0, 0, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Semantics(
                  header: true,
                  child: Text(
                    'Быстрые действия',
                    style: context.tt.titleLarge?.copyWith(
                      fontWeight: JournalType.emphasis,
                      color: cs.onSurface,
                    ),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  dateText,
                  key: const ValueKey('schedule-action-deck-date'),
                  style: context.tt.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
            onPressed: () => _dismiss(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }

  Widget _group(BuildContext context, List<int> indices, {String? heading}) =>
      Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading != null)
            JournalGroupHeading(
              child: Text(
                heading,
                style: context.tt.labelLarge?.copyWith(
                  color: context.cs.primary,
                  fontWeight: JournalType.emphasis,
                ),
              ),
            ),
          for (var i = 0; i < indices.length; i++) ...[
            if (i > 0) const SizedBox(height: JournalLayout.groupGap),
            _action(context, indices[i], segmentRadius(i, indices.length)),
          ],
        ],
      );

  Widget _action(BuildContext context, int index, BorderRadius radius) {
    final (label, glyph, _, _) = options[index];
    return Material(
      key: ValueKey('schedule-action-row-$index'),
      borderRadius: radius,
      color: journalGroupRow(context.cs),
      clipBehavior: Clip.antiAlias,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          child: InkWell(
            onTap: () => _dismiss(context, index),
            child: JournalRow(
              leading: ExcludeSemantics(
                child: SettingsBadge(icon: glyph, size: 36),
              ),
              title: label,
              padding: const JournalInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The sheet is one object. Connected rows follow its actual route/drag
/// phase as three surfaces, with zero offset and zero slope at both ends.
/// No per-row ticker, eased drag, extra transparency or delayed hit target.
class _DeckFollow extends StatelessWidget {
  const _DeckFollow({required this.depth, required this.child});
  final double depth;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation = ModalRoute.of(context)?.animation;
    if (animation == null ||
        context.reduceMotion ||
        MediaQuery.accessibleNavigationOf(context) ||
        Motion.level != 0) {
      return child;
    }
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, group) {
        final t = animation.value.clamp(0.0, 1.0);
        final flex = 4 * t * (1 - t);
        return Transform.translate(
          offset: Offset(0, depth * flex * flex),
          child: group,
        );
      },
    );
  }
}
