import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../logic/bells.dart';
import '../absences/absence_sheet.dart';
import '../app/scope.dart';
import '../app/widget_tracking.dart' show LessonTrackingButton;
import '../app/reminder_field.dart';
import '../grades/grade_sheet.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/pickers.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart';
import '../tasks/task_sheet.dart';
import '../tasks/task_tile.dart';
import 'marks.dart';
import 'lesson_labels.dart';

/// Действия с парой: пропуск (причина и часы), снять пропуск, добавить отметку.
Future<void> showLessonSheet(
  BuildContext context,
  DateTime date,
  LessonSlot slot, {
  String? initialSubject,
}) async {
  // Before the new sheet has painted its barrier, another pointer or
  // accessibility activation can reach the old source. The Navigator
  // already knows the source route is covered at that instant.
  if (ModalRoute.of(context)?.isCurrent == false) return;
  await showAdaptiveSheet<void>(
    context,
    (_) =>
        LessonDetails(date: date, slot: slot, initialSubject: initialSubject),
  );
}

/// Одна форма подробностей занятия во всех размерах окна.
class LessonDetails extends StatefulWidget {
  const LessonDetails({
    super.key,
    required this.date,
    required this.slot,
    this.initialSubject,
  });
  final String? initialSubject;
  final DateTime date;
  final LessonSlot slot;
  @override
  State<LessonDetails> createState() => _LessonDetailsState();
}

class _LessonDetailsState extends State<LessonDetails> {
  late String subject = widget.slot.subjects.contains(widget.initialSubject)
      ? widget.initialSubject!
      : widget.slot.subject;
  int? _hours;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final slot = widget.slot;
    final date = widget.date;
    final cs = context.cs;
    final absence = store.absenceFor(date, slot.number);
    final hours = absence?.hours ?? _hours ?? store.settings.absenceHours;
    final multi = slot.subjects.length > 1;
    final current = absence?.subject ?? subject;

    void mark({required bool excused}) {
      Haptics.medium();
      store.saveAbsence(
        Absence(
          id: absence?.id ?? newId(),
          date: date,
          lesson: slot.number,
          subject: current,
          hours: hours,
          excused: excused,
          note: absence?.note ?? '',
        ),
      );
    }

    void setHours(int h) {
      Haptics.selection();
      if (absence == null) {
        setState(() => _hours = h);
      } else {
        store.saveAbsence(absence.copyWith(hours: h));
      }
    }

    void remove() {
      final m = ScaffoldMessenger.of(context);
      final before = store.snapshotDay(date);
      store.deleteAbsence(absence!.id);
      Haptics.light();
      Navigator.of(context).pop();
      showUndo(m, 'Пропуск снят', () => store.restoreDay(date, before));
    }

    final bell = store.bellFor(date, slot.number);
    final profile = store.bellProfileFor(date);
    final dayMark = store.markFor(date, slot.number);
    final gap = bell == null ? null : gapLabel(profile, slot.number);
    final lessonTasks = store.tasksForLesson(date, slot.number);

    final info = <Widget>[
      if (bell != null)
        Padding(
          padding: const JournalInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 36,
                height: 36,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  Icons.schedule_rounded,
                  size: 20,
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      slotRange(bell),
                      style: context.tt.bodyLarge?.copyWith(
                        color: cs.onSurface,
                        fontWeight: JournalType.emphasis,
                      ),
                    ),
                    if (bell.hasBreak)
                      Text(
                        'Две половины ${halvesText(bell)}: ${fmtMin(bell.start)}–${fmtMin(bell.breakStart!)} и ${fmtMin(bell.breakEnd!)}–${fmtMin(bell.end)}, между ними ${innerBreakWord(bell)} ${minText(bell.breakMinutes)}',
                        style: context.tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    if (gap != null)
                      Text(
                        'После пары: ${gap.toLowerCase()}',
                        style: context.tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      for (final e in slot.entries)
        if (e.room.isNotEmpty || e.teacher.isNotEmpty)
          Padding(
            padding: const JournalInsets.symmetric(
              horizontal: 12,
              vertical: 12,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBox(
                  icon: e.room.isEmpty
                      ? Icons.person_outline_rounded
                      : Icons.meeting_room_rounded,
                  size: 36,
                ),
                const SizedBox(width: JournalLayout.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (multi) ...[
                        Text(
                          e.subject,
                          style: context.tt.labelLarge?.copyWith(
                            color: cs.onSurface,
                            fontWeight: JournalType.emphasis,
                          ),
                        ),
                        const SizedBox(height: JournalLayout.space1),
                      ],
                      Text(
                        [
                          if (e.room.isNotEmpty) lessonRoomLabel(e.room),
                          if (e.teacher.isNotEmpty) e.teacher,
                        ].join(' · '),
                        style: context.tt.bodyLarge?.copyWith(
                          color: multi ? cs.onSurfaceVariant : cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
    ];

    void openAction(void Function(BuildContext) action) {
      // The old sheet still paints while the editor enters. Only the first
      // action may pop it; a repeated callback cannot replace the new editor.
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      final nav = Navigator.of(context);
      final host = nav.context;
      nav.pop();
      action(host);
    }

    // A subgroup title is real schedule data and can span many lines. Keep
    // every subject readable without reserving the whole sheet for its heading.
    return SheetScaffold(
      scrollHeader: true,
      title: slot.subjects.join(' / '),
      subtitle: '${slot.number}-я пара · ${dayCaption(date)}',
      leading: const CookieIcon(icon: Icons.menu_book_outlined, size: 48),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: const Icon(Icons.star_outline_rounded),
          label: const Text('Добавить отметку по предмету'),
          onPressed: () => openAction(
            (host) => showGradeSheet(host, subject: subject, date: date),
          ),
        ),
      ),
      children: [
        LessonTrackingButton(date: date, slot: slot),
        if (info.isNotEmpty)
          JournalGroup(
            key: const ValueKey('lesson-information-group'),
            header: const SectionHeader('О паре', top: 0),
            children: info,
          ),
        Smooth(
          child: multi
              ? Column(
                  key: const ValueKey('subject-pick'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const FieldLabel('Какой предмет?', top: 12),
                    ChoiceList<String>(
                      options: [
                        for (final s in slot.subjects) MenuOption(s, s),
                      ],
                      value: subject,
                      onChanged: (s) => setState(() => subject = s),
                    ),
                  ],
                )
              : const SizedBox.shrink(key: ValueKey('subject-none')),
        ),
        FieldLabel(
          absence == null
              ? 'Отметить пропуск'
              : (absence.subject.isNotEmpty && absence.subject != subject
                    ? 'Пропуск · ${absence.subject}'
                    : 'Пропуск'),
          top: 16,
          trailing: absence == null ? null : hoursText(absence.hours),
        ),
        ExpressiveSwitch<int>(
          segments: const [
            ButtonSegment(value: 1, label: Text('1 час')),
            ButtonSegment(value: 2, label: Text('2 часа (пара)')),
          ],
          value: hours,
          onChanged: setHours,
        ),
        const SizedBox(height: 12),
        ExcuseChoices(
          selected: absence?.excused,
          onChoice: (value) => mark(excused: value),
        ),
        Smooth(
          child: absence != null
              ? Padding(
                  key: const ValueKey('absence-actions'),
                  padding: const JournalInsets.only(top: 8),
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: cs.error),
                        icon: const Icon(Icons.event_available_rounded),
                        label: const Text('Снять пропуск'),
                        onPressed: remove,
                      ),
                      TextButton(
                        onPressed: () => openAction(
                          (host) => showAbsenceForm(host, edit: absence),
                        ),
                        child: const Text('Подробнее'),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('absence-none')),
        ),
        PairReminder(day: date, number: slot.number),
        const FieldLabel('Пометка', top: 16),
        LayoutBuilder(
          builder: (context, box) {
            final summary = dayMark == null
                ? Text(
                    'ОКР, зачёт, практика или своя',
                    style: context.tt.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  )
                : Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: MarkPill(dayMark),
                  );
            final action = FilledButton.tonalIcon(
              style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
              icon: Icon(
                dayMark == null
                    ? Icons.bookmark_add_outlined
                    : Icons.edit_outlined,
                size: 20,
              ),
              label: Text(dayMark == null ? 'Добавить' : 'Изменить'),
              onPressed: () => openAction(
                (host) => showMarkSheet(
                  host,
                  date,
                  lesson: slot.number,
                  edit: dayMark,
                ),
              ),
            );
            final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (box.maxWidth / scale < 240) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [summary, const SizedBox(height: 8), action],
              );
            }
            return Row(
              children: [
                Expanded(child: summary),
                const SizedBox(width: 12),
                ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: box.maxWidth * .6),
                  child: action,
                ),
              ],
            );
          },
        ),
        FieldLabel(
          'Задания',
          top: 16,
          trailing: lessonTasks.isEmpty ? null : '${lessonTasks.length}',
        ),
        for (final t in lessonTasks)
          Padding(
            padding: const JournalInsets.only(bottom: 4),
            child: InkWell(
              borderRadius: BorderRadius.circular(JournalLayout.panelRadius),
              onTap: () => openAction((host) => showTaskSheet(host, edit: t)),
              child: TaskSummary(task: t, store: store),
            ),
          ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hw in const [true, false])
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(minimumSize: const Size(64, 48)),
                icon: Icon(
                  hw ? Icons.menu_book_rounded : Icons.sticky_note_2_rounded,
                  size: 20,
                ),
                label: Text(hw ? 'Домашнее задание' : 'Заметка'),
                onPressed: () => openAction(
                  (host) => showTaskSheet(
                    host,
                    lessonDate: date,
                    lesson: slot.number,
                    subject: subject,
                    homework: hw,
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}
