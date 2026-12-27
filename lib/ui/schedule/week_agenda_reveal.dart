import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';

import '../kit/animation/physical_motion.dart';
import '../kit/animation/tab_switcher.dart';

/// The same aperture unfolds a day's agenda and a lesson's detail panel.
/// The header stays anchored. Text is progressively uncovered without
/// bouncing a long list or keeping a second, outgoing tree alive.
class WeekAgendaReveal extends StatelessWidget {
  const WeekAgendaReveal({
    super.key,
    required this.expanded,
    required this.child,
    this.surface,
    this.header,
    this.headerBuilder,
    this.surfaceBuilder,
  }) : assert((header == null) == (headerBuilder == null));

  final bool expanded;
  final Widget child;
  final Color? surface;

  /// Optional heading shares the actual folding phase with the details.
  /// Its static contents do not rebuild as the outline and height move.
  final Widget? header;
  final ValueWidgetBuilder<double>? headerBuilder;
  final ValueWidgetBuilder<double>? surfaceBuilder;

  @override
  Widget build(BuildContext context) => MotionValue(
    target: expanded ? 1 : 0,
    enabled:
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true),
    speed: MotionSpeed.slow,
    // This is a material aperture, not a disappearing label. A long agenda
    // still has readable travel at 66 ms. Keep safe momentum on re-grab
    // without letting the layout move outside its exact end stops.
    bounds: (0.0, 1.0),
    child: child,
    builder: (context, phase, content) {
      final t = phase.clamp(0.0, 1.0);
      final details = _aperture(t, content!);
      final panel = headerBuilder == null
          ? details
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [headerBuilder!(context, t, header), details],
            );
      return surfaceBuilder?.call(context, t, panel) ?? panel;
    },
  );

  Widget _aperture(double t, Widget content) {
    if (!expanded && t == 0) return const SizedBox.shrink();
    final accessible = expanded && t == 1;
    final rest = 1 - t;
    final aperture = ClipRect(
      child: Align(
        alignment: Alignment.topCenter,
        heightFactor: t,
        child: Transform.translate(
          offset: Offset(0, -3 * rest * rest - 12 * rest * t * (1 + 2 * t)),
          child: Opacity(
            opacity: header == null ? 1 - rest * rest : t * t * (3 - 2 * t),
            child: ExcludeSemantics(
              excluding: !accessible,
              child: ExcludeFocus(
                excluding: !accessible,
                child: IgnorePointer(
                  // Tap immediately on the part actually uncovered by the
                  // aperture. Its RenderBox excludes the clipped-off area.
                  // Keyboard and semantics wait for a stable destination.
                  ignoring: !expanded || t == 0,
                  child: TickerMode(enabled: accessible, child: content),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return surface == null
        ? aperture
        : Material(
            type: MaterialType.transparency,
            // The parent already supplies this same surface while open.
            // Both directions use the same backing sheet, including the
            // exact reversal frame. Avoid a double fill at the resting edge.
            child: Ink(color: t == 1 ? null : surface, child: aperture),
          );
  }
}

/// The chevron briefly narrows at its turning point. Only the affordance
/// yields; the surrounding number, reading baseline and touch target do not.
class ScheduleDisclosureTurn extends StatelessWidget {
  const ScheduleDisclosureTurn({
    super.key,
    required this.phase,
    required this.child,
  });
  final double phase;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = phase.clamp(0.0, 1.0);
    final flex = MotionPolicy.levelOf(context) == 0 ? 4 * t * (1 - t) : 0.0;
    final strain = flex * flex;
    return Transform.scale(
      scaleX: 1 + .24 * strain,
      scaleY: 1 - .27 * strain,
      child: Transform.rotate(angle: math.pi * phase, child: child),
    );
  }
}
