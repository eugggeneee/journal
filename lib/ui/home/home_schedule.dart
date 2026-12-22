part of 'home_page.dart';

/// One calendar day in Minsk: never substitute today or the next cached day.
class _HomeSchedule extends StatefulWidget {
  const _HomeSchedule({
    super.key,
    required this.group,
    required this.date,
    required this.onDay,
  });

  final String group;
  final DateTime date;
  final ValueChanged<DateTime> onDay;

  @override
  State<_HomeSchedule> createState() => _HomeScheduleState();
}

class _HomeScheduleState extends State<_HomeSchedule> {
  (String, DateTime)? _identity;
  DayState? _state;
  int _request = 0;
  bool _checking = false;
  late DateTime _sampled = journalNow();

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _bind();
  }

  @override
  void didUpdateWidget(_HomeSchedule oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bind();
  }

  void _bind() {
    final identity = (widget.group, widget.date);
    if (_identity == identity) return;
    _identity = identity;
    _sampled = journalNow();
    _state = null;
    _checking = false;
    unawaited(load());
  }

  void clockChanged(DateTime now, {required bool resumed}) {
    final crossed = crossedPublicationBoundary(widget.date, _sampled, now);
    _sampled = now;
    if (!(resumed || crossed) || _state?.schedule != null || _checking) return;
    final store = StoreScope.of(context);
    if (store.settings.autoRefresh || store.checkSchedule) unawaited(load());
  }

  Future<void> load({bool force = false}) async {
    final revision = ++_request;
    final repo = StoreScope.repoOf(context);
    if (force) setState(() => _checking = true);
    final state = await repo
        .load(widget.date, force: force)
        .catchError((_) => const DayState(DayStatus.error));
    if (!mounted || revision != _request) return;
    setState(() {
      _state = state;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final date = widget.date;
    var state = displayedScheduleDay(store, date, _state);
    final schedule = state?.schedule;
    final slots = [
      for (final slot in schedule?.slots ?? const <LessonSlot>[])
        if (slot.number >= 1 &&
            slot.number <= kMaxPairs &&
            slot.entries.isNotEmpty)
          slot,
    ]..sort((a, b) => a.number.compareTo(b.number));
    if (state?.status == DayStatus.ok &&
        (schedule == null || (schedule.slots.isNotEmpty && slots.isEmpty))) {
      // A malformed old import is not evidence that the day is free.
      state = const DayState(
        DayStatus.error,
        note: 'Не удалось прочитать пары на эту дату.',
      );
    }
    final label = 'Завтра · ${shortDate(date)}';
    final progress = LinearProgressIndicator(
      semanticsLabel: 'Проверяем расписание',
      value: context.reduceMotion ? .5 : null,
      minHeight: 2,
    );
    if (state?.status != DayStatus.ok || slots.isEmpty) {
      final copy = scheduleDayCopy(state, widget.group);
      return SegmentCard(
        key: const ValueKey('home-schedule-empty'),
        index: 0,
        count: 1,
        appear: false,
        color: journalGroupRow(context.cs),
        borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
        child: Padding(
          padding: const JournalInsets.symmetric(horizontal: 20, vertical: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: context.tt.labelLarge),
              const SizedBox(height: 4),
              if (copy.eyebrow case final eyebrow?)
                Text(eyebrow, style: context.tt.bodySmall),
              Text(copy.title, style: context.tt.titleMedium),
              if (state?.showNote == true || state?.status == DayStatus.error)
                Text(copy.message, style: context.tt.bodySmall),
              if ((state?.fromCache == true ? state?.note : null)
                  case final String note)
                Text(note, style: context.tt.bodySmall),
              if (state?.status == DayStatus.noGroup)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: () => openGroupPicker(context),
                    child: const Text('Сменить группу'),
                  ),
                )
              else if (state?.status == DayStatus.notPublished ||
                  state?.status == DayStatus.offline ||
                  state?.status == DayStatus.error)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _checking ? null : () => load(force: true),
                    child: Text(
                      state?.status == DayStatus.notPublished
                          ? 'Проверить снова'
                          : 'Повторить',
                    ),
                  ),
                ),
              if (_checking || state == null) progress,
            ],
          ),
        ),
      );
    }
    final darker = darkerLessons(slots);
    return Column(
      key: const ValueKey('home-schedule-day'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          label,
          key: const ValueKey('home-schedule-open-day'),
          top: 0,
          trailing: 'Открыть день',
          onTap: () => widget.onDay(date),
        ),
        if (_checking) progress,
        if ((state?.fromCache == true ? state?.note : null)
            case final String note)
          Text(note, style: context.tt.bodySmall),
        for (final (i, slot) in slots.indexed) ...[
          if (i > 0) const SizedBox(height: JournalLayout.groupGap),
          LessonCard(
            key: ValueKey('home-schedule-lesson-${slot.number}'),
            date: date,
            slot: slot,
            store: store,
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
}
