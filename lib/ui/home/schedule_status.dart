import 'package:material_ui/material_ui.dart';

import '../../logic/schedule/schedule_service.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import 'hero_reading.dart';
import 'home_fold.dart';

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
  });

  final DayState? state;
  final String title;
  final String? eyebrow;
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
      child: Container(
        width: hero ? 52 : 44,
        height: hero ? 52 : 44,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: expressiveShape(shape),
          color: markTone.bg,
        ),
        child: glyph ?? Icon(icon, size: hero ? 26 : 22, color: markTone.fg),
      ),
    );
    final type = context.tt;
    final label = eyebrow == null
        ? null
        : Text(eyebrow!, style: type.labelLarge?.copyWith(color: secondaryInk));
    final heading = Semantics(
      container: true,
      label: title,
      excludeSemantics: true,
      liveRegion: state == null,
      header: true,
      child: Text(
        title,
        style: (hero ? type.headlineMedium : type.titleLarge)?.copyWith(
          color: ink,
          fontWeight: JournalType.heading,
          height: 1.15,
        ),
      ),
    );
    return LayoutBuilder(
      builder: (context, box) {
        // При крупном тексте сохраняем ширину заголовка; не уменьшаем шрифт.
        final stacked =
            box.maxWidth < MediaQuery.textScalerOf(context).scale(240);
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
                  children: [
                    badge,
                    const SizedBox(width: JournalLayout.space3),
                    Expanded(child: titleBlock),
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
                    if (label != null) ...[
                      const SizedBox(width: JournalLayout.space3),
                      Expanded(child: label),
                    ] else
                      const Spacer(),
                    if (trailing != null) trailing!,
                  ],
                ),
                const SizedBox(height: JournalLayout.space2),
                heading,
              ],
              if (details.isNotEmpty)
                HomeFoldReveal(
                  amount: expansion,
                  child: Padding(
                    padding: const JournalInsets.only(
                      top: JournalLayout.space3,
                    ),
                    child: HomeHeroReading(
                      tone: Tone(markTone.fg, markTone.bg),
                      caption: details.join('\n'),
                      motif:
                          state?.status == DayStatus.offline ||
                              state?.status == DayStatus.error
                          ? HomeHeroMotif.disconnected
                          : HomeHeroMotif.planner,
                    ),
                  ),
                ),
              if (action != null) ...[
                const SizedBox(height: JournalLayout.space3),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: action,
                ),
              ],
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
              Row(
                children: [
                  badge,
                  if (label != null) ...[
                    const SizedBox(width: JournalLayout.space3),
                    Expanded(child: label),
                  ],
                ],
              ),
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
