import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';
import 'schedule_date_heading.dart';

typedef ScheduleStateAction = ({IconData icon, String label, VoidCallback run});

/// The status uses the app's own background and fills its fixed viewport.
/// The illustration consumes only the space remaining after date, copy and actions.
class ScheduleStatePanel extends StatelessWidget {
  const ScheduleStatePanel({
    super.key,
    required this.date,
    required this.icon,
    required this.title,
    required this.message,
    this.eyebrow,
    this.action,
    this.loading = false,
    this.next,
    this.details = const [],
    this.topAction,
  });

  final DateTime date;
  final IconData icon;
  final String title;
  final String message;
  final String? eyebrow;
  final ScheduleStateAction? action;
  final bool loading;
  final ScheduleStateAction? next;
  final List<Widget> details;
  final Widget? topAction;

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    final cs = context.cs;
    return Listener(
      key: const ValueKey('fixed-schedule-panel'),
      behavior: HitTestBehavior.translucent,
      child: LayoutBuilder(
        builder: (context, box) {
          final compact = ScheduleDateHeading.compactOf(context);
          final bottom = compact ? 8.0 : 16.0;
          final width = math.max(0.0, box.maxWidth - 32);
          final available = math.max(0.0, box.maxHeight - 8 - bottom);
          final topActionInline = topAction != null && available < 340;
          final scale = MediaQuery.textScalerOf(context);
          final spacious = available >= 400 && scale.scale(16) <= 23;
          final titleStyle =
              (spacious && width >= 340 && scale.scale(16) <= 19
                      ? tt.headlineLarge
                      : compact
                      ? tt.titleMedium
                      : tt.headlineSmall)!
                  .copyWith(fontWeight: JournalType.heading);
          final bodyStyle = tt.bodyMedium!.copyWith(color: cs.onSurfaceVariant);
          final metaStyle = tt.labelMedium!.copyWith(
            color: cs.onSurfaceVariant,
          );
          final labelStyle = tt.labelLarge!;
          Size measure(
            String text,
            TextStyle? style,
            double width, {
            int? lines,
          }) {
            final p = TextPainter(
              text: TextSpan(
                text: text,
                style: DefaultTextStyle.of(context).style.merge(style),
              ),
              locale: Localizations.maybeLocaleOf(context),
              textDirection: Directionality.of(context),
              textScaler: scale,
              maxLines: lines,
            )..layout(maxWidth: width);
            final size = Size(p.width.ceilToDouble(), p.height.ceilToDouble());
            p.dispose();
            return size;
          }

          final header =
              8.0 +
              measure(
                ScheduleDateHeading.labelOf(context, date, width),
                ScheduleDateHeading.styleOf(context),
                width,
                lines: ScheduleDateHeading.maxLinesOf(context),
              ).height;
          const gap = 8.0;
          const iconInset = 62.0;
          const textInset = 16.0;
          final primaryLabelWidth = action == null
              ? 0.0
              : measure(action!.label, labelStyle, double.infinity).width;
          final detailLabelWidth = measure(
            'Подробнее',
            labelStyle,
            double.infinity,
          ).width;

          // Wide fallback fonts can make the labels exceed one row even
          // without icons. Keep the two visible labels on a single action row,
          // allowing a natural word break before replacing them with icons.
          final halfWidth = math.max(0.0, (width - gap) / 2);
          final wraps =
              !compact &&
              action != null &&
              halfWidth >= 48 &&
              primaryLabelWidth + detailLabelWidth + 2 * textInset + gap >
                  width &&
              detailLabelWidth + textInset <= halfWidth &&
              action!.label
                  .split(' ')
                  .every(
                    (word) =>
                        measure(word, labelStyle, double.infinity).width +
                            textInset <=
                        halfWidth,
                  ) &&
              action!.label.split(' ').length <= 2;
          final labelHeight = measure(
            'Подробнее',
            labelStyle,
            width,
            lines: 1,
          ).height;
          // Shared rails are functions of the viewport, never the copy,
          // network state or optional buttons. Only the space below the
          // title may be borrowed for a shortcut to the next study day.
          final buttonHeight = compact
              ? 48.0
              : math.max(
                  48.0,
                  width < 360 ? labelHeight * 2 + 8 : labelHeight + 14,
                );
          final center = math.max(0.0, available - header - buttonHeight);
          final stage = center >= 270
              ? math.min(324.0, center * .49)
              : center >= 180
              ? center * .39
              : 0.0;
          final art = math.min(stage * .86, spacious ? 192.0 : 110.0);
          final metaLine = measure('А', metaStyle, width, lines: 1).height + 5;
          final metaHeight = center - stage >= 145 ? metaLine : 0.0;
          final titleHeight = measure(
            title,
            titleStyle,
            width,
            lines: 3,
          ).height;
          final remaining =
              center -
              stage -
              metaHeight -
              titleHeight -
              8 -
              (topAction != null && !topActionInline ? 56 : 0);
          final showBody =
              message.isNotEmpty &&
              measure(message, bodyStyle, width).height + 8 <= remaining;
          final spare =
              remaining -
              (showBody ? measure(message, bodyStyle, width).height + 8 : 0);
          final showNext = next != null && spare >= buttonHeight + 9;
          final hasDetails =
              details.isNotEmpty ||
              next != null ||
              (message.isNotEmpty &&
                  (!showBody || (action == null && !loading)));
          final showActions = action != null || hasDetails || topActionInline;
          final paired = action != null && hasDetails;
          final fullWidth =
              (action == null ? 0 : primaryLabelWidth + iconInset) +
              (paired ? gap : 0) +
              (hasDetails ? detailLabelWidth + iconInset : 0);
          final labelOnlyWidth =
              (action == null ? 0 : primaryLabelWidth + textInset) +
              (paired ? gap : 0) +
              (hasDetails ? detailLabelWidth + textInset : 0);
          final withGlyphs = !compact && fullWidth <= width;
          final useWordBreak =
              paired && wraps && buttonHeight >= labelHeight * 2 + 8;
          final withLabels =
              !compact &&
              !topActionInline &&
              (labelOnlyWidth <= width || useWordBreak);
          final inset = withGlyphs ? iconInset : textInset;
          final style = ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(48, buttonHeight)),
            padding: WidgetStatePropertyAll(
              JournalInsets.symmetric(horizontal: withGlyphs ? 14 : 6),
            ),
            textStyle: WidgetStatePropertyAll(labelStyle),
          );
          void showDetails() {
            showAdaptiveSheet<void>(
              context,
              (context) => SheetScaffold(
                title: longDate(date),
                subtitle: title,
                children: [
                  if (message.isNotEmpty)
                    Text(message, style: context.tt.bodyMedium),
                  if (message.isNotEmpty && details.isNotEmpty)
                    const SizedBox(height: 12),
                  ...details,
                ],
              ),
            );
          }

          Widget control({
            required IconData glyph,
            required String label,
            required VoidCallback run,
            required bool primary,
          }) {
            final key = ValueKey(
              primary ? 'schedule-state-primary' : 'schedule-state-details',
            );
            if (withLabels) {
              // Prioritize visible words over decorative icons for wide fonts.
              final text = Text(
                primary ? label : 'Подробнее',
                semanticsLabel: label,
                maxLines: useWordBreak ? 2 : 1,
                softWrap: useWordBreak,
                textAlign: TextAlign.center,
                style: labelStyle.copyWith(
                  color: primary ? cs.onPrimary : cs.primary,
                ),
              );
              return SizedBox(
                width: useWordBreak
                    ? halfWidth
                    : math.max(
                        48,
                        (primary ? primaryLabelWidth : detailLabelWidth) +
                            inset,
                      ),
                child: primary
                    ? withGlyphs
                          ? FilledButton.icon(
                              key: key,
                              style: style,
                              onPressed: run,
                              icon: Icon(glyph),
                              label: text,
                            )
                          : FilledButton(
                              key: key,
                              style: style,
                              onPressed: run,
                              child: text,
                            )
                    : withGlyphs
                    ? OutlinedButton.icon(
                        key: key,
                        style: style,
                        onPressed: run,
                        icon: Icon(glyph),
                        label: text,
                      )
                    : OutlinedButton(
                        key: key,
                        style: style,
                        onPressed: run,
                        child: text,
                      ),
              );
            }
            final iconStyle = IconButton.styleFrom(
              minimumSize: const Size.square(48),
            );
            return Tooltip(
              message: label,
              child: primary
                  ? IconButton.filled(
                      key: key,
                      onPressed: run,
                      icon: Icon(glyph),
                      style: iconStyle,
                    )
                  : IconButton.outlined(
                      key: key,
                      onPressed: run,
                      icon: Icon(glyph),
                      style: iconStyle,
                    ),
            );
          }

          return Padding(
            padding: JournalInsets.fromLTRB(16, 8, 16, bottom),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ScheduleDateHeading.headingRow(context, date, width),
                if (stage > 0)
                  SizedBox(
                    key: const ValueKey('schedule-state-art'),
                    height: stage,
                    child: Center(
                      child: SizedBox(
                        height: art,
                        child: _ScheduleIllustration(icon: icon),
                      ),
                    ),
                  ),
                if (metaHeight > 0)
                  SizedBox(
                    height: metaHeight,
                    child: eyebrow == null
                        ? null
                        : MotionPart(
                            stage: 1,
                            child: Text(
                              eyebrow!,
                              style: metaStyle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                  ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        child: MotionPart(
                          stage: 1,
                          role: MotionRole.title,
                          child: Semantics(
                            header: true,
                            liveRegion: loading,
                            child: Text(
                              title,
                              key: const ValueKey('schedule-state-title'),
                              style: titleStyle,
                              maxLines: 3,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                      if (showBody) ...[
                        const SizedBox(height: 8),
                        MotionPart(
                          stage: 2,
                          child: Text(message, style: bodyStyle),
                        ),
                      ],
                      if (topAction != null && !topActionInline) topAction!,
                    ],
                  ),
                ),
                if (showNext) ...[
                  const Divider(height: 1),
                  SizedBox(
                    height: buttonHeight,
                    child: MotionPart(
                      stage: 3,
                      role: MotionRole.action,
                      child: Align(
                        alignment: Alignment.center,
                        child: TextButton.icon(
                          onPressed: next!.run,
                          icon: const Icon(Icons.calendar_today_outlined),
                          label: Text(
                            next!.label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
                if (!showActions) SizedBox(height: buttonHeight),
                if (showActions)
                  SizedBox(
                    key: const ValueKey('schedule-state-actions'),
                    height: buttonHeight,
                    child: MotionPart(
                      stage: 3,
                      role: MotionRole.action,
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          if (action case final item?)
                            control(
                              glyph: item.icon,
                              label: item.label,
                              run: item.run,
                              primary: true,
                            ),
                          if (action != null && hasDetails)
                            const SizedBox(width: 8),
                          if (hasDetails)
                            control(
                              glyph: Icons.info_outline_rounded,
                              label: 'Подробности дня',
                              run: showDetails,
                              primary: false,
                            ),
                          if (topActionInline) ...[
                            const SizedBox(width: 8),
                            Flexible(child: topAction!),
                          ],
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }
}

/// The same staging grid as the empty grade and absence screens. One large
/// subject, one meaningful companion and open outlines on the app's surface.
class _ScheduleIllustration extends StatelessWidget {
  const _ScheduleIllustration({required this.icon});

  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final (symbol, shape, badge, companion) = switch (icon) {
      Icons.light_mode_outlined => (
        Icons.light_mode_rounded,
        MaterialShapes.cookie9Sided,
        Icons.weekend_rounded,
        tertiaryTone(cs),
      ),
      Icons.event_available_outlined => (
        Icons.event_available_rounded,
        MaterialShapes.cookie12Sided,
        Icons.done_rounded,
        secondaryTone(cs),
      ),
      Icons.groups_outlined => (
        Icons.groups_rounded,
        MaterialShapes.cookie7Sided,
        Icons.search_rounded,
        secondaryTone(cs),
      ),
      Icons.hourglass_empty_rounded => (
        Icons.hourglass_top_rounded,
        MaterialShapes.cookie9Sided,
        Icons.event_note_rounded,
        tertiaryTone(cs),
      ),
      Icons.history_toggle_off_rounded => (
        Icons.inventory_2_rounded,
        MaterialShapes.cookie7Sided,
        Icons.history_rounded,
        secondaryTone(cs),
      ),
      Icons.wifi_off_rounded => (
        Icons.wifi_off_rounded,
        MaterialShapes.cookie9Sided,
        Icons.calendar_month_rounded,
        tertiaryTone(cs),
      ),
      Icons.error_outline_rounded => (
        Icons.event_busy_rounded,
        MaterialShapes.cookie12Sided,
        Icons.refresh_rounded,
        Tone(cs.errorContainer, cs.onErrorContainer),
      ),
      _ => (
        Icons.calendar_month_rounded,
        MaterialShapes.cookie12Sided,
        Icons.schedule_rounded,
        secondaryTone(cs),
      ),
    };
    final main = primaryTone(cs);
    final orbit = cs.primary.withValues(alpha: context.isDark ? .44 : .36);
    final outline = MaterialShapeBorder(shape: shape);
    final companionShape = MaterialShapeBorder(
      shape: MaterialShapes.clover4Leaf,
    );
    final accentShape = MaterialShapeBorder(shape: MaterialShapes.puffyDiamond);
    final quietShape = MaterialShapeBorder(shape: MaterialShapes.cookie6Sided);

    Widget piece({
      required Offset at,
      required double diameter,
      required MaterialShapeBorder border,
      Tone? tone,
      Color? stroke,
      IconData? glyph,
      double? glyphSize,
      double angle = 0,
    }) => Positioned(
      left: at.dx - diameter / 2,
      top: at.dy - diameter / 2,
      width: diameter,
      height: diameter,
      child: MotionPart(
        role: MotionRole.ornament,
        stage: diameter >= 120 ? 0 : (at.dx < 150 ? 2 : 3),
        reverse: at.dx < 150,
        child: Transform.rotate(
          angle: angle,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: tone?.bg,
              shape: stroke == null
                  ? border
                  : MaterialShapeBorder(
                      shape: border.shape,
                      side: BorderSide(color: stroke, width: 1.6),
                    ),
            ),
            child: glyph == null
                ? null
                : Center(
                    child: Icon(glyph, color: tone?.fg, size: glyphSize),
                  ),
          ),
        ),
      ),
    );

    return ExcludeSemantics(
      child: IgnorePointer(
        child: FittedBox(
          key: const ValueKey('schedule-solar-fan'),
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 326,
            height: 224,
            child: Stack(
              children: [
                piece(
                  at: const Offset(151, 110),
                  diameter: 212,
                  border: outline,
                  stroke: orbit,
                ),
                piece(
                  at: const Offset(151, 110),
                  diameter: 194,
                  border: outline,
                  stroke: orbit.withValues(alpha: .19),
                ),
                piece(
                  at: const Offset(51, 52),
                  diameter: 47,
                  border: accentShape,
                  tone: tertiaryTone(cs),
                  angle: -.15,
                ),
                piece(
                  at: const Offset(272, 42),
                  diameter: 39,
                  border: quietShape,
                  stroke: orbit,
                  angle: .19,
                ),
                piece(
                  at: const Offset(46, 159),
                  diameter: 39,
                  border: quietShape,
                  tone: secondaryTone(cs),
                ),
                piece(
                  at: const Offset(151, 110),
                  diameter: 172,
                  border: outline,
                  tone: main,
                  glyph: symbol,
                  glyphSize: 74,
                  angle: -.075,
                ),
                piece(
                  at: const Offset(245, 153),
                  diameter: 112,
                  border: companionShape,
                  tone: Tone(cs.surface, cs.onSurface),
                  angle: .12,
                ),
                piece(
                  at: const Offset(245, 153),
                  diameter: 99,
                  border: companionShape,
                  tone: companion,
                  glyph: badge,
                  glyphSize: 43,
                  angle: .12,
                ),
                piece(
                  at: const Offset(301, 98),
                  diameter: 27,
                  border: accentShape,
                  stroke: orbit,
                  angle: -.17,
                ),
                piece(
                  at: const Offset(104, 202),
                  diameter: 28,
                  border: quietShape,
                  stroke: orbit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
