import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../kit/animation/motion.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import 'marks.dart';

/// Единая выразительная карточка выходного для главной и расписания.
/// Сохраняет один главный геройский момент из референсов и не показывает
/// диагностическую сетевую причину, если день определён календарным правилом.
class RestDayHero extends StatefulWidget {
  const RestDayHero({
    super.key,
    required this.date,
    required this.store,
    required this.onJump,
    this.reason,
    this.note,
    this.showNote = false,
    this.header,
    this.footer,
    this.recap = true,
  });

  final DateTime date;
  final AppStore store;
  final ValueChanged<DateTime> onJump;
  final RestReason? reason;
  final String? note;
  final bool showNote;
  final Widget Function(Color fg)? header;
  final Widget? footer;
  final bool recap;

  @override
  State<RestDayHero> createState() => _RestDayHeroState();
}

class _RestDayHeroState extends State<RestDayHero> with SingleTickerProviderStateMixin {
  late final AnimationController _rotation = AnimationController(vsync: this, duration: Motion.restDayRotation);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion) {
      _rotation.stop();
    } else if (!_rotation.isAnimating) {
      _rotation.repeat();
    }
  }

  @override
  void dispose() {
    _rotation.dispose();
    super.dispose();
  }

  DaySchedule? _nextStudyDay() {
    for (var k = 1; k <= 8; k++) {
      final schedule = widget.store.cachedSchedule(widget.store.settings.group, addDays(widget.date, k));
      if (schedule != null && schedule.slots.isNotEmpty) return schedule;
    }
    return null;
  }

  String get _subtitle => switch (widget.reason) {
    RestReason.sunday => 'Воскресенье · пар нет',
    RestReason.saturdayNoLessons => 'Суббота · пар нет',
    RestReason.deadline => 'Расписание не опубликовано',
    null => 'Пар нет · можно отдохнуть',
  };

  @override
  Widget build(BuildContext context) {
    final accents = context.accents;
    final tone = accents.tertiary;
    final next = _nextStudyDay();
    final icon = widget.reason == RestReason.saturdayNoLessons ? Icons.wb_twilight_rounded : Icons.wb_sunny_rounded;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: tone.bg,
          clipBehavior: Clip.antiAlias,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(JournalLayout.shapeXxl)),
          child: Stack(
            children: [
              Positioned(
                top: -54,
                right: -56,
                child: RepaintBoundary(
                  child: AnimatedBuilder(
                    animation: _rotation,
                    builder: (context, child) => Transform.rotate(angle: _rotation.value * 6.28318, child: child),
                    child: Container(
                      width: 220,
                      height: 220,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: accents.sun.bg.withValues(alpha: .72),
                        shape: expressiveShape(JournalShape.sunny),
                      ),
                      child: Icon(icon, size: 72, color: accents.sun.fg),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const JournalInsets.all(24),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.header != null) ...[widget.header!(tone.fg), const SizedBox(height: 20)],
                    Text(
                      'Выходной',
                      style: context.tt.displayLarge?.copyWith(color: tone.fg, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 4),
                    Text(_subtitle, style: context.tt.titleMedium?.copyWith(color: tone.fg.withValues(alpha: .86))),
                    if (widget.showNote && widget.note != null) ...[
                      const SizedBox(height: 8),
                      Text(widget.note!, style: context.tt.bodySmall?.copyWith(color: tone.fg.withValues(alpha: .78))),
                    ],
                    const SizedBox(height: 20),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: FilledButton.tonalIcon(
                        onPressed: () => showRestDayMarkMenu(context, widget.date),
                        icon: const Icon(Icons.bookmark_add_outlined),
                        label: Text(
                          widget.store.markFor(widget.date, 0) == null ? 'Добавить пометку' : 'Изменить пометку',
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (next != null) ...[
          const SizedBox(height: JournalLayout.itemGap),
          Material(
            color: accents.primary.bg,
            borderRadius: BorderRadius.circular(JournalLayout.shapeXl),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => widget.onJump(next.date),
              child: Padding(
                padding: const JournalInsets.all(JournalLayout.cardPad),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Дальше: ${relativeDay(next.date).toLowerCase()}',
                            style: context.tt.titleMedium?.copyWith(
                              color: accents.primary.fg,
                              fontWeight: JournalType.emphasis,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${shortDate(next.date)} · ${pairsText(next.slots.length)}',
                            style: context.tt.bodyMedium?.copyWith(color: accents.primary.fg.withValues(alpha: .82)),
                          ),
                        ],
                      ),
                    ),
                    IconButton.filledTonal(
                      onPressed: () => widget.onJump(next.date),
                      icon: const Icon(Icons.arrow_forward_rounded),
                      tooltip: 'Открыть расписание',
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
        if (widget.recap) _recap(context),
        if (widget.footer != null) ...[const SizedBox(height: JournalLayout.itemGap), widget.footer!],
      ],
    );
  }

  Widget _recap(BuildContext context) {
    final from = addDays(widget.date, -6);
    var pairs = 0;
    for (var k = 0; k < 7; k++) {
      pairs += widget.store.cachedSchedule(widget.store.settings.group, addDays(from, k))?.slots.length ?? 0;
    }
    var hours = 0;
    for (final absence in widget.store.absences) {
      final date = dateOnly(absence.date);
      if (!date.isBefore(from) && !date.isAfter(widget.date)) hours += absence.hours;
    }
    if (pairs == 0 && hours == 0) return const SizedBox.shrink();
    final tone = hours > 0 ? context.accents.rose : context.accents.mint;
    return Padding(
      padding: const JournalInsets.only(top: JournalLayout.itemGap),
      child: Row(
        children: [
          Expanded(
            child: _SummaryTile(label: 'Пары за неделю', value: '$pairs', tone: context.accents.secondary),
          ),
          const SizedBox(width: JournalLayout.itemGap),
          Expanded(
            child: _SummaryTile(label: 'Пропущено', value: hours == 0 ? 'без пропусков' : hoursText(hours), tone: tone),
          ),
        ],
      ),
    );
  }
}

class _SummaryTile extends StatelessWidget {
  const _SummaryTile({required this.label, required this.value, required this.tone});
  final String label;
  final String value;
  final Accent tone;

  @override
  Widget build(BuildContext context) => Container(
    padding: const JournalInsets.all(JournalLayout.cardPad),
    decoration: ShapeDecoration(color: tone.bg, shape: expressiveShape(JournalShape.cookie)),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: context.tt.titleLarge?.copyWith(color: tone.fg, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(label, style: context.tt.labelMedium?.copyWith(color: tone.fg.withValues(alpha: .82))),
      ],
    ),
  );
}
