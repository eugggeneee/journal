import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../schedule/marks.dart';
import 'hero_surface.dart';
import 'home_fold_motion.dart';
import 'hero_reading.dart';
import 'day_metrics.dart';

/// Выходной использует тот же герой, что и учебный день на главной.
/// Следующий день и итоги недели остаются доступны под основной карточкой.
class HomeRestHero extends StatelessWidget {
  const HomeRestHero({
    super.key,
    required this.date,
    required this.store,
    required this.openDay,
    required this.header,
    required this.reason,
    required this.showNote,
    this.note,
    this.metrics,
  });
  final DateTime date;
  final AppStore store;
  final ValueChanged<DateTime> openDay;
  final Widget Function(Color) header;
  final RestReason? reason;
  final bool showNote;
  final String? note;
  final Widget Function(Tone, bool)? metrics;

  String get _caption => switch (reason) {
    RestReason.sunday => 'Воскресенье · нет расписания',
    RestReason.saturdayNoLessons => 'Суббота · нет расписания',
    RestReason.deadline => 'Расписание пока не опубликовано',
    RestReason.possible => 'Ждём публикацию расписания',
    null => 'Расписание на сегодня',
  };

  DaySchedule? _nextDay() {
    for (var k = 1; k <= 8; k++) {
      final result = store.cachedSchedule(
        store.settings.group,
        addDays(date, k),
      );
      if (result != null && result.slots.isNotEmpty) return result;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final tone = Tone(cs.primaryContainer, cs.onPrimaryContainer);
    final folded = store.settings.dayCardFolded;
    final next = _nextDay();
    final from = addDays(date, -6);
    var pairs = 0;
    for (var k = 0; k < 7; k++) {
      pairs +=
          store
              .cachedSchedule(store.settings.group, addDays(from, k))
              ?.slots
              .length ??
          0;
    }
    final hours = store.absences
        .where(
          (a) =>
              !dateOnly(a.date).isBefore(from) &&
              !dateOnly(a.date).isAfter(date),
        )
        .fold(0, (total, a) => total + a.hours);
    final expandedMetrics = metrics?.call(tone, false);
    final compactMetrics = metrics?.call(tone, false);
    return HomeFoldMotion(
      folded: folded,
      builder: (open) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroSurface(
            revision: (date, reason, note, showNote),
            tone: tone,
            expansion: open,
            compactSpacing: true,
            header: header,
            footer: expandedMetrics,
            footerExpansion: open,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                LayoutBuilder(
                  builder: (context, box) {
                    final compactWidth =
                        box.maxWidth <
                        MediaQuery.textScalerOf(context).scale(240);
                    final badge = HomePhaseBadge(
                      tone: tone,
                      shape: reason == null
                          ? JournalShape.clover
                          : JournalShape.softCookie,
                      child: Icon(
                        reason == null
                            ? Icons.wb_sunny_outlined
                            : Icons.event_outlined,
                        color: tone.bg,
                        size: 24,
                      ),
                    );
                    final title = Semantics(
                      header: true,
                      child: Text(
                        reason == null ? 'Выходной' : 'Возможно, выходной',
                        style: tt.headlineMedium?.copyWith(
                          color: tone.fg,
                          height: 1.1,
                          fontWeight: JournalType.heading,
                        ),
                      ),
                    );
                    final caption = Text(
                      _caption,
                      style: tt.labelLarge?.copyWith(color: tone.fg),
                    );
                    final control = IconButton(
                      tooltip: folded
                          ? 'Развернуть карточку'
                          : 'Свернуть карточку',
                      style: IconButton.styleFrom(
                        backgroundColor: tone.fg.withValues(alpha: .09),
                        foregroundColor: tone.fg,
                      ),
                      icon: Transform.rotate(
                        angle: (1 - open) * math.pi,
                        child: const Icon(
                          Icons.keyboard_double_arrow_up_rounded,
                        ),
                      ),
                      onPressed: () {
                        Haptics.selection();
                        store.setDayCardFolded(!folded);
                      },
                    );
                    if (compactWidth) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(children: [badge, const Spacer(), control]),
                          const SizedBox(height: JournalLayout.space2),
                          caption,
                          const SizedBox(height: JournalLayout.space1),
                          title,
                        ],
                      );
                    }
                    return Row(
                      children: [
                        badge,
                        const SizedBox(width: JournalLayout.space3),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              caption,
                              const SizedBox(height: JournalLayout.space1),
                              title,
                            ],
                          ),
                        ),
                        const SizedBox(width: JournalLayout.space2),
                        control,
                      ],
                    );
                  },
                ),
                HomeReveal(
                  amount: open,
                  opacity: homeExpandedOpacity(open),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const SizedBox(height: JournalLayout.space3),
                      HomeHeroReading(
                        key: const ValueKey('home-rest-reading'),
                        tone: tone,
                        motif: reason == null
                            ? HomeHeroMotif.sun
                            : HomeHeroMotif.horizon,
                        caption: reason == null
                            ? 'Занятий сегодня нет.'
                            : showNote && note != null
                            ? note!
                            : reason == RestReason.possible
                            ? 'После 16:00 по Минску проверьте расписание ещё раз.'
                            : 'Если колледж опубликует пары, они появятся здесь после обновления.',
                      ),
                      if (reason == null && showNote && note != null)
                        Text(
                          note!,
                          style: tt.bodySmall?.copyWith(color: tone.fg),
                        ),
                    ],
                  ),
                ),
                SizedBox(height: JournalLayout.space2 + 4 * open),
                _DayNoteAction(
                  tone: tone,
                  metricsJoin: metrics != null ? open : 0,
                  editing: store.markFor(date, 0) != null,
                  onPressed: () => showRestDayMarkMenu(context, date),
                ),
              ],
            ),
          ),
          Padding(
            padding: const JournalInsets.symmetric(horizontal: 16),
            child: Column(
              children: [
                if (compactMetrics != null)
                  HomeReveal(
                    amount: 1 - open,
                    opacity: homeCompactOpacity(open),
                    child: Padding(
                      padding: const JournalInsets.only(top: 12),
                      child: compactMetrics,
                    ),
                  ),
                HomeReveal(
                  amount: open,
                  child: Column(
                    children: [
                      if (next != null) ...[
                        const SizedBox(height: 16),
                        SegmentCard(
                          index: 0,
                          count: 1,
                          appear: false,
                          onTap: () => openDay(next.date),
                          child: JournalRow(
                            leading: IconBox(
                              icon: Icons.calendar_today_rounded,
                              tone: neutralTone(context),
                            ),
                            title:
                                'Дальше: ${relativeDay(next.date).toLowerCase()}',
                            subtitle:
                                '${shortDate(next.date)} · ${pairsText(next.slots.length)}',
                            trailing: CookieIcon(
                              icon: Icons.chevron_right_rounded,
                              size: 40,
                              bg: cs.surfaceContainerHigh,
                              fg: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                      if (pairs != 0 || hours != 0) ...[
                        const SizedBox(height: 8),
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: _RecapTile(
                                label: 'Пары за неделю',
                                value: '$pairs',
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _RecapTile(
                                label: 'Пропущено',
                                value: hours == 0
                                    ? 'без пропусков'
                                    : hoursText(hours),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// A solid native Material action aligned with the metrics strip, not a
/// floating pill. Flutter owns the inkwell, focus, state layers and semantics.
class _DayNoteAction extends StatelessWidget {
  const _DayNoteAction({
    required this.tone,
    required this.metricsJoin,
    required this.editing,
    required this.onPressed,
  });
  final Tone tone;
  final double metricsJoin;
  final bool editing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => FilledButton.icon(
    key: const ValueKey('home-rest-note-action'),
    style: FilledButton.styleFrom(
      minimumSize: const Size(48, 48),
      visualDensity: VisualDensity.standard,
      tapTargetSize: MaterialTapTargetSize.padded,
      foregroundColor: tone.bg,
      backgroundColor: tone.fg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: const Radius.circular(24),
          bottom: Radius.circular(24 - 14 * metricsJoin),
        ),
      ),
      padding: const JournalInsets.symmetric(horizontal: 16, vertical: 10),
      backgroundBuilder: (context, _, content) => LayoutBuilder(
        builder: (context, box) {
          // Leave the native icon and scalable label on the original solid ink.
          // In a narrow accessibility layout the decorative band can disappear.
          final measure = TextPainter(
            text: TextSpan(
              text: editing ? 'Изменить пометку' : 'Добавить пометку',
              style:
                  Theme.of(context).filledButtonTheme.style?.textStyle
                      ?.resolve({}) ??
                  context.tt.labelLarge,
            ),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            locale: Localizations.maybeLocaleOf(context),
          )..layout();
          // 20-dp glyph, an 8-dp native gap and 16-dp breathing room.
          final width = ((box.maxWidth - measure.width - 28) / 2 - 16)
              .clamp(0.0, 52.0)
              .toDouble();
          measure.dispose();
          return Stack(
            fit: StackFit.passthrough,
            children: [
              if (width > 0)
                PositionedDirectional(
                  end: 0,
                  top: 0,
                  bottom: 0,
                  width: width,
                  child: IgnorePointer(
                    child: ExcludeSemantics(
                      child: ClipRect(
                        key: const ValueKey('home-note-ornament-clip'),
                        child: Stack(
                          children: [
                            PositionedDirectional(
                              end: -11,
                              bottom: -13,
                              width: 61,
                              height: 52,
                              child: CustomPaint(
                                key: const ValueKey('home-note-background-art'),
                                painter: HomeMetricDetail(
                                  1,
                                  tone.bg.withValues(alpha: .13),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (content != null) content,
            ],
          );
        },
      ),
    ),
    onPressed: onPressed,
    icon: Icon(
      editing ? Icons.edit_note_rounded : Icons.bookmark_add_outlined,
      size: 20,
    ),
    label: Text(editing ? 'Изменить пометку' : 'Добавить пометку'),
  );
}

class _RecapTile extends StatelessWidget {
  const _RecapTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const JournalInsets.all(16),
    decoration: BoxDecoration(
      color: context.cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(JournalLayout.shapeL),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: context.tt.labelMedium?.copyWith(
            color: context.cs.onSurfaceVariant,
          ),
        ),
        Text(value, style: context.tt.titleMedium),
      ],
    ),
  );
}
