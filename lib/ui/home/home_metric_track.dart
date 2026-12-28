import 'package:material_ui/material_ui.dart';

import '../kit/foundation/journal_theme.dart';
import 'day_metrics.dart';

/// One metric row moves from the hero's footer to the space beneath it.
/// The paint is never cross-faded, clipped or duplicated. Its two endpoint
/// slots reserve only geometry, in the same pass; no post-frame measurements.
class HomeMetricTrack extends StatefulWidget {
  const HomeMetricTrack({
    super.key,
    required this.open,
    required this.bottomInset,
    required this.innerGap,
    required this.inside,
    required this.outside,
    required this.hero,
  });
  final double open, bottomInset, innerGap;
  final DayMetrics? inside, outside;
  final Widget Function(Widget? footer) hero;
  @override
  State<HomeMetricTrack> createState() => _HomeMetricTrackState();
}

class _HomeMetricTrackState extends State<HomeMetricTrack> {
  final _skin = GlobalKey();
  Object? _layoutKey;
  DayMetricReflow? _measured;

  @override
  Widget build(BuildContext context) {
    final inside = widget.inside, outside = widget.outside;
    if (inside == null || outside == null) return widget.hero(null);
    if (MediaQuery.textScalerOf(context).scale(1) <= 1.05) {
      return _track(context, inside, outside, null);
    }
    return LayoutBuilder(
      builder: (context, box) {
        final width = box.maxWidth - 2 * JournalLayout.inset;
        if (!DayMetricReflow.needed(context, width)) {
          return _track(context, inside, outside, null);
        }
        // Measurement is independent of the spring's coordinate. It is
        // repeated only for new content/type/width, never on every frame.
        final key = (
          inside,
          width,
          MediaQuery.textScalerOf(context),
          Theme.of(context).textTheme,
          Directionality.of(context),
          Localizations.maybeLocaleOf(context),
        );
        if (_layoutKey != key) {
          _layoutKey = key;
          _measured = inside.measureReflow(context, width);
        }
        return _track(context, inside, outside, _measured);
      },
    );
  }

  Widget _track(
    BuildContext context,
    DayMetrics inside,
    DayMetrics outside,
    DayMetricReflow? reflow,
  ) {
    final open = widget.open;
    final moving = open > 0 && open < 1;
    final density =
        (inside.compact ? open : 0.0) + (outside.compact ? 1 - open : 0.0);
    final skin = KeyedSubtree(
      key: _skin,
      child: DayMetricDensity(
        amount: density,
        reflow: reflow,
        child: IgnorePointer(
          ignoring: moving,
          child: ExcludeFocus(
            excluding: moving,
            child: ExcludeSemantics(
              excluding: moving,
              child: open == 0 ? outside : inside,
            ),
          ),
        ),
      ),
    );
    final insideSlot = open >= 1
        ? Padding(
            padding: JournalInsets.only(top: widget.innerGap),
            child: skin,
          )
        : open <= 0
        ? null
        : SizedBox(
            height:
                open *
                (widget.innerGap +
                    (reflow?.height ??
                        DayMetrics.rowHeight(context, inside.compact ? 1 : 0))),
          );
    final outerSpace =
        (1 - open) *
        (JournalLayout.space3 +
            (reflow?.height ??
                DayMetrics.rowHeight(context, outside.compact ? 1 : 0)));
    return Stack(
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            widget.hero(insideSlot),
            if (open == 0)
              Padding(
                padding: const JournalInsets.fromLTRB(
                  JournalLayout.inset,
                  JournalLayout.space3,
                  JournalLayout.inset,
                  0,
                ),
                child: skin,
              )
            else if (moving)
              SizedBox(height: outerSpace),
          ],
        ),
        if (moving)
          PositionedDirectional(
            start: JournalLayout.inset,
            end: JournalLayout.inset,
            bottom: open * widget.bottomInset,
            child: skin,
          ),
      ],
    );
  }
}
