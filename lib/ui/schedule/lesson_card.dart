import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../absences/absence_actions.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../tasks/task_tile.dart';
import 'calendar_grid.dart';
import 'lesson_sheet.dart';
import 'marks.dart';

/// Содержимое растёт вместе с подгруппами, пометками и системным шрифтом.
class LessonCard extends StatelessWidget {
  const LessonCard({
    super.key,
    required this.slot,
    required this.date,
    required this.store,
    this.minute,
    this.next = false,
    this.darker = false,
    this.selected = false,
    this.readOnly = false,
    this.onOpen,
    this.borderRadius,
  });

  final LessonSlot slot;
  final DateTime date;
  final AppStore store;
  final int? minute;
  final bool next;
  final bool darker;
  final bool selected;
  final bool readOnly;
  final VoidCallback? onOpen;
  final BorderRadius? borderRadius;

  static String roomText(String r) =>
      r.isEmpty ? '' : (RegExp(r'^\d').hasMatch(r) ? 'ауд. $r' : r);

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    final bell = store.bellFor(date, slot.number);
    final m = readOnly ? null : minute;
    final live = m != null && bell != null && m >= bell.start && m < bell.end;
    final past = m != null && bell != null && m >= bell.end;
    final inner =
        live && bell.hasBreak && m >= bell.breakStart! && m < bell.breakEnd!;
    final highlighted = !readOnly && (selected || (onOpen == null && live));
    final cs = context.cs;
    final absence = readOnly ? null : store.absenceFor(date, slot.number);
    final mark = readOnly ? null : store.markFor(date, slot.number);
    final tasks = readOnly
        ? const <Task>[]
        : store.tasksForLesson(date, slot.number);
    final fg = highlighted ? cs.onPrimaryContainer : cs.onSurface;
    final muted = highlighted ? cs.onPrimaryContainer : cs.onSurfaceVariant;
    final state = inner
        ? 'Сейчас ${innerBreakWord(bell)}'
        : live
        ? 'Идёт сейчас'
        : next && bell != null && m != null
        ? 'Через ${spanText(bell.start - m)}'
        : null;

    return MotionChange(
      value: (
        live,
        past,
        inner,
        selected,
        next,
        absence?.excused,
        mark?.label,
        tasks.length,
      ),
      role: MotionRole.row,
      child: Semantics(
        selected: !readOnly && selected ? true : null,
        child: SegmentCard(
          index: 0,
          count: 1,
          appear: false,
          borderRadius: borderRadius,
          color: highlighted
              ? cs.primaryContainer
              : lessonSurface(context, darker),
          onTap: readOnly
              ? null
              : () {
                  if (onOpen case final open?) {
                    open();
                  } else {
                    showLessonSheet(context, date, slot);
                  }
                },
          onLongPress: readOnly
              ? null
              : () {
                  toggleLessonAbsence(context, store, date, slot);
                },
          child: Padding(
            padding: const JournalInsets.fromLTRB(12, 12, 4, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const JournalInsets.only(top: 6),
                  child: Semantics(
                    label: past
                        ? '${slot.number} пара, закончилась'
                        : '${slot.number} пара',
                    excludeSemantics: true,
                    child: Container(
                      width: 40,
                      height: 40,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: highlighted ? cs.primary : cs.surfaceContainer,
                        shape: expressiveShape(
                          past && !highlighted && absence == null
                              ? JournalShape.pill
                              : JournalShape.cookie,
                        ),
                      ),
                      child: past && !highlighted && absence == null
                          ? Icon(
                              Icons.check_rounded,
                              size: 20,
                              color: cs.onSurfaceVariant,
                            )
                          : Text(
                              '${slot.number}',
                              style: tt.titleMedium?.copyWith(
                                color: highlighted
                                    ? cs.onPrimary
                                    : cs.onSurface,
                                fontWeight: JournalType.heading,
                              ),
                            ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (bell != null || state != null)
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (bell != null)
                              Text(
                                shortRange(bell.start, bell.end),
                                style: tt.labelMedium?.copyWith(color: muted),
                              ),
                            if (state != null)
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  color: highlighted
                                      ? cs.primary
                                      : cs.surfaceContainer,
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Padding(
                                  padding: const JournalInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    state,
                                    style: tt.labelMedium?.copyWith(
                                      color: highlighted ? cs.onPrimary : muted,
                                    ),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      for (final subject in slot.subjects) ...[
                        Text(
                          subject,
                          style: tt.titleLarge?.copyWith(
                            color: fg,
                            fontWeight: JournalType.heading,
                          ),
                        ),
                        for (final entry in slot.entries.where(
                          (e) => e.subject == subject,
                        ))
                          if (entry.room.isNotEmpty || entry.teacher.isNotEmpty)
                            Text(
                              [
                                roomText(entry.room),
                                entry.teacher,
                              ].where((x) => x.isNotEmpty).join(' · '),
                              style: tt.bodyMedium?.copyWith(color: muted),
                            ),
                      ],
                      if (mark != null || absence != null)
                        Padding(
                          padding: const JournalInsets.only(top: 8),
                          child: Wrap(
                            spacing: 4,
                            runSpacing: 4,
                            children: [
                              if (mark != null) MarkPill(mark),
                              if (absence != null)
                                Pill(
                                  '${absence.hours} ч · ${absence.excused ? 'по уважительной' : 'без уважительной'}',
                                  tone: absenceTone(
                                    context,
                                    excused: absence.excused,
                                  ),
                                  icon: Icons.event_busy_outlined,
                                ),
                            ],
                          ),
                        ),
                      if (absence != null && absence.note.isNotEmpty)
                        Padding(
                          padding: const JournalInsets.only(top: 4),
                          child: Text(
                            absence.note,
                            style: tt.bodyMedium?.copyWith(color: fg),
                          ),
                        ),
                      if (bell != null && bell.hasBreak)
                        Padding(
                          padding: const JournalInsets.only(top: 4),
                          child: Text(
                            '${bell.lunchInside ? 'Обед' : 'Перерыв'} · ${shortRange(bell.breakStart!, bell.breakEnd!)}',
                            style: tt.labelMedium?.copyWith(color: muted),
                          ),
                        ),
                      for (final task in tasks)
                        TaskSummary(task: task, store: store, showKind: true),
                    ],
                  ),
                ),
                if (readOnly)
                  // Keep the timetable card layout without recording actions
                  // against an old or compared snapshot.
                  SizedBox(
                    width: JournalLayout.touchTarget,
                    height: JournalLayout.touchTarget,
                    child: ExcludeSemantics(
                      child: Icon(
                        Icons.event_busy_outlined,
                        size: 20,
                        color: muted,
                      ),
                    ),
                  )
                else
                  IconButton(
                    tooltip: absence == null
                        ? 'Отметить пропуск'
                        : 'Снять пропуск',
                    color: muted,
                    icon: Icon(
                      absence == null
                          ? Icons.event_busy_outlined
                          : Icons.event_available_rounded,
                      size: 20,
                    ),
                    onPressed: () =>
                        toggleLessonAbsence(context, store, date, slot),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
