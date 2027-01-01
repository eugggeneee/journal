import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../app/current_lesson.dart';
import '../app/scope.dart';
import '../app/reminder_field.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/pickers.dart';
import '../kit/sheets/sheet.dart';

/// Добавление и правка задания. Если открыто с пары, задание привязывается к ней и к её предмету.
Future<void> showTaskSheet(
  BuildContext context, {
  Task? edit,
  DateTime? lessonDate,
  int lesson = 0,
  String? subject,
  bool homework = true,
}) {
  final now = minskClock(journalNow());
  final slot =
      edit == null && lessonDate == null && lesson == 0 && subject == null
      ? currentLessonForForm(context, now)?.slot
      : null;
  return showAdaptiveSheet<void>(
    context,
    (_) => _TaskForm(
      edit: edit,
      inferredLesson: slot != null,
      lessonDate: lessonDate ?? (slot == null ? null : dateOnly(now)),
      lesson: slot?.number ?? lesson,
      subject: subject ?? slot?.subject,
      homework: homework,
    ),
    allowDragDismiss: false,
  );
}

class _TaskForm extends StatefulWidget {
  const _TaskForm({
    this.inferredLesson = false,
    this.edit,
    this.lessonDate,
    this.lesson = 0,
    this.subject,
    this.homework = true,
  });
  final bool inferredLesson;
  final Task? edit;
  final DateTime? lessonDate;
  final int lesson;
  final String? subject;
  final bool homework;
  @override
  State<_TaskForm> createState() => _TaskFormState();
}

class _TaskFormState extends State<_TaskForm> {
  late final TextEditingController text = TextEditingController(
    text: widget.edit?.text ?? '',
  );
  late String subject = widget.edit?.subject ?? widget.subject ?? '';
  late bool homework = widget.edit?.homework ?? widget.homework;
  bool _editedReminder = false;
  int? _rule;
  late DateTime due = widget.edit?.due ?? _defaultDue();

  int? _effectiveRule(AppStore store) {
    if (_editedReminder) return _rule;
    if (widget.edit != null) return store.personal['task/${widget.edit!.id}'];
    final minutes = store.morningHour * 60;
    if (!store.newTaskAlerts ||
        !DateTime(
          due.year,
          due.month,
          due.day,
          0,
          minutes,
        ).isAfter(journalNow()))
      return null;
    return minutes;
  }

  bool _manualDue = false;

  void _setDue(DateTime value) => setState(() {
    _manualDue = true;
    due = value;
  });

  void _setKind(bool value) => setState(() {
    homework = value;
    if (widget.edit == null && !_manualDue) due = _defaultDue();
  });

  DateTime _defaultDue() {
    final base = widget.inferredLesson ? today() : widget.lessonDate ?? today();
    // Домашнее задание обычно сдают к следующему дню, заметка («принести тетрадь») нужна к самой паре.
    return homework
        ? addDays(base.isBefore(today()) ? today() : base, 1)
        : (base.isBefore(today()) ? today() : base);
  }

  late bool _canSave;

  void _updateSaveState() {
    final canSave = text.text.trim().isNotEmpty;
    if (_canSave == canSave) return;
    setState(() => _canSave = canSave);
  }

  @override
  void initState() {
    super.initState();
    // Печать и перемещение курсора не требуют перекладывать всю шторку.
    _canSave = text.text.trim().isNotEmpty;
    text.addListener(_updateSaveState);
  }

  @override
  void dispose() {
    text.removeListener(_updateSaveState);
    text.dispose();
    super.dispose();
  }

  void _commit() {
    if (!_canSave) return;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final old = widget.edit;
    final t = Task(
      id: old?.id ?? newId(),
      text: text.text.trim(),
      due: due,
      subject: subject,
      date: old?.date ?? widget.lessonDate,
      lesson: old?.lesson ?? widget.lesson,
      homework: homework,
      done: old?.done ?? false,
    );
    final key = 'task/${t.id}';
    final oldRule = store.personal[key];
    store.saveTask(t);
    final changed = _editedReminder || (old == null && store.newTaskAlerts);
    if (changed) store.setPersonal(key, _effectiveRule(store));
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(
      messenger,
      old == null ? 'Задание добавлено' : 'Задание изменено',
      () {
        if (changed) store.setPersonal(key, oldRule);
        old == null ? store.deleteTask(t.id) : store.saveTask(old);
      },
    );
  }

  void _delete() {
    final t = widget.edit!;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final undo = store.deleteTask(t.id);
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(messenger, 'Задание удалено', undo);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final editing = widget.edit != null;
    final lessonDate = widget.edit?.date ?? widget.lessonDate;
    final lesson = widget.edit?.lesson ?? widget.lesson;
    final sched = lessonDate == null
        ? null
        : store.cachedSchedule(store.settings.group, lessonDate);
    final suggested = <String>[
      if (sched != null)
        for (final s in sched.slots) ...s.subjects,
    ];
    final t = today();
    final custom =
        !sameDay(due, t) &&
        !sameDay(due, addDays(t, 1)) &&
        !sameDay(due, addDays(t, 7));

    final media = MediaQuery.of(context);
    final viewport =
        media.size.height - media.viewInsets.bottom - media.padding.vertical;
    final scale = media.textScaler.scale(16) / 16;
    final compactFooter = viewport < 210 + (scale - 1) * 55;
    final actions = SizedBox(
      width: double.infinity,
      child: FilledButton.icon(
        icon: const Icon(Icons.check_rounded, size: 22),
        onPressed: _canSave ? _commit : null,
        label: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            editing ? 'Готово' : 'Сохранить',
            maxLines: 1,
            softWrap: false,
          ),
        ),
      ),
    );
    return SheetScaffold(
      title: editing ? 'Изменить задание' : 'Новое задание',
      scrollHeader:
          viewport < 380 + 65 * scale || media.size.width / scale < 250,
      subtitle: lesson > 0 && lessonDate != null
          ? '$lesson-я пара · ${shortDate(lessonDate)}'
          : 'Со сроком и напоминанием на главной',
      leading: CookieIcon(
        icon: homework
            ? Icons.menu_book_outlined
            : Icons.sticky_note_2_outlined,
        size: 56,
      ),
      trailing: editing
          ? IconButton.filled(
              tooltip: 'Удалить задание',
              style: IconButton.styleFrom(
                backgroundColor: cs.errorContainer,
                foregroundColor: cs.onErrorContainer,
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            )
          : null,
      footer: compactFooter ? null : actions,
      children: [
        TextField(
          controller: text,
          autofocus: !editing,
          minLines: 1,
          maxLines: 4,
          style: context.tt.titleMedium,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: homework ? 'Что задано' : 'Что запомнить',
            hintText: homework
                ? 'Например, «параграф 5, задачи 3–7»'
                : 'Например, «принести тетрадь»',
            filled: true,
            fillColor: cs.surfaceContainerHighest,
            floatingLabelBehavior: FloatingLabelBehavior.always,
            contentPadding: const JournalInsets.all(20),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
              borderSide: BorderSide.none,
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
              borderSide: BorderSide.none,
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
              borderSide: BorderSide(color: cs.primary, width: 2),
            ),
            errorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
              borderSide: BorderSide(color: cs.error),
            ),
            focusedErrorBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
              borderSide: BorderSide(color: cs.error, width: 2),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceTag(
              label: 'Домашнее задание',
              // ChoiceChip измеряет высоту до вычета места для значка.
              // На узком экране заранее даём подписи две строки.
              labelMaxWidth: media.size.width / scale < 180
                  ? media.textScaler.scale(80)
                  : null,
              icon: Icons.menu_book_rounded,
              selected: homework,
              onTap: () => _setKind(true),
            ),
            ChoiceTag(
              label: 'Заметка',
              icon: Icons.sticky_note_2_rounded,
              selected: !homework,
              onTap: () => _setKind(false),
            ),
          ],
        ),
        FieldLabel('Срок', trailing: dueLabel(due)),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceTag(
              label: 'Сегодня',
              icon: Icons.today_rounded,
              selected: sameDay(due, t),
              onTap: () => _setDue(t),
            ),
            ChoiceTag(
              label: 'Завтра',
              icon: Icons.event_rounded,
              selected: sameDay(due, addDays(t, 1)),
              onTap: () => _setDue(addDays(t, 1)),
            ),
            ChoiceTag(
              label: 'Через неделю',
              icon: Icons.date_range_rounded,
              selected: sameDay(due, addDays(t, 7)),
              onTap: () => _setDue(addDays(t, 7)),
            ),
            ChoiceTag(
              label: custom
                  ? '${weekdayShort(due)}, ${shortDate(due)}'
                  : 'Выбрать дату',
              icon: Icons.calendar_month_rounded,
              selected: custom,
              onTap: () async {
                final d = await pickDay(context, due);
                if (mounted && d != null) _setDue(dateOnly(d));
              },
            ),
          ],
        ),
        ReminderField(
          day: due,
          mark: false,
          rule: _effectiveRule(store),
          onChanged: (v) => setState(() {
            _editedReminder = true;
            _rule = v;
          }),
        ),
        const SizedBox(height: 20),
        SubjectPicker(
          selected: subject,
          suggested: suggested,
          label: 'Предмет (необязательно)',
          onSelect: (s) => setState(() => subject = s),
        ),
        if (compactFooter) ...[const SizedBox(height: 16), actions],
      ],
    );
  }

  static String dueLabel(DateTime d) => '${relativeDay(d)}, ${shortDate(d)}';
}
