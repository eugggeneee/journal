import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';
import 'schedule_date_heading.dart';

typedef ScheduleStateAction = ({IconData icon, String label, VoidCallback run});

/// The status uses the app's own background and fills its fixed viewport.
/// The fan consumes only the space remaining after date, copy and actions.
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
          final scale = MediaQuery.textScalerOf(context);
          final spacious = available >= 400 && scale.scale(16) <= 23;
          final titleStyle =
              (spacious
                      ? tt.displaySmall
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
              text: TextSpan(text: text, style: style),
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
                longDate(date),
                ScheduleDateHeading.styleOf(context),
                width,
                lines: compact ? 1 : null,
              ).height;
          final labelHeight = scale.scale(labelStyle.fontSize!) * 1.35 + 18;
          final buttonHeight = compact ? 48.0 : math.max(48.0, labelHeight);
          final titleHeight = measure(
            title,
            titleStyle,
            width,
            lines: 3,
          ).height;
          final bodyHeight = message.isEmpty
              ? 0.0
              : measure(message, bodyStyle, width).height + 8;
          final metaHeight = eyebrow == null
              ? 0.0
              : measure(eyebrow!, metaStyle, width, lines: 2).height + 5;
          final minimum = header + titleHeight + buttonHeight + 20;
          final showBody = bodyHeight > 0 && available >= minimum + bodyHeight;
          final showMeta =
              metaHeight > 0 &&
              available >= minimum + (showBody ? bodyHeight : 0) + metaHeight;
          final hasDetails =
              details.isNotEmpty ||
              next != null ||
              (message.isNotEmpty &&
                  (!showBody || (action == null && !loading)));
          final showActions = action != null || hasDetails;
          final extra =
              available -
              header -
              titleHeight -
              (showBody ? bodyHeight : 0) -
              (showMeta ? metaHeight : 0) -
              (showActions ? buttonHeight + 8 : 0) -
              16;
          final showNext =
              next != null && extra >= buttonHeight + (spacious ? 120 : 42);
          final artRoom = extra - (showNext ? buttonHeight + 9 : 0);
          final art = artRoom < 58
              ? 0.0
              : math.min(spacious ? 192.0 : 110.0, artRoom);
          final primaryWidth = action == null
              ? 0.0
              : measure(action!.label, labelStyle, 900).width + 62;
          final primaryText =
              !compact &&
              action != null &&
              primaryWidth <= width - (hasDetails ? 56 : 0);
          final detailWidth = measure('Подробнее', labelStyle, 900).width + 62;
          final detailText =
              !compact &&
              hasDetails &&
              detailWidth <=
                  width -
                      (action == null
                          ? 0
                          : (primaryText ? primaryWidth : 48) + 8);
          final style = ButtonStyle(
            minimumSize: WidgetStatePropertyAll(Size(48, buttonHeight)),
            padding: const WidgetStatePropertyAll(
              JournalInsets.symmetric(horizontal: 14),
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
            required bool useText,
          }) {
            final key = ValueKey(
              primary ? 'schedule-state-primary' : 'schedule-state-details',
            );
            if (useText) {
              // Each action keeps the width of its own label. Equal flex could
              // wrap a longer label although both controls fit together.
              return SizedBox(
                width: primary ? primaryWidth : detailWidth,
                child: Tooltip(
                  message: label,
                  excludeFromSemantics: true,
                  child: primary
                      ? FilledButton.icon(
                          key: key,
                          style: style,
                          onPressed: run,
                          icon: Icon(glyph),
                          label: Text(
                            label,
                            maxLines: 1,
                            softWrap: false,
                            style: labelStyle.copyWith(color: cs.onPrimary),
                          ),
                        )
                      : OutlinedButton.icon(
                          key: key,
                          style: style,
                          onPressed: run,
                          icon: Icon(glyph),
                          label: Text(
                            'Подробнее',
                            semanticsLabel: 'Подробности дня',
                            softWrap: false,
                            maxLines: 1,
                            style: labelStyle.copyWith(color: cs.primary),
                          ),
                        ),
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
                ScheduleDateHeading(date: date),
                Expanded(
                  child: Column(
                    mainAxisAlignment: art > 0
                        ? MainAxisAlignment.spaceEvenly
                        : MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (art > 0)
                        SizedBox(
                          height: art,
                          child: _SolarFan(icon: icon),
                        ),
                      Flexible(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (showMeta) ...[
                              Text(
                                eyebrow!,
                                style: metaStyle,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 5),
                            ],
                            Flexible(
                              child: Semantics(
                                header: true,
                                liveRegion: loading,
                                child: Text(
                                  title,
                                  style: titleStyle,
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ),
                            if (showBody) ...[
                              const SizedBox(height: 8),
                              Text(message, style: bodyStyle),
                            ],
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                if (showNext) ...[
                  const Divider(height: 1),
                  SizedBox(
                    height: buttonHeight,
                    child: Align(
                      alignment: AlignmentDirectional.centerStart,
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
                ],
                if (showActions)
                  SizedBox(
                    height: buttonHeight,
                    child: Row(
                      children: [
                        if (action case final item?)
                          control(
                            glyph: item.icon,
                            label: item.label,
                            run: item.run,
                            primary: true,
                            useText: primaryText,
                          ),
                        if (action != null && hasDetails)
                          const SizedBox(width: 8),
                        if (hasDetails)
                          control(
                            glyph: Icons.info_outline_rounded,
                            label: 'Подробности дня',
                            run: showDetails,
                            primary: false,
                            useText: detailText,
                          ),
                      ],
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

/// Authentic Material 3 Expressive Fan, Slanted, Oval and four-sided Cookie.
class _SolarFan extends StatelessWidget {
  const _SolarFan({required this.icon});
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    Widget petal(
      double x,
      double y,
      double w,
      double h,
      double angle,
      MaterialShapeBorder shape,
      Color fill,
    ) => Positioned(
      left: x,
      top: y,
      child: Transform.rotate(
        angle: angle,
        child: DecoratedBox(
          decoration: ShapeDecoration(color: fill, shape: shape),
          child: SizedBox(width: w, height: h),
        ),
      ),
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: FittedBox(
          key: const ValueKey('schedule-solar-fan'),
          fit: BoxFit.scaleDown,
          child: SizedBox(
            width: 256,
            height: 164,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                petal(
                  21,
                  80,
                  124,
                  60,
                  -.65,
                  MaterialShapeBorder(shape: MaterialShapes.oval, squash: 1),
                  cs.secondaryContainer,
                ),
                petal(
                  102,
                  33,
                  133,
                  61,
                  -.47,
                  MaterialShapeBorder(shape: MaterialShapes.slanted, squash: 1),
                  cs.tertiaryContainer,
                ),
                petal(
                  64,
                  72,
                  164,
                  80,
                  .24,
                  MaterialShapeBorder(shape: MaterialShapes.fan, squash: 1),
                  cs.primaryContainer,
                ),
                Positioned(
                  left: 91,
                  top: 53,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: cs.primary,
                      shape: MaterialShapeBorder(
                        shape: MaterialShapes.cookie4Sided,
                      ),
                    ),
                    child: SizedBox.square(
                      dimension: 69,
                      child: Icon(icon, size: 33, color: cs.onPrimary),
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
