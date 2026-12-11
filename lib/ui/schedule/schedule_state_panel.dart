import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';

typedef ScheduleStateAction = ({IconData icon, String label, VoidCallback run});

/// Fixed-height day surface, not a lesson list. Long notes and optional
/// information live in an explicit details sheet when they cannot fit here.
class ScheduleStatePanel extends StatelessWidget {
  const ScheduleStatePanel({
    super.key,
    required this.date,
    required this.icon,
    required this.title,
    required this.message,
    this.eyebrow,
    this.action,
    this.highlighted = false,
    this.tonal = false,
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
  final bool highlighted;
  final bool tonal;
  final bool loading;
  final ScheduleStateAction? next;
  final List<Widget> details;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final ink = tonal ? cs.onPrimaryContainer : cs.onSurface;
    final secondary = tonal ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final marker = highlighted || tonal
        ? cs.primaryContainer
        : cs.surfaceContainerHighest;
    final markerInk = highlighted || tonal ? cs.onPrimaryContainer : secondary;
    final shape = expressiveShape(
      highlighted ? JournalShape.clover : JournalShape.softCookie,
    );

    return Material(
      key: const ValueKey('fixed-schedule-panel'),
      color: tonal ? cs.primaryContainer : cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(JournalLayout.heroRadius),
      ),
      child: LayoutBuilder(
        builder: (context, limits) {
          final scaler = MediaQuery.textScalerOf(context);
          final large = scaler.scale(16) > 22;
          final padding = limits.maxHeight < 240 ? 12.0 : 20.0;
          final width = math.max(0.0, limits.maxWidth - padding * 2);
          final height = math.max(0.0, limits.maxHeight - padding * 2);
          final dateText = shortDate(date);
          final meta = eyebrow == null
              ? longDate(date)
              : '$dateText · $eyebrow';
          final bodyStyle = context.tt.bodyMedium!.copyWith(color: secondary);
          final metaStyle = context.tt.labelMedium!.copyWith(color: secondary);
          final spacious = height >= 408 && !large;
          final titleStyle =
              (spacious ? context.tt.displaySmall! : context.tt.headlineSmall!)
                  .copyWith(color: ink, fontWeight: JournalType.heading);
          final labelStyle = context.tt.labelLarge!;
          final direction = Directionality.of(context);
          double textHeight(
            String text,
            TextStyle style,
            double maxWidth, {
            int? maxLines,
          }) {
            final measure = TextPainter(
              text: TextSpan(text: text, style: style),
              textDirection: direction,
              textScaler: scaler,
              maxLines: maxLines,
            )..layout(maxWidth: math.max(0, maxWidth));
            final result = measure.height.ceilToDouble();
            measure.dispose();
            return result;
          }

          final titleHeight = textHeight(title, titleStyle, width, maxLines: 3);
          final bodyHeight = message.isEmpty
              ? 0.0
              : textHeight(message, bodyStyle, width);
          final showMeta = height >= titleHeight + 112;
          final metaHeight = showMeta
              ? textHeight(meta, metaStyle, width, maxLines: 1) + 6
              : 0.0;
          final markerHeight = spacious ? 74.0 : 0.0;
          final buttonsHeight = math.max(
            48.0,
            scaler.scale(labelStyle.fontSize!) * 1.35 + 18,
          );
          final headerHeight = titleHeight + metaHeight + markerHeight;
          final needDetails = details.isNotEmpty || next != null;
          final showBody =
              bodyHeight != 0 &&
              height >= headerHeight + bodyHeight + buttonsHeight + 24;
          final more =
              needDetails || (!showBody && message.isNotEmpty && !loading);
          final showNext =
              next != null &&
              spacious &&
              height >= headerHeight + bodyHeight + buttonsHeight * 2 + 40;
          final showActions = action != null || more;
          final actionsSpace =
              (showActions ? buttonsHeight + 10 : 0.0) +
              (showNext ? buttonsHeight + 8 : 0.0);

          void openDetails() {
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

          Widget mainAction(ScheduleStateAction value) {
            final available = width - (more ? 56 : 0);
            final oneLine = textHeight(
              value.label,
              labelStyle,
              available - 62,
              maxLines: 1,
            );
            final fits =
                available >= 132 &&
                textHeight(value.label, labelStyle, available - 62) <= oneLine;
            if (!fits) {
              return Tooltip(
                message: value.label,
                child: IconButton.filled(
                  onPressed: value.run,
                  icon: Icon(value.icon),
                ),
              );
            }
            return Flexible(
              child: FilledButton.icon(
                onPressed: value.run,
                icon: Icon(value.icon),
                label: Text(value.label, maxLines: 1),
              ),
            );
          }

          return Stack(
            fit: StackFit.expand,
            children: [
              if (height >= 180)
                PositionedDirectional(
                  top: -55,
                  end: -46,
                  child: IgnorePointer(
                    child: Container(
                      width: spacious ? 190 : 128,
                      height: spacious ? 190 : 128,
                      decoration: ShapeDecoration(
                        color: ink.withValues(alpha: .055),
                        shape: shape,
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: JournalInsets.all(padding),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: showMeta
                            ? AlignmentDirectional.topStart
                            : AlignmentDirectional.centerStart,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (spacious) ...[
                              Container(
                                width: 58,
                                height: 58,
                                alignment: Alignment.center,
                                decoration: ShapeDecoration(
                                  color: marker,
                                  shape: shape,
                                ),
                                child: Icon(icon, size: 28, color: markerInk),
                              ),
                              const SizedBox(height: 16),
                            ],
                            if (showMeta) ...[
                              Text(
                                meta,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: metaStyle,
                              ),
                              const SizedBox(height: 6),
                            ],
                            Flexible(
                              child: Semantics(
                                header: true,
                                liveRegion: loading,
                                child: Text(
                                  title,
                                  maxLines: height - actionsSpace < titleHeight
                                      ? 2
                                      : 3,
                                  overflow: TextOverflow.ellipsis,
                                  style: titleStyle,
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
                    ),
                    if (showNext)
                      SizedBox(
                        height: buttonsHeight,
                        child: Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: next!.run,
                            icon: Icon(next!.icon),
                            label: Text(
                              next!.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ),
                      ),
                    if (showActions)
                      SizedBox(
                        height: math.min(buttonsHeight, height),
                        child: Row(
                          children: [
                            if (action != null) mainAction(action!),
                            if (action != null && more)
                              const SizedBox(width: 8),
                            if (more)
                              Tooltip(
                                message: 'Подробности дня',
                                child: IconButton.filledTonal(
                                  onPressed: openDetails,
                                  icon: const Icon(Icons.info_outline_rounded),
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
