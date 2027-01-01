import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';

import '../kit/animation/motion.dart';
import '../kit/sheets/sheet_detents.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/widgets.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/foundation/journal_theme.dart';

/// The action and the target are supplied by SchedulePage at invocation time.
/// The deck itself never mutates the selected day or checks schedule data.
typedef ScheduleDeckOption = (String, IconData, String, VoidCallback);

/// A genuine bottom sheet on all screen sizes. The framework owns dismissal,
/// scrim, keyboard focus and the standard sheet transition.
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
    showDragHandle: false,
    enableDrag: false,
    sheetAnimationStyle:
        source.reduceMotion || MediaQuery.accessibleNavigationOf(source)
        ? AnimationStyle.noAnimation
        : AnimationStyle(
            duration: Motion.deckIn,
            reverseDuration: Motion.deckOut,
            curve: Motion.sheet,
            reverseCurve: Motion.sheet,
          ),
    builder: (context) => JournalDetents(
      child: SafeArea(
        top: false,
        left: false,
        right: false,
        child: _ScheduleActionDeck(options: options, date: date),
      ),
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
                _group(context, today, depth: 2),
                const SizedBox(height: JournalLayout.groupSeparation),
              ],
              _group(context, daily, depth: 4, heading: 'Записи дня'),
              const SizedBox(height: JournalLayout.groupSeparation),
              _group(context, data, depth: 6, heading: 'Вид и данные'),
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

  Widget _group(
    BuildContext context,
    List<int> indices, {
    required double depth,
    String? heading,
  }) {
    final rows = [
      for (final (i, index) in indices.indexed)
        (index, segmentRadius(i, indices.length), _action(context, index)),
    ];
    final fill = journalGroupRow(context.cs);
    return _DeckFollow(
      depth: depth,
      builder: (context, flex, title) => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null) title,
          for (final (i, row) in rows.indexed) ...[
            if (i > 0) const SizedBox(height: JournalLayout.groupGap),
            Transform.translate(
              offset: Offset(
                (Directionality.of(context) == TextDirection.ltr ? 1 : -1) *
                    flex *
                    (i.isEven ? -7 : 7),
                0,
              ),
              child: ContactSurface(
                surfaceKey: ValueKey('schedule-action-row-${row.$1}'),
                radius: BorderRadius.lerp(
                  row.$2,
                  BorderRadiusDirectional.horizontal(
                    start: Radius.elliptical(i.isEven ? 40 : 14, 24),
                    end: Radius.elliptical(i.isEven ? 14 : 40, 24),
                  ).resolve(Directionality.of(context)),
                  flex,
                )!,
                color: fill,
                child: row.$3,
              ),
            ),
          ],
        ],
      ),
      child: heading == null
          ? null
          : JournalGroupHeading(
              child: Text(
                heading,
                style: context.tt.labelLarge?.copyWith(
                  color: context.cs.primary,
                  fontWeight: JournalType.emphasis,
                ),
              ),
            ),
    );
  }

  Widget _action(BuildContext context, int index) {
    final (label, glyph, _, _) = options[index];
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: InkWell(
          onTap: () => _dismiss(context, index),
          child: JournalRow(
            leading: ExcludeSemantics(
              child: SettingsBadge(icon: glyph, size: 36),
            ),
            title: label,
            padding: const JournalInsets.symmetric(horizontal: 14, vertical: 8),
          ),
        ),
      ),
    );
  }
}

/// One listener per connected group, not a row-by-row animation cascade.
/// Ink, focus, scroll and reading order keep their identity on every frame.
class _DeckFollow extends StatelessWidget {
  const _DeckFollow({required this.depth, required this.builder, this.child});
  final double depth;
  final ValueWidgetBuilder<double> builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final animation = ModalRoute.of(context)?.animation;
    final follow = !context.reduceMotion && MotionPolicy.levelOf(context) == 0;
    Widget sample(BuildContext context, Widget? title) {
      final t = follow ? animation?.value.clamp(0.0, 1.0) ?? 1.0 : 1.0;
      final arch = 4 * t * (1 - t);
      final flex = arch * arch;
      return Transform.translate(
        offset: Offset(0, depth * 2.25 * flex),
        child: builder(context, flex, title),
      );
    }

    // Keep an identical wrapper tree while reduced motion toggles. A stopped
    // animation doesn't subscribe to the route, but retains all focused rows.
    return AnimatedBuilder(
      animation: follow && animation != null
          ? animation
          : kAlwaysCompleteAnimation,
      builder: sample,
      child: child,
    );
  }
}
