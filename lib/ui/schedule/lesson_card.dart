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
import 'lesson_labels.dart';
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

  static String roomText(String room) => lessonRoomLabel(room);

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

    final badge = Semantics(
      label: past
          ? '${slot.number}-я пара, закончилась'
          : '${slot.number}-я пара',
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
            ? Icon(Icons.check_rounded, size: 20, color: cs.onSurfaceVariant)
            : FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${slot.number}',
                  style: tt.titleMedium?.copyWith(
                    color: highlighted ? cs.onPrimary : cs.onSurface,
                    fontWeight: JournalType.heading,
                  ),
                ),
              ),
      ),
    );
    final hasMeta = bell != null || state != null;
    final meta = Wrap(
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
              color: highlighted ? cs.primary : cs.surfaceContainer,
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
    );
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (final (index, subject) in slot.subjects.indexed) ...[
          if (index > 0) const SizedBox(height: JournalLayout.space2),
          Text(
            subject,
            style: tt.titleLarge?.copyWith(
              color: fg,
              fontWeight: JournalType.heading,
            ),
          ),
          for (final entry in slot.entries.where((e) => e.subject == subject))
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
                    tone: absenceTone(context, excused: absence.excused),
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
    );
    final action = readOnly
        ?
          // Keep the timetable card layout without recording actions
          // against an old or compared snapshot.
          SizedBox(
            width: JournalLayout.touchTarget,
            height: JournalLayout.touchTarget,
            child: ExcludeSemantics(
              child: Icon(Icons.event_busy_outlined, size: 20, color: muted),
            ),
          )
        : IconButton(
            style: IconButton.styleFrom(
              fixedSize: const Size.square(JournalLayout.touchTarget),
            ),
            tooltip: absence == null ? 'Отметить пропуск' : 'Снять пропуск',
            color: muted,
            icon: Icon(
              absence == null
                  ? Icons.event_busy_outlined
                  : Icons.event_available_rounded,
              size: 20,
            ),
            onPressed: () => toggleLessonAbsence(context, store, date, slot),
          );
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
            child: LayoutBuilder(
              builder: (context, box) {
                final labelScale =
                    MediaQuery.textScalerOf(context).scale(16) / 16;
                // На узкой шкале времени оставляем названию и подгруппам
                // всю строку, а быстрый пропуск сохраняет свою область нажатия.
                if (box.maxWidth / labelScale < 186) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          badge,
                          const SizedBox(width: JournalLayout.space2),
                          Expanded(child: meta),
                          action,
                        ],
                      ),
                      const SizedBox(height: JournalLayout.space2),
                      Padding(
                        padding: const JournalInsets.only(
                          right: JournalLayout.space2,
                        ),
                        child: details,
                      ),
                    ],
                  );
                }
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    badge,
                    const SizedBox(width: JournalLayout.space2),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (hasMeta) ...[
                            meta,
                            const SizedBox(height: JournalLayout.space1),
                          ],
                          details,
                        ],
                      ),
                    ),
                    action,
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
