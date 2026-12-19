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
    RestReason.sunday => 'Воскресенье · пар нет',
    RestReason.saturdayNoLessons => 'Суббота · пар нет',
    RestReason.deadline => 'Расписание пока не опубликовано',
    RestReason.possible => 'Ждём публикацию расписания',
    null => 'Пар нет · можно отдохнуть',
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroSurface(
          revision: (date, reason, note, showNote),
          tone: tone,
          compact: folded,
          header: header,
          footer: !folded ? metrics?.call(tone, false) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: tone.fg,
                      shape: expressiveShape(JournalShape.clover),
                    ),
                    child: Icon(Icons.remove_rounded, color: tone.bg, size: 28),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _caption,
                          style: tt.labelMedium?.copyWith(color: tone.fg),
                        ),
                        Text(
                          reason == RestReason.possible
                              ? 'Возможно, выходной'
                              : 'Выходной',
                          style: tt.headlineMedium?.copyWith(color: tone.fg),
                        ),
                        if (!folded &&
                            reason != null &&
                            reason != RestReason.possible &&
                            reason != RestReason.deadline)
                          Text(
                            'Занятий нет — можно отдохнуть',
                            style: tt.bodyMedium?.copyWith(color: tone.fg),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: folded
                        ? 'Развернуть карточку'
                        : 'Свернуть карточку',
                    style: IconButton.styleFrom(
                      backgroundColor: tone.fg.withValues(alpha: .09),
                      foregroundColor: tone.fg,
                    ),
                    icon: Icon(
                      folded
                          ? Icons.keyboard_double_arrow_down_rounded
                          : Icons.keyboard_double_arrow_up_rounded,
                    ),
                    onPressed: () {
                      Haptics.selection();
                      store.setDayCardFolded(!folded);
                    },
                  ),
                ],
              ),
              if (!folded) ...[
                const SizedBox(height: 8),
                LayoutBuilder(
                  builder: (context, box) => Row(
                    children: [
                      Text(
                        '0',
                        style: JournalType.countdown.copyWith(
                          color: tone.fg,
                          fontSize: box.maxWidth < 270
                              ? 88
                              : JournalType.countdown.fontSize,
                        ),
                        textScaler: TextScaler.noScaling,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'пар\nсегодня занятий нет',
                          style: tt.titleMedium?.copyWith(color: tone.fg),
                        ),
                      ),
                    ],
                  ),
                ),
                if (showNote && note != null)
                  Text(note!, style: tt.bodySmall?.copyWith(color: tone.fg)),
                const SizedBox(height: 12),
                Text('Ход дня', style: tt.labelLarge?.copyWith(color: tone.fg)),
              ],
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: tone.fg,
                    foregroundColor: tone.bg,
                  ),
                  onPressed: () => showRestDayMarkMenu(context, date),
                  icon: const Icon(Icons.bookmark_border_rounded),
                  label: Text(
                    store.markFor(date, 0) == null
                        ? 'Добавить пометку'
                        : 'Изменить пометку',
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const JournalInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              if (folded && metrics != null) ...[
                const SizedBox(height: 12),
                metrics!(tone, false),
              ],
              if (!folded && next != null) ...[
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
              if (!folded && (pairs != 0 || hours != 0)) ...[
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
                        value: hours == 0 ? 'без пропусков' : hoursText(hours),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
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
