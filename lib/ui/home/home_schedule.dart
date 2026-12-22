part of 'home_page.dart';

/// One published day, never a placeholder for every date in the week.
class _HomeSchedule extends StatelessWidget {
  const _HomeSchedule({
    required this.store,
    required this.day,
    required this.current,
    required this.showToday,
    required this.showNext,
    required this.clock,
    required this.onDay,
  });

  final AppStore store;
  final DateTime day;
  final DayState? current;
  final bool showToday, showNext;
  final ValueNotifier<DateTime> clock;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final group = store.settings.group;
    final cached = store.cachedSchedule(group, day);
    final observed = current?.schedule;
    final today =
        observed != null &&
            observed.group == group &&
            sameDay(observed.date, day) &&
            (cached == null || observed.fetchedAt.isAfter(cached.fetchedAt))
        ? observed
        : cached;
    // Old imports can contain an empty entry list. LessonDetails expects an
    // actual subject, so never present such a placeholder as an openable pair.
    bool valid(LessonSlot slot) =>
        slot.number >= 1 && slot.number <= kMaxPairs && slot.entries.isNotEmpty;
    DaySchedule? target = showToday && today?.slots.any(valid) == true
        ? today
        : null;
    if (target == null && showNext) {
      // Seven indexed lookups, no new requests or scan of the history.
      for (var offset = 1; offset <= 7; offset++) {
        final next = store.cachedSchedule(group, addDays(day, offset));
        if (next != null && next.slots.any(valid)) {
          target = next;
          break;
        }
      }
    }
    if (target == null) {
      final status = current?.status;
      final confirmedFree =
          showToday &&
          (today?.slots.isEmpty == true ||
              (status == DayStatus.dayOff && current?.reason == null));
      final text = confirmedFree
          ? 'Сегодня без пар'
          : !showToday
          ? 'Расписания пока нет'
          : switch (status) {
              null => 'Проверяем расписание…',
              DayStatus.error ||
              DayStatus.offline => 'Нет сохранённого расписания',
              _ => 'Расписания пока нет',
            };
      return SegmentCard(
        key: const ValueKey('home-schedule-empty'),
        index: 0,
        count: 1,
        appear: false,
        color: journalGroupRow(context.cs),
        borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
        child: Padding(
          padding: const JournalInsets.symmetric(horizontal: 20, vertical: 16),
          child: Text(text, style: context.tt.titleMedium),
        ),
      );
    }

    final date = target.date;
    final isToday = sameDay(date, day);
    final label = isToday
        ? 'Сегодня · ${shortDate(date)}'
        : sameDay(date, addDays(day, 1))
        ? 'Завтра · ${shortDate(date)}'
        : longDate(date);
    final slots = target.slots.where(valid).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final darker = darkerLessons(slots);
    final bells = store.bellProfileFor(date);
    Widget cards(int? minute) {
      int? nextNumber;
      int? firstStart;
      if (minute != null) {
        for (final slot in slots) {
          final start = bells[slot.number]?.start;
          if (start != null &&
              start > minute &&
              (firstStart == null || start < firstStart)) {
            firstStart = start;
            nextNumber = slot.number;
          }
        }
      }
      return Column(
        key: ValueKey((group, ymd(date))),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, slot) in slots.indexed) ...[
            if (i > 0) const SizedBox(height: JournalLayout.groupGap),
            LessonCard(
              key: ValueKey('home-schedule-lesson-${slot.number}'),
              date: date,
              slot: slot,
              store: store,
              minute: minute,
              next: nextNumber == slot.number,
              darker: darker.contains(slot.number),
              borderRadius: segmentRadius(
                i,
                slots.length,
                outer: JournalLayout.tileRadius,
                inner: JournalLayout.gap,
              ),
            ),
          ],
        ],
      );
    }

    final warning = current?.fromCache == true && current?.note != null;
    return Column(
      key: const ValueKey('home-schedule-day'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          label,
          key: const ValueKey('home-schedule-open-day'),
          top: 0,
          trailing: 'Открыть день',
          onTap: () => onDay(date),
        ),
        if (isToday && !warning)
          ValueListenableBuilder<DateTime>(
            valueListenable: clock,
            builder: (_, now, _) => cards(now.hour * 60 + now.minute),
          )
        else
          cards(null),
      ],
    );
  }
}
