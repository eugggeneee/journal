import 'package:material_ui/material_ui.dart';

import '../../logic/schedule/schedule_service.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import 'hero_reading.dart';
import 'hero_emblem.dart';

/// Одна композиция для состояний расписания. Родитель сохраняет собственную
/// поверхность и скругления; знак и текст не создают вложенную карточку.
class HomeScheduleStatus extends StatelessWidget {
  const HomeScheduleStatus({
    super.key,
    required this.state,
    required this.title,
    required this.ink,
    required this.secondaryInk,
    required this.markTone,
    this.eyebrow,
    this.details = const [],
    this.action,
    this.glyph,
    this.trailing,
    this.hero = false,
    this.expansion = 1,
    this.foldedDetail,
    this.statusLabel,
    this.emblemKind,
  });

  final DayState? state;
  final String title;
  final String? eyebrow, foldedDetail, statusLabel;
  final HomeHeroEmblemKind? emblemKind;
  final List<String> details;
  final Color ink, secondaryInk;
  final Tone markTone;
  final Widget? action, glyph, trailing;
  final bool hero;
  final double expansion;

  @override
  Widget build(BuildContext context) {
    final (shape, icon) = switch (state?.status) {
      null => (JournalShape.cookie, Icons.schedule_rounded),
      DayStatus.notPublished => (
        JournalShape.softCookie,
        Icons.hourglass_empty_rounded,
      ),
      DayStatus.noGroup => (JournalShape.squircle, Icons.group_outlined),
      DayStatus.offline => (JournalShape.squircle, Icons.wifi_off_rounded),
      DayStatus.archiveUnavailable => (
        JournalShape.squircle,
        Icons.history_rounded,
      ),
      DayStatus.error => (JournalShape.burst, Icons.priority_high_rounded),
      DayStatus.ok => (JournalShape.clover, Icons.event_available_rounded),
      DayStatus.dayOff when state?.reason == null => (
        JournalShape.clover,
        Icons.wb_sunny_outlined,
      ),
      DayStatus.dayOff => (JournalShape.softCookie, Icons.event_outlined),
    };
    final badge = ExcludeSemantics(
      child: HomeMorphMark(
        extent: hero ? 48 : 44,
        fill: markTone.bg,
        shape: shape,
        child: glyph ?? Icon(icon, size: hero ? 24 : 22, color: markTone.fg),
      ),
    );
    final type = context.tt;
    final label = eyebrow == null
        ? null
        : Text(eyebrow!, style: type.labelLarge?.copyWith(color: secondaryInk));
    TextStyle? headingStyle(TextStyle? base) => base?.copyWith(
      color: ink,
      fontWeight: JournalType.heading,
      height: hero ? 1.1 : 1.15,
    );
    final regularHeading = headingStyle(
      hero ? type.headlineMedium : type.titleLarge,
    );
    Widget headingWith(TextStyle? style) => Semantics(
      container: true,
      label: title,
      excludeSemantics: true,
      liveRegion: state == null,
      header: true,
      child: Text(title, style: style),
    );
    final kind =
        emblemKind ??
        switch (state?.status) {
          null => HomeHeroEmblemKind.loading,
          DayStatus.notPublished => HomeHeroEmblemKind.waiting,
          DayStatus.noGroup => HomeHeroEmblemKind.group,
          DayStatus.offline => HomeHeroEmblemKind.offline,
          DayStatus.error => HomeHeroEmblemKind.error,
          DayStatus.archiveUnavailable => HomeHeroEmblemKind.archive,
          DayStatus.ok => HomeHeroEmblemKind.planner,
          DayStatus.dayOff when state?.reason == null =>
            HomeHeroEmblemKind.confirmedRest,
          DayStatus.dayOff => HomeHeroEmblemKind.possibleRest,
        };
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        // Keep the approved regular header geometry. Only accessibility
        // layouts need whole-word measurement before choosing a title token.
        double widestWord(String text, TextStyle? style) {
          var widest = 0.0;
          for (final word in text.split(RegExp(r'\s+'))) {
            if (word.isEmpty) continue;
            final painter = TextPainter(
              text: TextSpan(text: word, style: style),
              textDirection: Directionality.of(context),
              textScaler: scaler,
              locale: Localizations.maybeLocaleOf(context),
            )..layout();
            if (painter.width > widest) widest = painter.width;
            painter.dispose();
          }
          return widest;
        }

        final accessibility = scaler.scale(1) > 1.05;
        // The conventional badge+text+chevron row remains identical on the
        // reference width. At large type, stack the whole title and eyebrow
        // under the controls, rather than wrapping Russian words mid-letter.
        final sideWidth =
            box.maxWidth -
            (hero ? 48 : 44) -
            JournalLayout.space3 -
            (hero && trailing != null
                ? JournalLayout.touchTarget + JournalLayout.space2
                : 0);
        final stacked =
            box.maxWidth < scaler.scale(240) ||
            (accessibility &&
                (widestWord(title, regularHeading) > sideWidth ||
                    (eyebrow != null &&
                        widestWord(eyebrow!, label?.style) > sideWidth)));
        var titleStyle = regularHeading;
        if (accessibility &&
            stacked &&
            widestWord(title, titleStyle) > box.maxWidth) {
          // A genuine smaller Material title role still uses the user's
          // full TextScaler; no FittedBox or artificial scaling.
          for (final base in [type.titleLarge, type.titleMedium]) {
            final candidate = headingStyle(base);
            titleStyle = candidate;
            if (widestWord(title, candidate) <= box.maxWidth) break;
          }
        }
        final heading = headingWith(titleStyle);
        if (hero) {
          final titleBlock = Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (label != null) ...[
                label,
                const SizedBox(height: JournalLayout.space1),
              ],
              heading,
            ],
          );
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!stacked)
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          badge,
                          const SizedBox(width: JournalLayout.space3),
                          Expanded(child: titleBlock),
                        ],
                      ),
                    ),
                    if (trailing != null) ...[
                      const SizedBox(width: JournalLayout.space2),
                      trailing!,
                    ],
                  ],
                )
              else ...[
                Row(
                  children: [
                    badge,
                    const Spacer(),
                    if (trailing != null) trailing!,
                  ],
                ),
                const SizedBox(height: JournalLayout.space2),
                if (label != null) ...[
                  label,
                  const SizedBox(height: JournalLayout.space1),
                ],
                heading,
              ],
              if (details.isNotEmpty || action != null || statusLabel != null)
                Padding(
                  padding: const JournalInsets.only(top: JournalLayout.space3),
                  child: HomeHeroStatusReading(
                    tone: Tone(markTone.fg, markTone.bg),
                    kind: kind,
                    caption: details.join('\n'),
                    compactCaption: foldedDetail,
                    statusLabel: statusLabel,
                    expansion: expansion,
                    action: action,
                  ),
                ),
            ],
          );
        }
        final copy = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!stacked && label != null) ...[
              label,
              const SizedBox(height: JournalLayout.space1),
            ],
            heading,
            for (final (index, text) in details.indexed) ...[
              SizedBox(
                height: index == 0
                    ? JournalLayout.space2
                    : JournalLayout.space1,
              ),
              Text(text, style: type.bodyMedium?.copyWith(color: secondaryInk)),
            ],
            if (action != null) ...[
              const SizedBox(height: JournalLayout.space2),
              action!,
            ],
          ],
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(alignment: AlignmentDirectional.centerStart, child: badge),
              if (label != null) ...[
                const SizedBox(height: JournalLayout.space2),
                label,
              ],
              const SizedBox(height: JournalLayout.space3),
              copy,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            badge,
            const SizedBox(width: JournalLayout.space3),
            Expanded(child: copy),
          ],
        );
      },
    );
  }
}
