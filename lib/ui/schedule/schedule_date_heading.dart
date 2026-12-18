import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';

/// The shared calendar heading is identical on scheduled and status days.
class ScheduleDateHeading extends StatelessWidget {
  const ScheduleDateHeading({super.key, required this.date});
  final DateTime date;

  /// В альбомном режиме планшета действия и даты стоят на тех же местах, что на iPhone.
  static bool landscapeChromeOf(BuildContext context) =>
      usesLandscapeLayout(context) ||
      hasCompactLandscapeHeight(MediaQuery.sizeOf(context));

  // Reserve the same trailing column for a lesson summary in every state.
  static bool hasSummaryColumn(BuildContext context, double width) =>
      landscapeChromeOf(context) && width >= 520;

  static Widget headingRow(
    BuildContext context,
    DateTime date,
    double width, {
    Widget? summary,
  }) {
    final dateLabel = ScheduleDateHeading(date: date);
    if (!hasSummaryColumn(context, width)) return dateLabel;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(flex: 5, child: dateLabel),
        const SizedBox(width: 12),
        Expanded(flex: 6, child: summary ?? const SizedBox.shrink()),
      ],
    );
  }

  static bool compactOf(BuildContext context) =>
      landscapeChromeOf(context) ||
      MediaQuery.sizeOf(context).height < 380 ||
      MediaQuery.textScalerOf(context).scale(16) >= 24;

  static TextStyle? styleOf(BuildContext context) =>
      (compactOf(context) ? context.tt.titleMedium : context.tt.headlineMedium)
          ?.copyWith(fontWeight: JournalType.heading);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.only(top: 8),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        child: LayoutBuilder(
          builder: (context, box) => Text(
            labelOf(context, date, box.maxWidth),
            semanticsLabel: longDate(date),
            maxLines: maxLinesOf(context),
            overflow: TextOverflow.ellipsis,
            style: styleOf(context),
          ),
        ),
      ),
    ),
  );

  static int maxLinesOf(BuildContext context) => compactOf(context) ? 1 : 2;

  /// Use the same complete date and the same bounded line policy for both day
  /// layouts. If large glyphs need more space, abbreviate the weekday before
  /// the calendar day or month gets lost. TalkBack/VoiceOver keep the long date.
  static String labelOf(BuildContext context, DateTime date, double width) {
    final full = longDate(date);
    if (!compactOf(context)) return full;
    final short = '${weekdayShort(date)}, ${shortDate(date)}';
    final painter = TextPainter(
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      locale: Localizations.maybeLocaleOf(context),
      maxLines: 1,
    );
    bool fits(String label) {
      painter.text = TextSpan(
        text: label,
        style: DefaultTextStyle.of(context).style.merge(styleOf(context)),
      );
      painter.layout(maxWidth: width);
      return !painter.didExceedMaxLines;
    }

    final label = fits(full)
        ? full
        : fits(short)
        ? short
        : '${weekdayShort(date)}, ${two(date.day)}.${two(date.month)}';
    painter.dispose();
    return label;
  }
}
