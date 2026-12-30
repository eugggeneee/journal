import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../app/current_lesson.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/pickers.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart';

/// Кнопка «Пропуск»: правка существующего — полная форма, новый — быстрая шторка.
Future<void> showAbsenceSheet(
  BuildContext context, {
  Absence? edit,
  DateTime? date,
  int? lesson,
}) {
  if (edit != null) return showAbsenceForm(context, edit: edit);
  final now = minskClock(journalNow());
  final active = date == null && lesson == null
      ? currentLessonForForm(context, now)
      : null;
  return showAdaptiveSheet<void>(
    context,
    (_) => _QuickAbsence(
      date: date ?? dateOnly(now),
      lesson: lesson ?? active?.slot.number,
      initialSchedule: active?.schedule,
    ),
  );
}

/// Быстрая шторка для одной пары из расписания.
Future<void> showLessonAbsence(
  BuildContext context,
  DateTime date,
  LessonSlot slot,
) => showAdaptiveSheet<void>(
  context,
  (_) => _QuickAbsence(date: date, fixedSlots: [slot]),
);

/// Быстрая шторка для всего дня.
Future<void> showWholeDayAbsence(
  BuildContext context,
  DateTime date,
  List<LessonSlot> slots,
) => showAdaptiveSheet<void>(
  context,
  (_) => _QuickAbsence(date: date, fixedSlots: slots, wholeDay: true),
);

/// Полная форма: дата, пара, предмет, часы, причина и заметка.
Future<void> showAbsenceForm(
  BuildContext context, {
  Absence? edit,
  DateTime? date,
  int? lesson,
  String? subject,
  int? hours,
}) => showAdaptiveSheet<void>(
  context,
  (_) => _AbsenceForm(
    edit: edit,
    date: date,
    lesson: lesson,
    subject: subject,
    hours: hours,
  ),
  allowDragDismiss: false,
);

// ═════════════════════════ быстрая шторка ═════════════════════════

/// Маленькая шторка: выбрали «без уважительной» или «по уважительной» — пропуск сразу сохранён.
class _QuickAbsence extends StatefulWidget {
  const _QuickAbsence({
    required this.date,
    this.fixedSlots,
    this.wholeDay = false,
    this.lesson,
    this.initialSchedule,
  });
  final DateTime date;
  final DaySchedule? initialSchedule;

  /// Если задано — пары уже известны (нажали на пару или «Весь день»), выбор пар скрыт.
  final List<LessonSlot>? fixedSlots;
  final bool wholeDay;
  final int? lesson;

  @override
  State<_QuickAbsence> createState() => _QuickAbsenceState();
}

class _QuickAbsenceState extends State<_QuickAbsence> {
  late DateTime date = widget.date;
  late DaySchedule? _initialSchedule = widget.initialSchedule;
  late int hours = StoreScope.of(context).settings.absenceHours;
  bool whole = true;
  final Set<int> picked = {};
  String manualSubject = '';
  String? subjectPick;

  bool get _locked => widget.fixedSlots != null;

  @override
  void initState() {
    super.initState();
    final n = widget.lesson ?? 0;
    if (!_locked && n > 0) {
      whole = false;
      picked.add(n);
    }
  }

  DaySchedule? _schedule() {
    if (_initialSchedule case final schedule?) return schedule;
    final store = StoreScope.of(context);
    final s = store.cachedSchedule(store.settings.group, date);
    return (s == null || s.slots.isEmpty) ? null : s;
  }

  /// Какие пары будут отмечены. null — расписания нет, нужен предмет вручную.
  List<LessonSlot>? _slots(DaySchedule? sched) {
    if (_locked) return widget.fixedSlots;
    if (sched == null) return null;
    if (whole) return sched.slots;
    return [
      for (final s in sched.slots)
        if (picked.contains(s.number)) s,
    ];
  }

  bool _canSave(List<LessonSlot>? slots) =>
      slots != null ? slots.isNotEmpty : manualSubject.isNotEmpty;

  String _subjectFor(LessonSlot s) {
    final pick = subjectPick;
    final fixed = widget.fixedSlots;
    if (pick != null &&
        fixed != null &&
        fixed.length == 1 &&
        s.subjects.contains(pick))
      return pick;
    return s.subject;
  }

  void _commit(bool excused, DaySchedule? sched) {
    final slots = _slots(sched);
    if (!_canSave(slots)) return;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final before = store.snapshotDay(date);

    final items = <Absence>[];
    if (slots != null) {
      for (final s in slots) {
        final old = store.absenceFor(date, s.number);
        items.add(
          Absence(
            id: old?.id ?? newId(),
            date: date,
            lesson: s.number,
            subject: _subjectFor(s),
            hours: hours,
            excused: excused,
            note: old?.note ?? '',
          ),
        );
      }
    } else {
      items.add(
        Absence(
          id: newId(),
          date: date,
          lesson: 0,
          subject: manualSubject,
          hours: hours,
          excused: excused,
        ),
      );
    }

    store.saveAbsences(items);
    Haptics.medium();
    Navigator.of(context).pop();

    final total = items.fold<int>(0, (sum, a) => sum + a.hours);
    final kind = excused ? 'по уважительной' : 'без уважительной';
    final msg = items.length == 1
        ? 'Пропуск: ${hoursText(total)} · $kind'
        : 'Пропуск: ${pairsText(items.length)} · ${hoursText(total)} · $kind';
    showUndo(messenger, msg, () => store.restoreDay(date, before));
  }

  void _openDetails() {
    final host = Navigator.of(context).context;
    final d = date;
    int? lesson;
    String? subject;
    final fixed = widget.fixedSlots;
    if (fixed != null && fixed.length == 1) {
      lesson = fixed.first.number;
      subject = _subjectFor(fixed.first);
    } else if (!_locked && !whole && picked.length == 1) {
      lesson = picked.first;
      final slots = _slots(_schedule());
      if (slots?.length == 1) subject = slots!.single.subject;
    } else if (!_locked && _schedule() == null && manualSubject.isNotEmpty) {
      subject = manualSubject;
    }
    Navigator.of(context).pop();
    showAbsenceForm(
      host,
      date: d,
      lesson: lesson,
      subject: subject,
      hours: hours,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final sched = _locked ? null : _schedule();
    final slots = _slots(sched);
    final manual = !_locked && sched == null;
    final canSave = _canSave(slots);

    final fixed = widget.fixedSlots;
    final single = fixed != null && fixed.length == 1 ? fixed.first : null;
    String title;
    String? subtitle;
    if (single != null) {
      title = single.subjects.join(' / ');
      subtitle = '${single.number}-я пара · ${dayCaption(date)}';
    } else if (widget.wholeDay) {
      title = 'Пропуск всего дня';
      subtitle = '${dayCaption(date)} · ${pairsText(fixed!.length)}';
    } else {
      title = 'Новый пропуск';
      subtitle = 'Выберите причину, чтобы сохранить';
    }

    final already = slots == null
        ? 0
        : slots.where((s) => store.absenceFor(date, s.number) != null).length;
    final totalHours = (slots?.length ?? 1) * hours;

    final choices = ExcuseChoices(
      enabled: canSave,
      onChoice: (value) => _commit(value, sched),
    );
    final compact = _compactAbsenceChrome(context);
    final pinChoices = !compact;
    final scrollHeading = compact || title.length > 56;
    return SheetScaffold(
      title: title,
      subtitle: subtitle,
      leading: IconBox(icon: Icons.event_busy_rounded, size: 52),
      scrollHeader: scrollHeading,
      footer: pinChoices ? choices : null,
      children: [
        if (!_locked) ...[
          FieldLabel('Дата', trailing: dayCaption(date), top: 8),
          DayChips(
            date: date,
            onChanged: (d) => setState(() {
              date = d;
              _initialSchedule = null;
              whole = true;
              picked.clear();
              manualSubject = '';
            }),
          ),
        ],
        if (!_locked && sched != null) ..._scope(context, store, sched),
        Smooth(
          child: manual
              ? Column(
                  key: const ValueKey('manual'),
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 16),
                    SubjectPicker(
                      key: const ValueKey('absence-manual-subject'),
                      selected: manualSubject,
                      onSelect: (s) => setState(() => manualSubject = s),
                    ),
                    Padding(
                      padding: const JournalInsets.only(
                        top: JournalLayout.itemGap,
                      ),
                      child: Text(
                        'На эту дату расписания нет — укажите предмет.',
                        style: context.tt.bodySmall?.copyWith(
                          color: context.cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                )
              : const SizedBox.shrink(key: ValueKey('manual-none')),
        ),
        if (single != null && single.subjects.length > 1) ...[
          const FieldLabel('Какой предмет?', top: 8),
          ChoiceList<String>(
            options: [for (final s in single.subjects) MenuOption(s, s)],
            value: subjectPick ?? single.subject,
            onChanged: (s) => setState(() => subjectPick = s),
          ),
        ],
        FieldLabel(
          'Сколько часов',
          trailing: (slots != null && slots.length > 1)
              ? 'всего ${hoursText(totalHours)}'
              : null,
          top: _locked && !(single != null && single.subjects.length > 1)
              ? 8
              : 20,
        ),
        _AbsenceHours(
          hours: hours,
          onChanged: (value) => setState(() => hours = value),
        ),
        Smooth(
          child: already > 0
              ? Padding(
                  key: ValueKey('already-$already'),
                  padding: const JournalInsets.fromLTRB(4, 10, 4, 0),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 18,
                        color: context.cs.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          already == 1
                              ? 'Одна из пар уже отмечена — отметка заменится.'
                              : 'Часть пар уже отмечена — их отметки заменятся.',
                          style: context.tt.bodySmall?.copyWith(
                            color: context.cs.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('already-none')),
        ),
        if (!widget.wholeDay)
          Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const JournalInsets.only(top: 8),
              child: TextButton.icon(
                onPressed: _openDetails,
                icon: const Icon(Icons.tune_rounded, size: 20),
                label: const Text('Подробнее'),
              ),
            ),
          ),
        if (!pinChoices) choices,
      ],
    );
  }

  List<Widget> _scope(BuildContext context, AppStore store, DaySchedule sched) {
    final cs = context.cs;
    final names = [
      for (final s in sched.slots)
        if (picked.contains(s.number)) s.subject,
    ].join(', ');
    return [
      const FieldLabel('Что пропустили'),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          ChoiceTag(
            label: 'Весь день · ${pairsText(sched.slots.length)}',
            icon: Icons.today_rounded,
            selected: whole,
            onTap: () => setState(() {
              whole = true;
              picked.clear();
            }),
          ),
        ],
      ),
      const SizedBox(height: 14),
      Wrap(
        spacing: 12,
        runSpacing: 12,
        children: [
          for (final s in sched.slots)
            ChoiceSquare(
              label: '${s.number}',
              semantics: '${s.number}-я пара',
              size: 52,
              selected: !whole && picked.contains(s.number),
              marked: store.absenceFor(date, s.number) != null,
              tone: neutralTone(context),
              accent: cs.primary,
              onTap: () => setState(() {
                if (whole) {
                  whole = false;
                  picked
                    ..clear()
                    ..add(s.number);
                } else if (picked.contains(s.number)) {
                  picked.remove(s.number);
                  if (picked.isEmpty) whole = true;
                } else {
                  picked.add(s.number);
                }
              }),
            ),
        ],
      ),
      Smooth(
        child: (!whole && names.isNotEmpty)
            ? Padding(
                key: const ValueKey('names'),
                padding: const JournalInsets.only(top: JournalLayout.itemGap),
                child: Text(
                  names,
                  style: context.tt.bodyMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              )
            : const SizedBox.shrink(key: ValueKey('names-none')),
      ),
    ];
  }
}

// ═════════════════════════ полная форма ═════════════════════════

class _AbsenceForm extends StatefulWidget {
  const _AbsenceForm({
    this.edit,
    this.date,
    this.lesson,
    this.subject,
    this.hours,
  });
  final Absence? edit;
  final DateTime? date;
  final int? lesson;
  final String? subject;
  final int? hours;
  @override
  State<_AbsenceForm> createState() => _AbsenceFormState();
}

class _AbsenceFormState extends State<_AbsenceForm> {
  late DateTime date = widget.edit?.date ?? widget.date ?? today();
  late int hours =
      widget.edit?.hours ??
      widget.hours ??
      StoreScope.of(context).settings.absenceHours;
  late bool excused = widget.edit?.excused ?? false;
  late final TextEditingController note = TextEditingController(
    text: widget.edit?.note ?? '',
  );
  late int lesson = widget.edit?.lesson ?? widget.lesson ?? 0;
  late String subject = widget.edit?.subject ?? widget.subject ?? '';

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  DaySchedule? _schedule() {
    final store = StoreScope.of(context);
    final s = store.cachedSchedule(store.settings.group, date);
    return (s == null || s.slots.isEmpty) ? null : s;
  }

  bool _manualSubject = false;

  void _selectSlot(DateTime day, int number) {
    final original = _schedule()?.slots
        .where((s) => s.number == lesson)
        .firstOrNull;
    if (subject.isNotEmpty &&
        (original == null || !original.subjects.contains(subject))) {
      _manualSubject = true;
    }
    setState(() {
      date = day;
      lesson = number;
      final hit = _schedule()?.slots
          .where((s) => s.number == number)
          .firstOrNull;
      if (!_manualSubject && hit != null) subject = hit.subject;
    });
  }

  bool get _canSave => subject.isNotEmpty || widget.edit != null;

  Future<void> _save() async {
    if (!_canSave) return;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final edit = widget.edit;
    final occupied = store.absenceFor(date, lesson);
    if (occupied != null && occupied.id != edit?.id) {
      final revision = store.absencesVersion;
      final records = store.absences;
      final replace = await confirmDialog(
        context,
        title: 'Заменить пропуск?',
        message:
            '${fullDate(date)}, $lesson-я пара. Предыдущая запись и её примечание будут заменены.',
        confirmLabel: 'Заменить',
        destructive: true,
      );
      if (!mounted ||
          !replace ||
          revision != store.absencesVersion ||
          !identical(records, store.absences))
        return;
    }
    final beforeNew = store.snapshotDay(date);
    final beforeOld = (edit != null && !sameDay(edit.date, date))
        ? store.snapshotDay(edit.date)
        : null;

    store.saveAbsence(
      Absence(
        id: edit?.id ?? newId(),
        date: date,
        lesson: lesson,
        subject: subject,
        hours: hours,
        excused: excused,
        note: note.text.trim(),
      ),
    );
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(
      messenger,
      edit == null
          ? 'Пропуск добавлен · ${hoursText(hours)}'
          : 'Пропуск изменён',
      () => store.restoreDays({
        date: beforeNew,
        if (beforeOld != null) edit!.date: beforeOld,
      }),
    );
  }

  void _delete() {
    final a = widget.edit!;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final before = store.snapshotDay(a.date);
    store.deleteAbsence(a.id);
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(
      messenger,
      'Пропуск удалён',
      () => store.restoreDay(a.date, before),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sched = _schedule();
    final editing = widget.edit != null;
    final suggested = <String>[
      if (sched != null)
        for (final s in sched.slots) ...s.subjects,
    ];

    final compact = _compactAbsenceChrome(context);
    final reasonTone = absenceTone(context, excused: excused);
    final removeTone = absenceTone(context, excused: false);
    final actions = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        MotionSize(
          duration: Motion.shape,
          child: _canSave
              ? const SizedBox(width: double.infinity)
              : Padding(
                  padding: const JournalInsets.only(bottom: 10),
                  child: Text(
                    'Выберите предмет',
                    style: context.tt.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
        SizedBox(
          width: double.infinity,
          child: FilledButton.icon(
            icon: const Icon(Icons.check_rounded, size: 22),
            onPressed: _canSave ? _save : null,
            label: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                editing ? 'Готово' : 'Сохранить',
                maxLines: 1,
                softWrap: false,
              ),
            ),
          ),
        ),
      ],
    );
    return SheetScaffold(
      title: editing ? 'Изменить пропуск' : 'Новый пропуск',
      subtitle: 'Подробная форма',
      leading: CookieIcon(
        icon: excused ? Icons.verified_rounded : Icons.event_busy_rounded,
        size: 52,
        bg: reasonTone.bg,
        fg: reasonTone.fg,
      ),
      trailing: editing
          ? IconButton.filled(
              tooltip: 'Удалить пропуск',
              style: IconButton.styleFrom(
                backgroundColor: removeTone.bg,
                foregroundColor: removeTone.fg,
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            )
          : null,
      scrollHeader: compact,
      footer: compact ? null : actions,
      children: [
        FieldLabel('Дата', trailing: dayCaption(date), top: 8),
        DayChips(date: date, onChanged: (d) => _selectSlot(d, lesson)),
        const FieldLabel('Пара'),
        LayoutBuilder(
          builder: (context, box) {
            const gap = 4.0;
            final columns = box.maxWidth >= 8 * 48 + 7 * gap ? 8 : 4;
            final size = ((box.maxWidth - (columns - 1) * gap) / columns)
                .clamp(48.0, 64.0)
                .toDouble();
            return Wrap(
              spacing: gap,
              runSpacing: gap,
              children: [
                for (var n = 1; n <= 8; n++)
                  ChoiceSquare(
                    label: '$n',
                    semantics: '$n-я пара',
                    size: size,
                    selected: lesson == n,
                    tone: neutralTone(context),
                    accent: cs.primary,
                    onTap: () => _selectSlot(date, n),
                  ),
              ],
            );
          },
        ),
        Align(
          alignment: Alignment.centerLeft,
          child: ChoiceTag(
            label: 'Не указана',
            selected: lesson == 0,
            onTap: () => setState(() => lesson = 0),
          ),
        ),
        const SizedBox(height: 20),
        SubjectPicker(
          selected: subject,
          suggested: suggested,
          onSelect: (s) => setState(() {
            _manualSubject = true;
            subject = s;
          }),
        ),
        if (lesson > 0 &&
            sched != null &&
            sched.slots.any(
              (s) => s.number == lesson && !s.subjects.contains(subject),
            ))
          Padding(
            padding: const JournalInsets.only(top: JournalLayout.itemGap),
            child: Semantics(
              liveRegion: true,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(width: JournalLayout.itemGap),
                  Expanded(
                    child: Text(
                      'Предмет отличается от расписания. Проверьте выбор перед сохранением.',
                      style: context.tt.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        const FieldLabel('Сколько часов'),
        _AbsenceHours(
          hours: hours,
          onChanged: (value) => setState(() => hours = value),
        ),
        const FieldLabel('Причина'),
        ExcuseChoices(
          selected: excused,
          onChoice: (value) => setState(() => excused = value),
        ),
        const SizedBox(height: 20),
        TextField(
          controller: note,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Заметка',
            hintText: 'Необязательно',
            prefixIcon: Icon(Icons.notes_rounded),
          ),
        ),
        if (compact) ...[const SizedBox(height: 16), actions],
      ],
    );
  }
}

bool _compactAbsenceChrome(BuildContext context) {
  final media = MediaQuery.of(context);
  final viewHeight =
      media.size.height - media.viewInsets.bottom - media.padding.vertical;
  return viewHeight < 540 ||
      media.textScaler.scale(16) >= 24 ||
      media.size.width < 340;
}

class _AbsenceHours extends StatelessWidget {
  const _AbsenceHours({required this.hours, required this.onChanged});

  final int hours;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => ExpressiveSwitch<int>(
    segments: const [
      ButtonSegment(value: 1, label: Text('1 час')),
      ButtonSegment(value: 2, label: Text('2 часа')),
    ],
    value: hours,
    onChanged: onChanged,
  );
}
