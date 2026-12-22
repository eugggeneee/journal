import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../../logic/schedule/schedule_service.dart';
import '../../logic/schedule/day_rules.dart';
import '../app/scope.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart' show segmentRadius;
import '../kit/animation/motion.dart';
import '../kit/animation/visible_clock.dart';
import '../kit/foundation/journal_theme.dart';
import 'calendar_grid.dart';
import 'lesson_card.dart';
import 'lesson_sheet.dart';
import 'marks.dart';

/// Все семь дней используют общую часовую сетку, в том числе при разных звонках.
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
  final _horizontal = ScrollController();
  DateTime? _revealedDay;

  void _revealDay(double contentWidth, double gutter, double viewport) {
    final date = widget.selected;
    if (_revealedDay == date) return;
    _revealedDay = date;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_horizontal.hasClients || widget.selected != date) return;
      final column = (contentWidth - gutter) / 7;
      final left = gutter + column * (date.weekday - 1);
      final right = left + column;
      final position = _horizontal.position;
      final offset = position.pixels;
      final target = left < offset ? left : math.max(offset, right - viewport);
      final visible = target.clamp(position.minScrollExtent, position.maxScrollExtent).toDouble();
      if ((visible - offset).abs() >= 1) _horizontal.jumpTo(visible);
    });
  }

  @override
  void dispose() {
    _marker.dispose();
    _horizontal.dispose();
    super.dispose();
  }

  (DateTime, String, int)? _request;
  late DateTime _clock = journalNow();
  static int _minuteOf(DateTime time) => time.hour * 60 + time.minute;
  late final _marker = ValueNotifier(_minuteOf(minskClock(_clock)));
  int _generation = 0;
  DateTime get monday => addDays(widget.selected, 1 - widget.selected.weekday);

  @override
  Duration? nextClockTick(DateTime now) {
    final day = dayDiff(minskClock(now), monday);
    return day >= -1 && day < 7 ? Motion.weekTick : null;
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
    _marker.value = after;
    // Only a new school day or a change in the active lessons affects cells.
    bool active(BellSlot bell, int minute) =>
        minute >= bell.start && minute < bell.end;
    if (!sameDay(previous, current) ||
        StoreScope.of(context)
            .bellProfileFor(dateOnly(current))
            .slots
            .values
            .any((bell) => active(bell, before) != active(bell, after))) {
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
  }

  void _load() {
    final store = StoreScope.of(context);
    final repo = StoreScope.repoOf(context);
    final key = (monday, store.settings.group, widget.refresh);
    if (_request == key) return;
    final previous = _request;
    final force = previous != null && previous.$3 != widget.refresh;
    final generation = ++_generation;
    _request = key;
    // Refreshing the visible week keeps the rendered lessons and time grid in
    // place. A different week or group must never show the previous lessons.
    if (previous?.$1 != key.$1 || previous?.$2 != key.$2) _states.clear();
    for (var i = 0; i < 7; i++) {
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
            if (visibleClockActive) setState(() {});
          });
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final now = minskClock(_clock);
    final days = List.generate(7, (i) => addDays(monday, i));
    final todayIndex = days.indexWhere((d) => sameDay(d, now));
    final minute = now.hour * 60 + now.minute;
    DayState? latest(DateTime date) {
      final observed = _states[date];
      final cached = store.cachedSchedule(store.settings.group, date);
      if (cached != null &&
          (observed?.schedule == null ||
              cached.fetchedAt.isAfter(observed!.schedule!.fetchedAt))) {
        return DayState(DayStatus.ok, schedule: cached);
      }
      final missing = store.missingPublication(store.settings.group, date);
      return missing == null ? observed : unpublishedDay(date, missing);
    }

    final slots = [
      for (final d in days) latest(d)?.schedule?.slots ?? <LessonSlot>[],
    ];
    final darker = [for (final day in slots) darkerLessons(day)];
    final bells = [
      for (var i = 0; i < days.length; i++)
        for (final s in slots[i]) ?store.bellFor(days[i], s.number),
    ];
    final times = <int, (int, int)>{};
    var mixedTime = false;
    for (var i = 0; i < days.length; i++) {
      for (final slot in slots[i]) {
        final bell = store.bellFor(days[i], slot.number);
        if (bell == null) continue;
        final time = (bell.start, bell.end);
        if (times.putIfAbsent(slot.number, () => time) != time)
          mixedTime = true;
      }
    }
    // В обычной неделе одна строка соответствует номеру пары, как в макете.
    // При разных звонках одна строка могла бы скрыть сдвиг: сохраняем общую
    // шкалу реального времени для смешанных профилей.
    final pairGrid = !mixedTime;
    final numbers = times.keys.toList()..sort();
    final start = bells.isEmpty
        ? 8 * 60
        : bells.map((b) => b.start).reduce(math.min) ~/ 60 * 60;
    final end = bells.isEmpty
        ? 16 * 60
        : ((bells.map((b) => b.end).reduce(math.max) + 59) ~/ 60) * 60;
    final scale = 1.35 * MediaQuery.textScalerOf(context).scale(12) / 12;
    final height = (end - start) * scale;
    late final tasks = store.taskIndex;
    Widget dayColumn(int i) => Expanded(
      child: SizedBox(
        height: height,
        child: Stack(
          children: [
            for (final slot in slots[i])
              if (store.bellFor(days[i], slot.number) case final bell?)
                Positioned(
                  left: 3,
                  right: 2,
                  top: (bell.start - start) * scale,
                  height: math.max(1, bell.minutes * scale - 2),
                  child: _WeekEvent(
                    taskCount: tasks.count(days[i], slot.number),
                    date: days[i],
                    slot: slot,
                    darker: darker[i].contains(slot.number),
                    store: store,
                    live:
                        i == todayIndex &&
                        minute >= bell.start &&
                        minute < bell.end,
                  ),
                ),
          ],
        ),
      ),
    );
    List<Widget> extras(int i) {
      final date = days[i];
      final state = latest(date);
      final notes = store
          .marksOn(date)
          .where(
            (m) => m.wholeDay || !slots[i].any((s) => s.number == m.lesson),
          );
      final status = switch (state?.status) {
        null => 'Загрузка…',
        DayStatus.dayOff =>
          state?.reason != null ? 'Возможно, выходной' : 'Выходной',
        DayStatus.noGroup => 'Группа не найдена',
        DayStatus.notPublished => 'Не опубликовано',
        DayStatus.archiveUnavailable => 'Архив недоступен',
        DayStatus.offline => 'Нет сети',
        DayStatus.error => 'Ошибка загрузки',
        DayStatus.ok when state?.fromCache == true && state?.note != null =>
          state!.note!.startsWith('Нет сети') ||
                  state.note!.startsWith('Нет связи')
              ? 'Нет сети · кэш'
              : 'Сохранённое расписание',
        DayStatus.ok when slots[i].isEmpty => 'Занятий нет',
        DayStatus.ok => null,
      };
      Widget entry(String label, VoidCallback tap, {Color? background}) =>
          Padding(
            padding: const JournalInsets.all(JournalLayout.groupGap),
            child: Semantics(
              button: true,
              label: '${longDate(date)}, $label',
              onTap: tap,
              excludeSemantics: true,
              child: Material(
                color: background ?? cs.surfaceContainer,
                borderRadius: BorderRadius.circular(JournalLayout.shapeS),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: tap,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(
                      minHeight: JournalLayout.touchTarget,
                    ),
                    child: Padding(
                      padding: const JournalInsets.all(JournalLayout.space2),
                      child: Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          label,
                          style: context.tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
      return [
        if (status != null) entry(status, () => widget.onOpenDay(date)),
        for (final mark in notes)
          entry(
            mark.wholeDay ? mark.label : '${mark.lesson} · ${mark.label}',
            () => showMarkSheet(context, date, edit: mark),
          ),
        for (final s in slots[i].where(
          (s) => store.bellFor(date, s.number) == null,
        ))
          entry(
            '${s.number} · ${s.subjects.join(' / ')}',
            () => showLessonSheet(context, date, s),
            background: lessonSurface(context, darker[i].contains(s.number)),
          ),
      ];
    }

    final weekRange = Text(
      '${shortDate(days.first)} – ${shortDate(days.last)}',
      textAlign: TextAlign.center,
      style: context.tt.titleSmall?.copyWith(fontWeight: JournalType.emphasis),
    );
    final titleMotion = context.motion(Motion.short);
    return Padding(
      padding: const JournalInsets.symmetric(horizontal: 12),
      child: Column(
        children: [
          if (MediaQuery.sizeOf(context).width <= 420)
            Text('Листайте дни по горизонтали', style: context.tt.labelSmall),
          Row(
            children: [
              IconButton(
                tooltip: 'Предыдущая неделя',
                icon: const Icon(Icons.chevron_left_rounded),
                onPressed: () => widget.onShift(-1),
              ),
              Expanded(
                // Обновляем одну подпись, не анимируя сетку или её скролл.
                child: titleMotion == Duration.zero
                    ? weekRange
                    : TweenAnimationBuilder<double>(
                        key: ValueKey(monday),
                        tween: Tween(begin: 0, end: 1),
                        duration: titleMotion,
                        curve: Motion.effects,
                        builder: (_, t, child) => Transform.translate(
                          offset: Offset(0, 3 * (1 - t)),
                          child: Opacity(opacity: .86 + .14 * t, child: child),
                        ),
                        child: weekRange,
                      ),
              ),
              IconButton(
                tooltip: 'Следующая неделя',
                icon: const Icon(Icons.chevron_right_rounded),
                onPressed: () => widget.onShift(1),
              ),
            ],
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                // Keep all seven readable/tappable on a phone. Scroll the
                // headings and grid together instead of shrinking the cells.
                // Phones show two readable columns and the edge of the next
                // one. Wide tablets retain a seven-day overview at normal size.
                final column = box.maxWidth >= 820
                    ? math.max(112.0, 100.0 * scale)
                    : math.max(156.0, 122.0 * scale);
                final minimum = (pairGrid ? 0.0 : calendarGutter) + 7 * column;
                final width = math.max(box.maxWidth, minimum);
                _revealDay(width, pairGrid ? 0.0 : calendarGutter, box.maxWidth);
                return Scrollbar(
                  controller: _horizontal,
                  thumbVisibility: width > box.maxWidth,
                  notificationPredicate: (n) =>
                      n.metrics.axis == Axis.horizontal,
                  child: SingleChildScrollView(
                    key: const ValueKey('weekly-horizontal-grid'),
                    controller: _horizontal,
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    child: SizedBox(
                      width: width,
                      height: box.maxHeight,
                      child: Column(
                        children: [
                          SizedBox(
                            height: pairGrid ? 52 : 64,
                            child: Row(
                              children: [
                                if (!pairGrid)
                                  const SizedBox(width: calendarGutter),
                                for (final d in days)
                                  Expanded(
                                    child: pairGrid
                                        ? _WeekPill(
                                            date: d,
                                            selected: sameDay(
                                              d,
                                              widget.selected,
                                            ),
                                            onTap: () => widget.onOpenDay(d),
                                          )
                                        : CalendarDate(
                                            date: d,
                                            selected: sameDay(
                                              d,
                                              widget.selected,
                                            ),
                                            onTap: () => widget.onOpenDay(d),
                                          ),
                                  ),
                              ],
                            ),
                          ),
                          const CalendarDateDivider(),
                          Expanded(
                            child: SingleChildScrollView(
                              child: Column(
                                children: [
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      if (!pairGrid)
                                        SizedBox(
                                          width: calendarGutter,
                                          child: Padding(
                                            padding: const JournalInsets.only(
                                              top: 6,
                                            ),
                                            child: Text(
                                              'День',
                                              style: context.tt.labelSmall
                                                  ?.copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          ),
                                        ),
                                      for (var i = 0; i < 7; i++)
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.stretch,
                                            children: extras(i),
                                          ),
                                        ),
                                    ],
                                  ),
                                  const SizedBox(height: 8),
                                  if (pairGrid)
                                    for (final number in numbers)
                                      IntrinsicHeight(
                                        child: Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          children: [
                                            for (
                                              var i = 0;
                                              i < days.length;
                                              i++
                                            )
                                              Expanded(
                                                child: Builder(
                                                  builder: (context) {
                                                    final slot = slots[i]
                                                        .where(
                                                          (slot) =>
                                                              slot.number ==
                                                              number,
                                                        )
                                                        .firstOrNull;
                                                    final bell = slot == null
                                                        ? null
                                                        : store.bellFor(
                                                            days[i],
                                                            number,
                                                          );
                                                    if (slot == null ||
                                                        bell == null)
                                                      return const SizedBox.shrink();
                                                    final date = days[i];
                                                    return _WeekGridEvent(
                                                      date: date,
                                                      slot: slot,
                                                      start: bell.start,
                                                      live:
                                                          i == todayIndex &&
                                                          minute >=
                                                              bell.start &&
                                                          minute < bell.end,
                                                      store: store,
                                                    );
                                                  },
                                                ),
                                              ),
                                          ],
                                        ),
                                      )
                                  else
                                    ValueListenableBuilder<int>(
                                      valueListenable: _marker,
                                      builder: (context, value, grid) =>
                                          CalendarBand(
                                            start: start,
                                            end: end,
                                            columns: 7,
                                            minute: value,
                                            todayColumn: todayIndex,
                                            pixelsPerMinute: scale,
                                            child: grid!,
                                          ),
                                      child: Row(
                                        children: [
                                          for (var i = 0; i < 7; i++)
                                            dayColumn(i),
                                        ],
                                      ),
                                    ),
                                  const SizedBox(height: 16),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _WeekPill extends StatelessWidget {
  const _WeekPill({
    required this.date,
    required this.selected,
    required this.onTap,
  });
  final DateTime date;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final isToday = sameDay(date, studyDay());
    return Semantics(
      button: true,
      selected: selected,
      label: '${isToday ? 'Сегодня, ' : ''}${longDate(date)}',
      onTap: onTap,
      excludeSemantics: true,
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 2, vertical: 2),
        child: Material(
          color: selected ? cs.primary : cs.surfaceContainerLow,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Center(
              child: Padding(
                padding: const JournalInsets.symmetric(horizontal: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: weekdayShort(date),
                          style: !selected && isWeekend(date)
                              ? TextStyle(color: cs.error)
                              : null,
                        ),
                        TextSpan(text: ' ${date.day}'),
                      ],
                    ),
                    style: context.tt.labelLarge?.copyWith(
                      color: selected ? cs.onPrimary : cs.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekGridEvent extends StatelessWidget {
  const _WeekGridEvent({
    required this.date,
    required this.slot,
    required this.start,
    required this.live,
    required this.store,
  });
  final DateTime date;
  final LessonSlot slot;
  final int start;
  final bool live;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final name = slot.subjects.join(' / ');
    final absence = store.absenceFor(date, slot.number);
    final mark = store.markFor(date, slot.number);
    final lessonLabel = [
      longDate(date),
      '${slot.number} пара',
      name,
      fmtMin(start),
      if (live) 'Идёт сейчас',
      if (absence != null)
        absence.excused
            ? 'Пропуск по уважительной'
            : 'Пропуск без уважительной',
      if (mark != null) mark.label,
    ].join(', ');
    return MotionChange(
      value: lessonLabel,
      role: MotionRole.row,
      child: Semantics(
        label: lessonLabel,
        button: true,
        onTap: () => showLessonSheet(context, date, slot),
        excludeSemantics: true,
        child: Padding(
          padding: const JournalInsets.symmetric(horizontal: 2, vertical: 4),
          child: Material(
            color: live ? cs.primaryContainer : cs.surfaceContainer,
            borderRadius: BorderRadius.circular(20),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => showLessonSheet(context, date, slot),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 88),
                child: Padding(
                  padding: const JournalInsets.all(8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 2,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: ShapeDecoration(
                              color: live
                                  ? cs.primary
                                  : cs.surfaceContainerHigh,
                              shape: expressiveShape(
                                live ? JournalShape.cookie : JournalShape.pill,
                              ),
                            ),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${slot.number}',
                                style: context.tt.labelMedium?.copyWith(
                                  color: live ? cs.onPrimary : cs.onSurface,
                                ),
                              ),
                            ),
                          ),
                          if (absence != null)
                            Icon(
                              absence.excused
                                  ? Icons.verified_outlined
                                  : Icons.event_busy_outlined,
                              color: absence.excused
                                  ? context.accents.mint.fg
                                  : cs.error,
                              size: 16,
                            ),
                          if (mark != null)
                            Icon(
                              Icons.bookmark_border_rounded,
                              color: cs.onSurfaceVariant,
                              size: 16,
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        name,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: context.tt.labelLarge?.copyWith(
                          color: live ? cs.onPrimaryContainer : cs.onSurface,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        fmtMin(start),
                        style: context.tt.labelMedium?.copyWith(
                          color: live
                              ? cs.onPrimaryContainer
                              : cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WeekEvent extends StatelessWidget {
  const _WeekEvent({
    required this.taskCount,
    required this.date,
    required this.slot,
    required this.store,
    required this.live,
    required this.darker,
  });
  final int taskCount;
  final DateTime date;
  final LessonSlot slot;
  final AppStore store;
  final bool live;
  final bool darker;

  @override
  Widget build(BuildContext context) {
    final bell = store.bellFor(date, slot.number)!;
    final absence = store.absenceFor(date, slot.number);
    final mark = store.markFor(date, slot.number);
    final name = slot.subjects.join(' / ');
    final time = shortRange(bell.start, bell.end);
    final rooms = slot.entries
        .map((e) => LessonCard.roomText(e.room))
        .where((r) => r.isNotEmpty)
        .toSet()
        .join(' / ');
    final cs = context.cs;
    final bg = live ? cs.primaryContainer : lessonSurface(context, darker);
    final fg = live ? cs.onPrimaryContainer : cs.onSurface;
    final radius = segmentRadius(0, 1, outer: 20);
    final details = [
      time,
      if (live) 'Идёт сейчас',
      if (rooms.isNotEmpty) rooms,
      if (mark != null) mark.label,
      if (absence != null) absence.excused ? 'По уважительной' : 'Пропуск',
      if (taskCount > 0) 'Заданий: $taskCount',
    ];
    return MotionChange(
      value: (name, Object.hashAll(details)),
      role: MotionRole.row,
      child: Semantics(
        button: true,
        label: [
          longDate(date),
          '${slot.number} пара',
          name,
          ...details,
        ].join(', '),
        onTap: () => showLessonSheet(context, date, slot),
        excludeSemantics: true,
        child: Material(
          color: bg,
          borderRadius: radius,
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => showLessonSheet(context, date, slot),
            child: Padding(
              padding: const JournalInsets.fromLTRB(10, 7, 6, 6),
              child: LayoutBuilder(
                builder: (context, box) {
                  final titleStyle = context.tt.bodySmall!.copyWith(
                    color: fg,
                    fontWeight: JournalType.heading,
                    height: 1.25,
                  );
                  final lineHeight =
                      MediaQuery.textScalerOf(context)
                          .scale(titleStyle.fontSize!) *
                      1.25;
                  final lines = (box.maxHeight / lineHeight).floor();
                  if (lines < 1) return const SizedBox.shrink();
                  final titleLines = lines >= 3 ? math.min(3, lines - 1) : 1;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Flexible(
                        flex: titleLines,
                        fit: FlexFit.loose,
                        child: Text(
                          name,
                          maxLines: titleLines,
                          overflow: TextOverflow.ellipsis,
                          style: titleStyle,
                        ),
                      ),
                      if (lines > titleLines)
                        Flexible(
                          flex: lines - titleLines,
                          child: Text(
                            details.join(' · '),
                            maxLines: lines - titleLines,
                            overflow: TextOverflow.ellipsis,
                            style: context.tt.labelSmall?.copyWith(
                              color: fg,
                              height: 1.25,
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
