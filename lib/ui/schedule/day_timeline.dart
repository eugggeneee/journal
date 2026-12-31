import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../app/record_day.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../data/task_index.dart';
import '../../logic/bells.dart';
import '../absences/absence_actions.dart';
import '../kit/animation/motion.dart';
import '../kit/components/widgets.dart' show segmentRadius, Pill;
import '../tasks/task_tile.dart';
import 'calendar_grid.dart' show darkerLessons;
import 'marks.dart' show MarkPill;
import '../kit/foundation/journal_theme.dart';
import '../kit/components/artwork_patterns.dart';
import '../kit/foundation/journal_artwork.dart';
import 'lesson_sheet.dart';
import 'day_header_size.dart';
import 'week_agenda_reveal.dart';
import 'lesson_labels.dart';

/// Connected, expandable daily schedule. Truth and all actions use the current
/// date/group snapshot and bell profile; no sample data or theme override.

class DayTimeline extends StatefulWidget {
  const DayTimeline({
    super.key,
    required this.store,
    required this.slots,
    required this.date,
    required this.now,
    this.record,
    this.cachedWarning = false,
  });
  final bool cachedWarning;
  final RecordDay? record;
  final AppStore store;
  final List<LessonSlot> slots;
  final DateTime date, now;
  @override
  State<DayTimeline> createState() => _DayTimelineState();
}

class _DayTimelineState extends State<DayTimeline> {
  final _target = GlobalKey();
  RecordDay? _handled;
  int? _anchor;
  bool _manual = false;

  void _followRecord() {
    final record = widget.record;
    // A refreshed day can reuse the same lesson number for a different
    // subject. Recheck automatic selection, but respect manual expansion.
    if (_manual && record == _handled) return;
    final number = record?.lessonIn(ordered);
    if (_handled == record && _anchor == number) return;
    if (!_manual && _anchor != null) selected = null;
    _manual = false;
    _handled = record;
    _anchor = number;
    if (number == null) return;
    selected = number;
    collapsed = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final row = _target.currentContext;
      if (!mounted ||
          row == null ||
          widget.record != record ||
          _manual ||
          _anchor != number ||
          selected != number ||
          !TickerMode.valuesOf(context).enabled)
        return;
      // Only the vertical day list should move. The strip and page are
      // already at the requested date, including during a rapid reversal.
      Scrollable.of(row, axis: Axis.vertical).position.ensureVisible(
        row.findRenderObject()!,
        alignment: .22,
        duration: context.motion(Motion.medium),
        curve: Motion.decelerate,
      );
    });
  }

  int? selected;
  int? collapsed;
  late List<LessonSlot> ordered;
  late BellProfile profile;
  late TaskIndex taskIndex;
  final _rowCache =
      <int, ({Object signature, List<Task> tasks, Widget child})>{};
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _rowCache.clear();
  }

  late int? nextNumber;
  late Set<int> darkRows;
  late Map<int, String> activeGaps;
  late Map<int, String> followingGap;
  late int defaultNumber;
  bool get effectiveToday => !widget.cachedWarning && today;
  void prepare() {
    profile = widget.store.bellProfileFor(widget.date);
    taskIndex = widget.store.taskIndex;
    final timed = <LessonSlot>[], untimed = <LessonSlot>[];
    for (final s in widget.slots) {
      if (s.entries.isEmpty) continue;
      (b(s) == null ? untimed : timed).add(s);
    }
    timed.sort((a, bSlot) {
      final x = b(a)!.start.compareTo(b(bSlot)!.start);
      return x == 0 ? a.number.compareTo(bSlot.number) : x;
    });
    untimed.sort((a, b) => a.number.compareTo(b.number));
    ordered = [...timed, ...untimed];
    if (selected != null && !ordered.any((s) => s.number == selected))
      selected = null;
    if (collapsed != null && !ordered.any((s) => s.number == collapsed))
      collapsed = null;
    _rowCache.removeWhere(
      (number, _) => !ordered.any((s) => s.number == number),
    );
    darkRows = darkerLessons(ordered);
    activeGaps = {};
    followingGap = {};
    nextNumber = effectiveToday
        ? timed.where((s) => b(s)!.start > minute).firstOrNull?.number
        : null;
    final live = effectiveToday ? timed.where(on).firstOrNull : null;
    defaultNumber =
        live?.number ??
        nextNumber ??
        (effectiveToday ? timed.lastOrNull?.number : null) ??
        ordered.firstOrNull?.number ??
        0;
    {
      for (int i = 1; i < timed.length; i++) {
        final before = timed[i - 1], after = timed[i];
        if (untimed.any(
          (s) => s.number > before.number && s.number < after.number,
        ))
          continue;
        final left = b(before)!, right = b(after)!;
        if (left.end < right.start) {
          final gap = gapBetween(
            widget.store.bellProfileFor(widget.date),
            before.number,
            after.number,
          );
          if (gap != null) {
            final caption = '$gap · ${shortRange(left.end, right.start)}';
            followingGap[before.number] = caption;
            if (effectiveToday &&
                live == null &&
                left.end <= minute &&
                minute < right.start)
              activeGaps[after.number] = caption;
          }
        }
      }
    }
  }

  late String activeGroup;
  @override
  void initState() {
    super.initState();
    activeGroup = widget.store.settings.group;
  }

  @override
  void didUpdateWidget(DayTimeline old) {
    super.didUpdateWidget(old);
    if (!sameDay(old.date, widget.date) ||
        activeGroup != widget.store.settings.group) {
      activeGroup = widget.store.settings.group;
      selected = null;
      collapsed = null;
      _manual = false;
      _handled = null;
      _anchor = null;
      _rowCache.clear();
    }
  }

  int get minute => widget.now.hour * 60 + widget.now.minute;
  bool get today => sameDay(widget.date, widget.now);
  BellSlot? b(LessonSlot s) => profile[s.number];
  bool on(LessonSlot s) =>
      effectiveToday &&
      b(s) != null &&
      minute >= b(s)!.start &&
      minute < b(s)!.end;
  String liveLabel(LessonSlot s) {
    final bell = b(s);
    if (on(s) &&
        bell != null &&
        bell.hasBreak &&
        minute >= bell.breakStart! &&
        minute < bell.breakEnd!)
      return bell.lunchInside ? 'Обед' : 'Перерыв';
    return 'Идёт сейчас';
  }

  String time(LessonSlot s) =>
      b(s) == null ? 'Время не указано' : shortRange(b(s)!.start, b(s)!.end);
  int get focus => selected != null && ordered.any((s) => s.number == selected)
      ? selected!
      : defaultNumber;
  ColorScheme get c => Theme.of(context).colorScheme;
  TextTheme get t => Theme.of(context).textTheme;
  TextStyle? style(TextStyle? s, Color ink, {bool bold = false}) =>
      s?.copyWith(color: ink, fontWeight: bold ? JournalType.heading : null);
  void toggle(LessonSlot s) {
    setState(() {
      _manual = true;
      if (focus == s.number && collapsed != s.number) {
        collapsed = s.number;
      } else {
        selected = s.number;
        collapsed = null;
      }
    });
  }

  String mood(LessonSlot s) {
    if (widget.cachedWarning) return 'Сохранено';
    if (on(s)) return liveLabel(s);
    final bell = b(s);
    if (today && bell != null && bell.end <= minute) return 'Завершена';
    if (nextNumber == s.number && bell != null)
      return 'Через ${spanText(bell.start - minute)}';
    return 'По расписанию';
  }

  bool get large =>
      MediaQuery.sizeOf(context).width /
          MediaQuery.textScalerOf(context).scale(1) <
      280;

  String indexTitle(LessonSlot s) => '${s.number}-я пара';
  String remaining(LessonSlot s) {
    final bell = b(s);
    if (!on(s) || bell == null) return '';
    final pause = liveLabel(s) != 'Идёт сейчас';
    return minText((pause ? bell.breakEnd! : bell.end) - minute);
  }

  Widget mark(IconData icon, double sz, Color fg) => ExcludeSemantics(
    child: Icon(icon, size: sz, color: fg),
  );
  List<String> _notes(LessonSlot s) {
    final n = taskIndex.count(widget.date, s.number);
    return [
      if (widget.store.markFor(widget.date, s.number) case final mark?)
        mark.label,
      if (n > 0) 'Заданий: $n',
      if (widget.store.absenceFor(widget.date, s.number) != null) 'Пропуск',
    ];
  }

  List<String> _rooms(LessonSlot s) => {
    for (final entry in s.entries)
      if (entry.room.trim().isNotEmpty) lessonRoomLabel(entry.room),
  }.toList(growable: false);

  /// The indicated room is read-only information, not another action inside
  /// the expandable/tappable lesson. Its existing text line carries the
  /// decoration, so introducing a pill does not add a vertical inset.
  Widget _liveRoom(String label, {required Key key, bool compact = false}) =>
      DecoratedBox(
        key: key,
        decoration: BoxDecoration(
          color: c.primaryContainer,
          borderRadius: const BorderRadiusDirectional.only(
            topStart: Radius.circular(8),
            topEnd: Radius.circular(10),
            bottomStart: Radius.circular(5),
            bottomEnd: Radius.circular(10),
          ),
        ),
        child: Padding(
          padding: JournalInsets.symmetric(
            horizontal: 6,
            vertical: compact ? 1 : 0,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              mark(Icons.meeting_room_outlined, 12, c.onPrimaryContainer),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  label,
                  style: style(
                    compact ? t.labelMedium : t.labelLarge,
                    c.onPrimaryContainer,
                    bold: true,
                  ),
                ),
              ),
            ],
          ),
        ),
      );

  /// Reserve the original title + metadata geometry at the same width and
  /// text scale. Moving the room out of metadata must not collapse the paper
  /// when that metadata would otherwise have occupied one more line.
  double _originalTextHeight(
    BuildContext layoutContext,
    String text,
    TextStyle? face,
    double width,
  ) {
    if (text.isEmpty || !width.isFinite || width <= 0) return 0;
    final defaults = DefaultTextStyle.of(layoutContext);
    final painter = TextPainter(
      text: TextSpan(text: text, style: defaults.style.merge(face)),
      textDirection: Directionality.of(layoutContext),
      textScaler: MediaQuery.textScalerOf(layoutContext),
      locale: Localizations.maybeLocaleOf(layoutContext),
      textWidthBasis: defaults.textWidthBasis,
      textHeightBehavior: defaults.textHeightBehavior,
    )..layout(maxWidth: width);
    try {
      return painter.height;
    } finally {
      painter.dispose();
    }
  }

  Widget _compact(LessonSlot s, Color fg) {
    final bell = b(s), live = on(s), past = mood(s) == 'Завершена';
    final clock = bell == null ? 'Пара ${s.number}' : fmtMin(bell.start);
    final rooms = live ? _rooms(s) : const <String>[];
    final subject = s.subjects.join(' / ');
    final subjectStyle = style(t.titleMedium, fg, bold: true);
    final infoStyle = style(t.bodySmall, fg);
    final notes = _notes(s);
    String metadata({required bool withRoom}) => [
      if (live) liveLabel(s) else if (past) 'Завершена',
      if (s.entries.length > 1)
        '${s.entries.length} ${plural(s.entries.length, 'подгруппа', 'подгруппы', 'подгрупп')}'
      else if (withRoom &&
          s.entries.isNotEmpty &&
          s.entries.first.room.isNotEmpty)
        lessonRoomLabel(s.entries.first.room),
      if (bell == null) 'Время не указано',
      ...notes,
    ].join(' · ');
    final info = metadata(withRoom: rooms.isEmpty);
    final plainTitle = Text(subject, style: subjectStyle);
    final labels = rooms.isEmpty
        ? Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              plainTitle,
              if (info.isNotEmpty) Text(info, style: infoStyle),
            ],
          )
        : LayoutBuilder(
            builder: (context, box) {
              final minHeight =
                  _originalTextHeight(
                    context,
                    subject,
                    subjectStyle,
                    box.maxWidth,
                  ) +
                  _originalTextHeight(
                    context,
                    metadata(withRoom: true),
                    infoStyle,
                    box.maxWidth,
                  );
              return ConstrainedBox(
                constraints: BoxConstraints(minHeight: minHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // A long title or several different rooms may take their
                    // own line instead of crushing the text or inventing a
                    // single location shared by all subgroups.
                    SizedBox(
                      width: box.maxWidth,
                      child: Wrap(
                        spacing: JournalLayout.space2,
                        runSpacing: JournalLayout.space1,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        alignment: WrapAlignment.spaceBetween,
                        children: [
                          plainTitle,
                          _liveRoom(
                            rooms.join(' / '),
                            key: ValueKey('pult-room-${s.number}-compact'),
                            compact: true,
                          ),
                        ],
                      ),
                    ),
                    if (info.isNotEmpty) Text(info, style: infoStyle),
                  ],
                ),
              );
            },
          );
    final timeBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(clock, style: style(t.titleSmall, fg, bold: true)),
        if (bell != null)
          Text('${s.number}-я пара', style: style(t.bodySmall, fg)),
      ],
    );
    return Padding(
      padding: const JournalInsets.fromLTRB(17, 11, 13, 11),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 9,
                        children: [
                          Text(
                            clock,
                            style: style(t.labelLarge, fg, bold: true),
                          ),
                          if (bell != null)
                            Text(
                              indexTitle(s),
                              style: style(t.labelMedium, fg),
                            ),
                        ],
                      ),
                    ),
                    mark(Icons.expand_more_rounded, 21, fg),
                  ],
                ),
                const SizedBox(height: 6),
                labels,
              ],
            )
          : Row(
              children: [
                SizedBox(width: 49, child: timeBlock),
                const SizedBox(width: 12),
                Expanded(child: labels),
                const SizedBox(width: 8),
                mark(Icons.expand_more_rounded, 21, fg),
              ],
            ),
    );
  }

  Widget _header(LessonSlot s, Color fg) {
    final r = remaining(s), pause = liveLabel(s) != 'Идёт сейчас';
    final tag = Wrap(
      spacing: 5,
      runSpacing: 0,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(indexTitle(s), style: style(t.labelLarge, fg, bold: true)),
        Text('·', style: style(t.labelLarge, fg)),
        Text(mood(s), style: style(t.labelLarge, fg, bold: true)),
        mark(Icons.expand_less_rounded, 16, fg),
      ],
    );
    final clockText = Text(
      time(s),
      style: style(
        b(s) == null ? t.titleMedium : t.headlineSmall,
        fg,
        bold: true,
      )?.copyWith(letterSpacing: -.55, height: 1.04),
    );
    final left = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [tag, const SizedBox(height: 3), clockText],
    );
    final until = pause ? 'до конца паузы' : 'до конца пары';
    final right = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(r, style: style(t.titleMedium, fg, bold: true)),
        Text(until, style: style(t.labelSmall, fg)),
      ],
    );
    return Padding(
      padding: JournalInsets.fromLTRB(17, large ? 12 : 10, 4, large ? 12 : 10),
      child: large
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                left,
                if (r.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('$r $until', style: style(t.labelMedium, fg)),
                ],
              ],
            )
          : Row(
              children: [
                Expanded(child: left),
                if (r.isNotEmpty) ...[const SizedBox(width: 8), right],
              ],
            ),
    );
  }

  Widget _subgroup(LessonSlot s, int i, Color ink, Color subInk, Color accent) {
    final e = s.entries[i],
        many = s.entries.length > 1,
        live = on(s),
        room = (live ? e.room.trim().isEmpty : e.room.isEmpty)
            ? null
            : lessonRoomLabel(e.room);
    final group = Text(
      many ? 'Подгруппа' : 'Занятие',
      style: style(t.labelMedium, subInk),
    );
    final place = room == null
        ? null
        : live
        ? _liveRoom(room, key: ValueKey('pult-room-${s.number}-$i'))
        : Text(room, style: style(t.labelLarge, accent, bold: true));
    return Padding(
      padding: const JournalInsets.fromLTRB(17, 9, 16, 11),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (large)
            Wrap(spacing: 8, runSpacing: 2, children: [group, ?place])
          else
            Row(
              children: [
                Expanded(child: group),
                if (place != null)
                  Flexible(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: place,
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 3),
          Text(
            e.subject,
            style: style(
              t.titleMedium,
              ink,
              bold: true,
            )?.copyWith(fontSize: 18, letterSpacing: -.15, height: 1.15),
          ),
          if (e.teacher.isNotEmpty) ...[
            const SizedBox(height: 3),
            Text(e.teacher, style: style(t.bodySmall, subInk)),
          ],
        ],
      ),
    );
  }

  Widget _body(LessonSlot s) {
    final store = widget.store, date = widget.date;
    final a = store.absenceFor(date, s.number);
    final m = store.markFor(date, s.number);
    final tasks = store.tasksForLesson(date, s.number), bell = b(s);
    final timing = [
      if (bell != null && bell.hasBreak)
        '${bell.lunchInside ? 'Обед' : 'Перерыв'} ${minText(bell.breakMinutes)} · ${shortRange(bell.breakStart!, bell.breakEnd!)}',
      if (followingGap[s.number] case final gap?) 'После пары: $gap',
    ];
    return Padding(
      padding: const JournalInsets.only(bottom: 1),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (int i = 0; i < s.entries.length; i++) ...[
            if (i != 0)
              Padding(
                padding: const JournalInsets.symmetric(horizontal: 17),
                child: Divider(
                  height: 1,
                  thickness: 1,
                  color: c.outlineVariant.withValues(alpha: .55),
                ),
              ),
            InkWell(
              key: ValueKey('pult-subgroup-${s.number}-$i'),
              onLongPress: () => toggleLessonAbsence(context, store, date, s),
              onTap: () => showLessonSheet(
                context,
                date,
                s,
                initialSubject: s.entries[i].subject,
              ),
              child: _subgroup(
                s,
                i,
                c.onSurface,
                c.onSurfaceVariant,
                c.primary,
              ),
            ),
          ],
          if (timing.isNotEmpty)
            Padding(
              padding: const JournalInsets.fromLTRB(17, 0, 16, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final line in timing)
                    Text(line, style: style(t.bodySmall, c.onSurfaceVariant)),
                ],
              ),
            ),
          if (m != null || a != null)
            Padding(
              padding: const JournalInsets.fromLTRB(13, 3, 13, 7),
              child: Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  if (m != null) MarkPill(m),
                  if (a != null)
                    Pill(
                      '${a.hours} ч · ${a.excused ? 'по уважительной' : 'без уважительной'}',
                      tone: absenceTone(context, excused: a.excused),
                      icon: Icons.event_busy_outlined,
                    ),
                ],
              ),
            ),
          if (a != null && a.note.isNotEmpty)
            Padding(
              padding: const JournalInsets.fromLTRB(17, 0, 17, 8),
              child: Text(a.note, style: t.bodyMedium),
            ),
          for (final task in tasks)
            TaskSummary(task: task, store: store, showKind: true),
        ],
      ),
    );
  }

  // Minute clocks only update rows whose visible or spoken value actually
  // changed. A replaced task/record, new date, source or inherited theme must
  // still invalidate its row even if its item count remains identical.
  Widget _memoItem(LessonSlot s, int idx) {
    final open = collapsed != s.number && focus == s.number;
    final tasks = taskIndex.forLesson(widget.date, s.number);
    final sig = (
      s,
      idx,
      ordered.length,
      widget.store,
      widget.date,
      widget.cachedWarning,
      open,
      b(s),
      mood(s),
      on(s) ? minute : null,
      darkRows.contains(s.number),
      followingGap[s.number],
      widget.store.markFor(widget.date, s.number),
      widget.store.absenceFor(widget.date, s.number),
    );
    final prior = _rowCache[s.number];
    if (prior != null &&
        prior.signature == sig &&
        listEquals(prior.tasks, tasks))
      return prior.child;
    final child = _item(s, idx);
    _rowCache[s.number] = (signature: sig, tasks: tasks, child: child);
    return child;
  }

  Widget _item(LessonSlot s, int idx) {
    final open = collapsed != s.number && focus == s.number,
        live = on(s),
        past = mood(s) == 'Завершена';
    final fg = live ? c.onPrimary : c.onSurface;
    final hd = live ? c.primary : c.secondaryContainer;
    final hdInk = live ? c.onPrimary : c.onSecondaryContainer;
    final closedFill = live
        ? c.primary
        : past
        ? c.surfaceContainerLow
        : (darkRows.contains(s.number)
              ? c.surfaceContainerHigh
              : c.surfaceContainer);
    final shape = segmentRadius(idx, ordered.length, outer: 26, inner: 6);

    final labels = [
      indexTitle(s),
      s.subjects.join(', '),
      if (live) ..._rooms(s),
      time(s),
      mood(s),
      if (on(s)) 'Сейчас ${fmtMin(minute)}',
      if (on(s)) 'Ещё ${remaining(s)}',
      ..._notes(s),
    ].join('. ');
    Widget face(Widget child) => ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: child,
    );
    final compact = face(_compact(s, fg));
    final wide = Padding(
      padding: const EdgeInsetsDirectional.only(end: 51),
      child: face(_header(s, hdInk)),
    );
    return Padding(
      key: ValueKey('pult-item-${s.number}'),
      padding: const JournalInsets.only(bottom: 2),
      child: WeekAgendaReveal(
        surfaceBuilder: (context, phase, panel) {
          // Усилие идёт от заголовка к свободной кромке. Одна
          // координата управляет высотой, краями и фоном пары.
          final bend = MotionPolicy.levelOf(context) == 0
              ? 4 * phase * (1 - phase)
              : 0.0;
          final flex = bend * bend;
          final head = Radius.elliptical(24 * flex, 15 * flex);
          final foot = Radius.elliptical(36 * flex, 28 * flex);
          return Material(
            color: Color.lerp(closedFill, c.surfaceContainer, phase),
            animationDuration: Duration.zero,
            borderRadius:
                shape +
                BorderRadiusDirectional.only(
                  topStart: head * (1 - phase),
                  topEnd: head * phase,
                  bottomStart: foot * (.55 + .45 * phase),
                  bottomEnd: foot * (1 - .45 * phase),
                ).resolve(Directionality.of(context)),
            clipBehavior: Clip.antiAlias,
            child: panel,
          );
        },
        expanded: open,
        surface: c.surfaceContainer,
        // The header, its focus node and its ripple keep their identity.
        // Only the paper bows, on the aperture's own bounded spring.
        header: IconButton(
          key: ValueKey('pult-action-${s.number}'),
          onPressed: () => showLessonSheet(context, widget.date, s),
          icon: const Icon(Icons.more_vert_rounded, size: 22),
          color: hdInk,
          tooltip: 'Действия пары',
          constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
        ),
        headerBuilder: (context, phase, header) => _LessonHeaderInk(
          base: Color.lerp(closedFill, hd, phase)!,
          ink: hdInk,
          foldedPaper: live && !MediaQuery.highContrastOf(context),
          phase: phase,
          child: Stack(
            fit: StackFit.passthrough,
            children: [
              Semantics(
                label: labels,
                button: true,
                expanded: open,
                onLongPress: () =>
                    toggleLessonAbsence(context, widget.store, widget.date, s),
                onLongPressHint:
                    widget.store.absenceFor(widget.date, s.number) == null
                    ? 'отметить пропуск'
                    : 'снять пропуск',
                onTap: () => toggle(s),
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('pult-row-${s.number}'),
                  onLongPress: () => toggleLessonAbsence(
                    context,
                    widget.store,
                    widget.date,
                    s,
                  ),
                  onTap: () => toggle(s),
                  child: DayHeaderFold(
                    phase: phase,
                    compact: compact,
                    wide: wide,
                  ),
                ),
              ),
              if (phase > 0)
                PositionedDirectional(
                  top: 0,
                  bottom: 0,
                  end: 3,
                  child: Center(
                    child: ExcludeSemantics(
                      excluding: !open || phase < .7,
                      child: ExcludeFocus(
                        excluding: !open || phase < .7,
                        child: IgnorePointer(
                          ignoring: !open || phase < .7,
                          child: Opacity(
                            opacity: Curves.easeInOut.transform(
                              ((phase - .50) / .32).clamp(0.0, 1.0),
                            ),
                            child: header,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        child: Builder(builder: (_) => _body(s)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    prepare();
    _followRecord();
    final firstUntimed = ordered.where((s) => b(s) == null).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final (i, s) in ordered.indexed) ...[
          if (activeGaps[s.number] case final gap?)
            Padding(
              key: ValueKey('pult-between-${s.number}'),
              padding: const JournalInsets.fromLTRB(12, 6, 12, 8),
              child: Text(gap, style: style(t.labelLarge, c.onSurfaceVariant)),
            ),
          if (s == firstUntimed)
            Padding(
              padding: const JournalInsets.fromLTRB(5, 8, 5, 7),
              child: Text(
                'Время звонков не задано',
                style: style(t.labelLarge, c.onSurfaceVariant),
              ),
            ),
          if (s.number == _anchor)
            KeyedSubtree(key: _target, child: _memoItem(s, i))
          else
            _memoItem(s, i),
        ],
      ],
    );
  }
}

/// Keep the seam anchored at both ends. Only the paper bows as the live
/// lesson changes size; the ink, text, focus and touch geometry stay still.
class _LessonHeaderInk extends StatelessWidget {
  const _LessonHeaderInk({
    required this.base,
    required this.ink,
    required this.foldedPaper,
    required this.phase,
    required this.child,
  });
  final Color base, ink;
  final bool foldedPaper;
  final double phase;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final expressive = foldedPaper && MotionPolicy.levelOf(context) == 0;
    final arch = expressive ? 4 * phase * (1 - phase) : 0.0;
    return Ink(
      decoration: _HeaderSurface(
        base: base,
        ink: ink,
        expressive: foldedPaper,
        variant: JournalArtwork.variant('schedule.active'),
        // A smooth tangent at both ends: never hard-clip an overshooting
        // decorative spring, or leave the paper vibrating after the fold.
        bow: arch * arch,
      ),
      child: child,
    );
  }
}

/// Approved folded-paper family, painted below the content/ripple. The system
/// high-contrast setting deliberately substitutes a uniform header.
class _HeaderSurface extends Decoration {
  const _HeaderSurface({
    required this.base,
    required this.ink,
    required this.expressive,
    required this.bow,
    required this.variant,
  });
  final double bow;
  final int variant;
  final Color base, ink;
  final bool expressive;

  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) =>
      _HeaderPainter(this);
  @override
  bool operator ==(Object other) =>
      other is _HeaderSurface &&
      other.base == base &&
      other.ink == ink &&
      other.expressive == expressive &&
      other.bow == bow &&
      other.variant == variant;
  @override
  int get hashCode => Object.hash(base, ink, expressive, bow, variant);
}

class _HeaderPainter extends BoxPainter {
  _HeaderPainter(this.surface);
  final _HeaderSurface surface;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final sz = configuration.size;
    if (sz == null || sz.isEmpty) return;
    final rect = offset & sz;
    final brush = Paint()..isAntiAlias = true;
    canvas.drawRect(rect, brush..color = surface.base);
    if (!surface.expressive) return;
    canvas.save();
    canvas.clipRect(rect);
    canvas.translate(offset.dx, offset.dy);
    if (surface.variant != 0) {
      JournalArtPatterns.lesson(
        canvas,
        sz,
        variant: surface.variant,
        base: surface.base,
        ink: surface.ink,
        bow: surface.bow,
      );
      canvas.restore();
      return;
    }
    final w = sz.width, h = sz.height;
    // The back sheet bows out while the front returns towards the spine.
    // Once settled the displacement is exactly zero in both directions.
    final bend = (w * .16).clamp(0.0, 59.0) * surface.bow;
    final lift = (h * .23).clamp(0.0, 16.0) * surface.bow;
    Color tone(double alpha) =>
        Color.alphaBlend(surface.ink.withValues(alpha: alpha), surface.base);
    void path(Path p, double a) => canvas.drawPath(p, brush..color = tone(a));

    // Two curved sheets: an offset seam, opposing corners and different faces.
    final back = Path()
      ..moveTo(w * .39, -2)
      ..lineTo(w * .64, -2)
      ..cubicTo(
        w * .67 + bend,
        h * .15,
        w * .66 + bend,
        h * .49 - lift,
        w * .72 + bend,
        h * .54 - lift,
      )
      ..quadraticBezierTo(w * .77 + bend, h * .59 - lift, w * .82, h * .51)
      ..lineTo(w * .70, h + 2)
      ..lineTo(w * .55, h + 2)
      ..cubicTo(w * .47, h * .81, w * .50, h * .26, w * .39, -2)
      ..close();
    path(back, .125 + .038 * surface.bow);
    final front = Path()
      ..moveTo(w * .67, -2)
      ..lineTo(w * .93, -2)
      ..cubicTo(
        w * .85 - bend,
        h * .18,
        w * .84 - bend,
        h * .67 + lift,
        w * .77,
        h * .86,
      )
      ..quadraticBezierTo(w * .75, h * .95, w * .73, h + 2)
      ..lineTo(w * .62, h + 2)
      ..cubicTo(w * .74, h * .79, w * .72 - bend, h * .32, w * .67, -2)
      ..close();
    path(front, .065 + .04 * surface.bow);
    canvas.restore();
  }
}
