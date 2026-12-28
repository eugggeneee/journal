import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../grades/grade_sheet.dart';
import '../schedule/marks.dart';
import 'hero_surface.dart';
import 'home_actions.dart';
import 'home_fold.dart';
import 'home_metric_track.dart';
import 'hero_emblem.dart';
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
    this.viewportHeight,
  });
  final DateTime date;
  final AppStore store;
  final ValueChanged<DateTime> openDay;
  final Widget Function(Color) header;
  final RestReason? reason;
  final bool showNote;
  final String? note;
  final DayMetrics Function(Tone, bool)? metrics;
  final double? viewportHeight;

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
    final dateHeader = header(tone.fg);
    final dense = homeCompactMetrics(
      context,
      viewportHeight ?? MediaQuery.sizeOf(context).height,
    );
    final insideMetrics = metrics?.call(tone, dense);
    final outsideMetrics = metrics?.call(tone, false);
    final summary = LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context);
        final compactWidth =
            box.maxWidth < scale.scale(240) ||
            (box.maxWidth < 420 && scale.scale(1) >= 1.5);
        final badge = HomePhaseBadge(
          tone: tone,
          shape: reason == null ? JournalShape.clover : JournalShape.softCookie,
          child: Icon(
            reason == null
                ? Icons.wb_sunny_outlined
                : Icons.wb_twilight_rounded,
            color: tone.bg,
            size: 24,
          ),
        );
        final title = Semantics(
          header: true,
          child: Text(
            reason == null ? 'Выходной' : 'Возможно, выходной',
            style: (compactWidth ? tt.titleLarge : tt.headlineMedium)?.copyWith(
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
          tooltip: folded ? 'Развернуть карточку' : 'Свернуть карточку',
          style: IconButton.styleFrom(
            backgroundColor: tone.fg.withValues(alpha: .09),
            foregroundColor: tone.fg,
            visualDensity: VisualDensity.standard,
            tapTargetSize: MaterialTapTargetSize.padded,
          ),
          icon: const HomeFoldChevron(useDownGlyph: false),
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
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Row(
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
                ],
              ),
            ),
            const SizedBox(width: JournalLayout.space2),
            control,
          ],
        );
      },
    );
    final readingCaption = reason == null
        ? 'Занятий сегодня нет.'
        : showNote && note != null
        ? note!
        : reason == RestReason.possible
        ? 'Проверьте расписание после 16:00 по Минску.'
        : reason == RestReason.deadline
        ? 'Если колледж опубликует пары, они появятся здесь после обновления.'
        : 'Если появятся пары, они отобразятся после обновления.';
    final compactCaption = switch (reason) {
      null => 'Занятий сегодня нет.',
      RestReason.possible => 'Проверьте после 16:00 по Минску.',
      RestReason.deadline => 'Публикация ещё может появиться.',
      _ => 'Пары не подтверждены.',
    };
    Widget reading(double open) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: JournalLayout.space3),
        HomeHeroStatusReading(
          key: const ValueKey('home-rest-reading'),
          tone: tone,
          kind: reason == null
              ? HomeHeroEmblemKind.confirmedRest
              : HomeHeroEmblemKind.possibleRest,
          caption: readingCaption,
          compactCaption: compactCaption,
          expansion: open,
          statusLabel: reason == null ? 'Подтверждено' : 'Не подтверждено',
        ),
        if (reason == null && showNote && note != null)
          HomeFoldReveal(
            amount: open,
            child: Padding(
              padding: const JournalInsets.only(top: JournalLayout.space2),
              child: Text(note!, style: tt.bodySmall?.copyWith(color: tone.fg)),
            ),
          ),
      ],
    );
    final actions = HomeQuickActions(
      key: const ValueKey('home-rest-actions'),
      noteKey: const ValueKey('home-rest-note-action'),
      actions: [
        (Icons.star_outline_rounded, 'Отметка', () => showGradeSheet(context)),
        (
          Icons.edit_outlined,
          'Пометка',
          () => showRestDayMarkMenu(context, date),
        ),
      ],
    );
    final followUp = Column(
      children: [
        if (next != null) ...[
          const SizedBox(height: 16),
          SegmentCard(
            index: 0,
            count: 1,
            onTap: () => openDay(next.date),
            child: JournalRow(
              leading: IconBox(
                icon: Icons.calendar_today_rounded,
                tone: neutralTone(context),
              ),
              title: 'Дальше: ${relativeDay(next.date).toLowerCase()}',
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
                child: _RecapTile(label: 'Пары за неделю', value: '$pairs'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _RecapTile(
                  label: 'Пропущено',
                  value: hours == 0 ? 'без пропусков' : hoursText(hours),
                ),
              ),
            ],
          ),
        ],
      ],
    );
    return HomeFold(
      folded: folded,
      builder: (open) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeMetricTrack(
            open: open,
            innerGap: dense ? JournalLayout.space2 : JournalLayout.space3,
            bottomInset: dense ? 8 : 12 + 4 * open,
            inside: insideMetrics,
            outside: outsideMetrics,
            hero: (slot) => HeroSurface(
              revision: (date, reason, note, showNote),
              tone: tone,
              expansion: open,
              lessonLayout: true,
              tight: dense,
              header: dateHeader,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  summary,
                  reading(open),
                  if (slot != null) ClipRect(child: slot),
                ],
              ),
            ),
          ),
          Padding(
            padding: const JournalInsets.symmetric(
              horizontal: JournalLayout.inset,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                const SizedBox(height: JournalLayout.space4),
                actions,
                HomeFoldReveal(amount: open, child: followUp),
              ],
            ),
          ),
        ],
      ),
    );
  }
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
