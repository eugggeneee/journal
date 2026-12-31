import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../../logic/schedule/day_rules.dart';
import '../../logic/schedule/schedule_service.dart';
import '../../logic/schedule/schedule_validation.dart';
import '../app/scope.dart';
import '../kit/animation/visible_clock.dart';
import '../kit/components/shapes.dart';
import '../kit/components/matte_chrome.dart';
import '../kit/components/widgets.dart' show segmentRadius;
import '../kit/foundation/journal_theme.dart';
import 'day_presentation.dart';
import 'lesson_labels.dart';
import 'lesson_sheet.dart';
import 'marks.dart';
import 'week_agenda_reveal.dart';
import 'week_swipe.dart';

/// Вертикальная лента: порядок пар задаёт расписание, время — профиль конкретного дня.
class WeekView extends StatefulWidget {
  const WeekView({
    super.key,
    required this.refresh,
    required this.selected,
    required this.onShift,
    required this.onOpenDay,
  });
  final DateTime selected;
  final int refresh;
  final ValueChanged<int> onShift;
  final ValueChanged<DateTime> onOpenDay;
  @override
  State<WeekView> createState() => _WeekViewState();
}

class _WeekViewState extends State<WeekView> with VisibleClock<WeekView> {
  final _states = <DateTime, DayState>{};
  final _scroll = ScrollController();
  final _viewportKey = GlobalKey();
  final _dateKeys = <DateTime, GlobalKey>{};
  final _open = <DateTime>{};
  bool _keepSelectionVisible = true;
  bool _selectionCheckScheduled = false;

  void _toggle(DateTime date) {
    _keepSelectionVisible = false;
    setState(() => _open.contains(date) ? _open.remove(date) : _open.add(date));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _locateSelection() {
    if (!_keepSelectionVisible || _selectionCheckScheduled) return;
    _selectionCheckScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _selectionCheckScheduled = false;
      if (!mounted || !_keepSelectionVisible || !_scroll.hasClients) return;
      final date = dateOnly(widget.selected);
      final ctx = _dateKeys[date]?.currentContext;
      final header = ctx?.findRenderObject();
      final frame = _viewportKey.currentContext?.findRenderObject();
      if (ctx == null ||
          header is! RenderBox ||
          frame is! RenderBox ||
          !header.hasSize ||
          !frame.hasSize)
        return;
      final y = header.localToGlobal(Offset.zero, ancestor: frame).dy;
      final visibleHeight =
          frame.size.height - CoreChromeScope.bottomInsetOf(context);
      if (y < 0 || y + header.size.height > visibleHeight) {
        _scroll.position.ensureVisible(
          header,
          alignment: .06,
          duration: Duration.zero,
        );
      }
    });
  }

  (DateTime, String, int, ScheduleRepo)? _request;
  late DateTime _clock = journalNow();
  static int _minuteOf(DateTime time) => time.hour * 60 + time.minute;
  int _generation = 0;
  DateTime get monday => addDays(widget.selected, 1 - widget.selected.weekday);
  int get _dayCount => math.min(7, dayDiff(lastJournalDay, monday) + 1);

  @override
  Duration? nextClockTick(DateTime now) {
    final day = dayDiff(minskClock(now), monday);
    return day >= -1 && day < 7 ? nextDeviceMinuteTick(now) : null;
  }

  @override
  void onVisibleClock(DateTime now, {required bool resumed}) {
    if (_request != null) {
      final store = StoreScope.of(context);
      final tomorrow = addDays(dateOnly(minskClock(now)), 1);
      if ((store.settings.autoRefresh || store.checkSchedule) &&
          dayDiff(tomorrow, monday) >= 0 &&
          dayDiff(tomorrow, monday) < 7 &&
          crossedPublicationBoundary(tomorrow, _clock, now)) {
        final generation = _generation;
        StoreScope.repoOf(context).load(tomorrow).then((state) {
          if (mounted && generation == _generation)
            setState(() => _states[tomorrow] = state);
        }, onError: (Object _) {});
      }
    }
    final previous = minskClock(_clock);
    final current = minskClock(now);
    _clock = now;
    final before = _minuteOf(previous);
    final after = _minuteOf(current);
    if (sameDay(previous, current) && before == after) return;
    // Only a new school day or a change in the active lessons affects cells.
    int phase(BellSlot bell, int minute) {
      if (minute < bell.start || minute >= bell.end) return 0;
      if (bell.hasBreak &&
          minute >= bell.breakStart! &&
          minute < bell.breakEnd!)
        return 2;
      return 1;
    }

    if (!sameDay(previous, current) ||
        StoreScope.of(context)
            .bellProfileFor(dateOnly(current))
            .slots
            .values
            .any((bell) => phase(bell, before) != phase(bell, after))) {
      setState(() {});
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _load();
  }

  @override
  void didUpdateWidget(WeekView old) {
    super.didUpdateWidget(old);
    _load();
    if (!sameDay(old.selected, widget.selected)) {
      _open.add(dateOnly(widget.selected));
      _keepSelectionVisible = true;
      _locateSelection();
    }
  }

  void _load() {
    final store = StoreScope.of(context);
    final repo = StoreScope.repoOf(context);
    final key = (monday, store.settings.group, widget.refresh, repo);
    if (_request == key) return;
    final previous = _request;
    final force = previous != null && previous.$3 != widget.refresh;
    final generation = ++_generation;
    _request = key;
    // Refreshing the visible week keeps the rendered agenda rows and disclosure state in
    // place. A different week or group must never show the previous lessons.
    if (previous?.$1 != key.$1 ||
        previous?.$2 != key.$2 ||
        previous?.$4 != repo) {
      _states.clear();
      _dateKeys.clear();
      _keepSelectionVisible = true;
      _open
        ..clear()
        ..add(dateOnly(widget.selected));
      if (widget.selected.weekday < _dayCount)
        _open.add(addDays(widget.selected, 1));
      _locateSelection();
    }
    for (var i = 0, count = _dayCount; i < count; i++) {
      final date = addDays(monday, i);
      final cache = store.cachedSchedule(store.settings.group, date);
      if (cache != null && !_states.containsKey(date))
        _states[date] = DayState(
          DayStatus.ok,
          schedule: cache,
          fromCache: true,
        );
      repo
          .load(date, force: force)
          .catchError((_) => const DayState(DayStatus.error))
          .then((state) {
            if (!mounted || generation != _generation) return;
            _states[date] = state;
            if (visibleClockActive) {
              setState(() {});
              _locateSelection();
            }
          });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final today = minskClock(_clock);
    final canGoBack = monday.isAfter(firstJournalDay);
    final canGoForward = !addDays(monday, 7).isAfter(lastJournalDay);
    void shift(int direction) {
      if (direction < 0 ? canGoBack : canGoForward) widget.onShift(direction);
    }

    final cs = context.cs;
    return WeekSwipe(
      onShift: shift,
      header: Padding(
        padding: const JournalInsets.fromLTRB(16, 0, 12, 4),
        child: Row(
          children: [
            Expanded(
              child: Semantics(
                header: true,
                child: Text(
                  'Лента недели',
                  style: context.tt.titleMedium?.copyWith(
                    fontWeight: JournalType.heading,
                  ),
                ),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Предыдущая неделя',
              onPressed: canGoBack ? () => shift(-1) : null,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            const SizedBox(width: 4),
            IconButton.filledTonal(
              tooltip: 'Следующая неделя',
              onPressed: canGoForward ? () => shift(1) : null,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ),
      agenda: SizedBox(
        key: _viewportKey,
        child: NotificationListener<UserScrollNotification>(
          onNotification: (notice) {
            if (notice.depth == 0) _keepSelectionVisible = false;
            return false;
          },
          child: SingleChildScrollView(
            key: const ValueKey('weekly-agenda'),
            controller: _scroll,
            padding: JournalInsets.fromLTRB(
              16,
              0,
              16,
              20 +
                  math.max(
                    MediaQuery.paddingOf(context).bottom,
                    CoreChromeScope.bottomInsetOf(context),
                  ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (int i = 0, count = _dayCount; i < count; i++)
                  _section(addDays(monday, i), store, today, cs),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _section(
    DateTime date,
    AppStore store,
    DateTime today,
    ColorScheme cs,
  ) {
    final id = ymd(date);
    var state = displayedScheduleDay(store, date, _states[date]);
    final incoming = state?.schedule;
    if (state?.status == DayStatus.ok &&
        (incoming == null || !validScheduleSlots(incoming.slots))) {
      state = const DayState(
        DayStatus.error,
        note: 'Не удалось подтвердить пары на эту дату.',
      );
    }
    final slots = [
      if (state?.status == DayStatus.ok) ...?state?.schedule?.slots,
    ]..sort((a, b) => a.number.compareTo(b.number));
    final notes = store
        .marksOn(date)
        .where((m) => m.wholeDay || !slots.any((s) => s.number == m.lesson))
        .toList();
    final count = slots.length;
    final copy = scheduleDayCopy(state, store.settings.group);
    final short = switch (state?.status) {
      null => 'Загрузка…',
      DayStatus.notPublished => 'Не опубликовано',
      DayStatus.noGroup => 'Группа не найдена',
      DayStatus.offline => 'Нет сети',
      DayStatus.error => 'Ошибка загрузки',
      _ => copy.title,
    };
    final open = _open.contains(date);
    final isToday = sameDay(date, today);
    final summary = [
      if (isToday) 'Сегодня',
      if (count != 0) pairsText(count) else if (!open) short,
    ].join(' · ');
    final marks = notes
        .map((m) => m.wholeDay ? m.label : '${m.lesson}-я пара · ${m.label}')
        .toList();
    final cached = state?.fromCache == true ? state?.note : null;
    return Padding(
      padding: const JournalInsets.only(top: 10),
      child: WeekAgendaReveal(
        expanded: open,
        headerBuilder: (_, phase, child) =>
            _WeekHeaderPhase(phase: phase, child: child!),
        header: Row(
          key: _dateKeys.putIfAbsent(date, () => GlobalKey()),
          children: [
            Tooltip(
              message: 'Открыть день: ${longDate(date)}',
              excludeFromSemantics: true,
              child: Semantics(
                label: 'Открыть день: ${longDate(date)}',
                button: true,
                excludeSemantics: true,
                onTap: () => widget.onOpenDay(date),
                child: Builder(
                  builder: (context) {
                    final phase = _WeekHeaderPhase.of(context);
                    final ink = isToday
                        ? cs.onPrimary
                        : Color.lerp(
                            cs.onSurfaceVariant,
                            cs.onSecondaryContainer,
                            phase,
                          );
                    return Material(
                      animationDuration: Duration.zero,
                      color: isToday
                          ? cs.primary
                          : Color.lerp(
                              cs.surfaceContainerHigh,
                              cs.secondaryContainer,
                              phase,
                            ),
                      shape: isToday
                          ? expressiveShape(JournalShape.cookie)
                          : ShapeBorder.lerp(
                              expressiveShape(JournalShape.squircle),
                              expressiveShape(JournalShape.softCookie),
                              phase,
                            ),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: ValueKey('week-date-$id'),
                        onTap: () => widget.onOpenDay(date),
                        child: SizedBox.square(
                          dimension: 52,
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${date.day}',
                                style: context.tt.headlineSmall?.copyWith(
                                  fontWeight: JournalType.heading,
                                  color: ink,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                button: true,
                expanded: open,
                header: true,
                label: [
                  longDate(date),
                  if (summary.isNotEmpty) summary,
                  if (cached != null) 'сохранённое расписание',
                ].join(', '),
                excludeSemantics: true,
                onTap: () => _toggle(date),
                child: InkWell(
                  key: ValueKey('week-toggle-$id'),
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => _toggle(date),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 56),
                    child: Padding(
                      padding: const JournalInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  weekdayName(date),
                                  style: context.tt.titleLarge?.copyWith(
                                    fontWeight: JournalType.heading,
                                    color: cs.onSurface,
                                  ),
                                ),
                                if (summary.isNotEmpty)
                                  Text(
                                    summary,
                                    style: context.tt.labelMedium?.copyWith(
                                      color: isToday
                                          ? cs.primary
                                          : cs.onSurfaceVariant,
                                      fontWeight: isToday
                                          ? JournalType.emphasis
                                          : null,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (cached != null)
                            Padding(
                              padding: const JournalInsets.only(right: 4),
                              child: Icon(
                                Icons.cloud_off_outlined,
                                size: 16,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          Builder(
                            builder: (context) => ScheduleDisclosureTurn(
                              phase: _WeekHeaderPhase.of(context),
                              child: Icon(
                                Icons.expand_more_rounded,
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        child: Builder(
          builder: (context) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 6),
              if (cached != null)
                Padding(
                  padding: const JournalInsets.fromLTRB(12, 2, 12, 8),
                  child: Text(
                    cached,
                    style: context.tt.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              if (slots.isEmpty)
                _AgendaNotice(
                  label: short,
                  detail: state == null || state.status == DayStatus.ok
                      ? null
                      : copy.message,
                  icon: switch (state?.status) {
                    DayStatus.offline => Icons.wifi_off_rounded,
                    DayStatus.error => Icons.error_outline_rounded,
                    DayStatus.noGroup => Icons.groups_outlined,
                    DayStatus.dayOff => Icons.weekend_outlined,
                    DayStatus.archiveUnavailable => Icons.history_rounded,
                    _ => Icons.event_note_rounded,
                  },
                  action: () => widget.onOpenDay(date),
                ),
              for (final (j, slot) in slots.indexed)
                Padding(
                  padding: const JournalInsets.only(bottom: 2),
                  child: _AgendaLesson(
                    key: ValueKey('week-lesson-$id-${slot.number}'),
                    date: date,
                    slot: slot,
                    store: store,
                    // An unconfirmed cached day is not a live schedule;
                    // match the daily timeline's neutral presentation.
                    minute: isToday && cached == null ? _minuteOf(today) : null,
                    index: j,
                    count: count,
                  ),
                ),
              for (final (j, label) in marks.indexed)
                Padding(
                  padding: const JournalInsets.only(top: 2),
                  child: _AgendaNotice(
                    label: label,
                    icon: Icons.bookmark_border_rounded,
                    action: () => showMarkSheet(context, date, edit: notes[j]),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// Only the stamp surface and its affordance depend on this phase. A whole
// day's lesson/semantics tree must not rebuild when its paper unfolds.
class _WeekHeaderPhase extends InheritedWidget {
  const _WeekHeaderPhase({required this.phase, required super.child});
  final double phase;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_WeekHeaderPhase>()!.phase;

  @override
  bool updateShouldNotify(_WeekHeaderPhase oldWidget) =>
      phase != oldWidget.phase;
}

class _AgendaNotice extends StatelessWidget {
  const _AgendaNotice({
    required this.label,
    required this.icon,
    required this.action,
    this.detail,
  });
  final String label;
  final String? detail;
  final IconData icon;
  final VoidCallback action;
  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Material(
      color: cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: action,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 52),
          child: Padding(
            padding: const JournalInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              children: [
                Icon(icon, size: 22, color: cs.onSurfaceVariant),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: context.tt.titleSmall?.copyWith(
                          fontWeight: JournalType.emphasis,
                        ),
                      ),
                      if (detail != null && detail != label)
                        Text(
                          detail!,
                          style: context.tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AgendaLesson extends StatelessWidget {
  const _AgendaLesson({
    super.key,
    required this.date,
    required this.slot,
    required this.store,
    required this.minute,
    required this.index,
    required this.count,
  });
  final DateTime date;
  final LessonSlot slot;
  final AppStore store;
  final int? minute;
  final int index, count;
  @override
  Widget build(BuildContext context) {
    final cs = context.cs, tt = context.tt;
    final bell = store.bellFor(date, slot.number);
    final live =
        minute != null &&
        bell != null &&
        minute! >= bell.start &&
        minute! < bell.end;
    final inner =
        live &&
        bell.hasBreak &&
        minute! >= bell.breakStart! &&
        minute! < bell.breakEnd!;
    final liveLabel = !inner
        ? 'Сейчас'
        : bell.lunchInside
        ? 'Обед'
        : 'Перерыв';
    final absence = store.absenceFor(date, slot.number),
        mark = store.markFor(date, slot.number),
        tasks = store.taskIndex.count(date, slot.number);
    final subjects = <String, Set<String>>{};
    for (final entry in slot.entries) {
      final rooms = subjects.putIfAbsent(
        entry.subject.trim(),
        () => <String>{},
      );
      final room = lessonRoomLabel(entry.room);
      if (room.isNotEmpty) rooms.add(room);
    }
    final detail = [
      '${slot.number}-я пара',
      if (subjects.length == 1 && subjects.values.first.isNotEmpty)
        subjects.values.first.join(' / '),
      if (slot.entries.length > 1)
        '${slot.entries.length} ${plural(slot.entries.length, 'подгруппа', 'подгруппы', 'подгрупп')}',
      if (bell == null) 'Время не указано',
    ].join(' · ');
    final flags = [
      if (absence != null) absence.excused ? 'Уважительный пропуск' : 'Пропуск',
      if (mark != null) mark.label,
      if (tasks > 0) 'Заданий:\u00a0$tasks',
    ];
    final fg = live ? cs.onPrimaryContainer : cs.onSurface;
    final muted = live ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final b = bell;
    void open() => showLessonSheet(context, date, slot);
    Widget time({required bool inline}) => b == null
        ? Icon(Icons.schedule_outlined, size: 18, color: muted)
        : inline
        ? Text(
            shortRange(b.start, b.end),
            style: tt.labelLarge?.copyWith(
              fontWeight: JournalType.emphasis,
              color: muted,
            ),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                fmtMin(b.start),
                style: tt.labelLarge?.copyWith(
                  fontWeight: JournalType.heading,
                  color: fg,
                ),
              ),
              Text(
                fmtMin(b.end),
                style: tt.labelMedium?.copyWith(color: muted),
              ),
            ],
          );
    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (live)
          Text(
            liveLabel,
            style: tt.labelSmall?.copyWith(
              color: muted,
              fontWeight: JournalType.heading,
            ),
          ),
        for (final item in subjects.entries)
          if (subjects.length == 1 || item.value.isEmpty)
            Text(
              item.key,
              style: tt.titleMedium?.copyWith(
                color: fg,
                fontWeight: JournalType.emphasis,
              ),
            )
          else
            Text.rich(
              TextSpan(
                text: item.key,
                children: [
                  TextSpan(
                    text: ' · ${item.value.join(' / ')}',
                    style: tt.bodySmall?.copyWith(color: muted),
                  ),
                ],
              ),
              style: tt.titleMedium?.copyWith(
                color: fg,
                fontWeight: JournalType.emphasis,
              ),
            ),
        const SizedBox(height: 2),
        Text(detail, style: tt.bodySmall?.copyWith(color: muted)),
        if (flags.isNotEmpty)
          Text(flags.join(' · '), style: tt.labelSmall?.copyWith(color: muted)),
      ],
    );
    final spoken = [
      longDate(date),
      '${slot.number}-я пара',
      for (final item in subjects.entries) ...[item.key, ...item.value],
      if (b != null) shortRange(b.start, b.end),
      if (live) liveLabel,
      ...flags,
    ].join(', ');
    return Semantics(
      label: spoken,
      button: true,
      excludeSemantics: true,
      onTap: open,
      child: Material(
        color: live ? cs.primaryContainer : cs.surfaceContainer,
        borderRadius: segmentRadius(index, count, outer: 24, inner: 4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: open,
          child: Padding(
            padding: const JournalInsets.fromLTRB(14, 12, 10, 12),
            child: LayoutBuilder(
              builder: (context, box) {
                final stack =
                    box.maxWidth < MediaQuery.textScalerOf(context).scale(240);
                const gap = SizedBox(width: 10);
                final chevron = Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: muted,
                );
                if (stack)
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(child: time(inline: true)),
                          chevron,
                        ],
                      ),
                      const SizedBox(height: 6),
                      body,
                    ],
                  );
                return Row(
                  children: [
                    SizedBox(
                      width: MediaQuery.textScalerOf(context).scale(44),
                      child: time(inline: false),
                    ),
                    Container(
                      width: 3,
                      height: 34,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(2),
                        color: live ? cs.primary : cs.outlineVariant,
                      ),
                    ),
                    gap,
                    Expanded(child: body),
                    const SizedBox(width: 4),
                    chevron,
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
