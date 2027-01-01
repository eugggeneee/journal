import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../app/scope.dart';
import '../app/reminder_field.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/pickers.dart';
import '../kit/sheets/sheet.dart';
import '../kit/sheets/select_sheet.dart';

/// Пометка к дате: «ОКР», «Зачёт», «Практика» или своя. Можно на весь день или на конкретную пару —
/// и на любую дату, даже если расписания на неё нет.
Future<void> showMarkSheet(
  BuildContext context,
  DateTime date, {
  int? lesson,
  DayMark? edit,
  bool customEntry = false,
}) => showAdaptiveSheet<void>(
  context,
  (_) => _MarkSheet(
    date: date,
    lesson: lesson,
    edit: edit,
    customEntry: customEntry,
  ),
  allowDragDismiss: false,
);

IconData markIcon(String label) =>
    label == kShortDayMark ? Icons.timelapse_rounded : Icons.bookmark_rounded;

Tone markTone(BuildContext context) =>
    Tone(context.cs.surfaceContainerHigh, context.cs.onSurfaceVariant);

/// Компактный сценарий для выходного/пустого дня: сначала показываем нижнее
/// меню с частыми вариантами, а произвольный текст открываем в полном редакторе.
/// Пометка сохраняется на весь день и не зависит от наличия расписания.
Future<void> showRestDayMarkMenu(BuildContext context, DateTime date) {
  final store = StoreScope.of(context);
  final existing = store.markFor(date, 0);
  return showSelectSheet<int>(
    context,
    title: existing == null ? 'Добавить пометку' : 'Пометка на день',
    subtitle: dayCaption(date),
    options: [
      for (var i = 0; i < kMarkPresets.length; i++)
        MenuOption(i, kMarkPresets[i], icon: markIcon(kMarkPresets[i])),
      const MenuOption(99, 'Своя пометка', icon: Icons.edit_rounded),
    ],
    actions: existing == null
        ? const []
        : [
            MenuAction(
              icon: Icons.edit_outlined,
              label: 'Изменить текущую',
              onTap: () => showMarkSheet(context, date, edit: existing),
            ),
          ],
    onSelected: (index) {
      if (index == 99) {
        showMarkSheet(context, date, edit: existing);
        return;
      }
      final label = kMarkPresets[index];
      final before = store.snapshotMarks(date);
      store.saveMark(
        DayMark(
          id: existing?.id ?? newId(),
          date: date,
          lesson: 0,
          label: label,
        ),
      );
      Haptics.medium();
      final messenger = ScaffoldMessenger.of(context);
      showUndo(
        messenger,
        existing == null
            ? 'Пометка добавлена · $label'
            : 'Пометка заменена · $label',
        () {
          store.restoreMarks(date, before);
        },
      );
    },
  );
}

class MarkPill extends StatelessWidget {
  const MarkPill(this.mark, {super.key});
  final DayMark mark;
  @override
  Widget build(BuildContext context) =>
      Pill(mark.label, tone: markTone(context), icon: markIcon(mark.label));
}

class _MarkSheet extends StatefulWidget {
  const _MarkSheet({
    required this.date,
    this.lesson,
    this.edit,
    required this.customEntry,
  });
  final DateTime date;
  final int? lesson;
  final bool customEntry;
  final DayMark? edit;
  @override
  State<_MarkSheet> createState() => _MarkSheetState();
}

class _MarkSheetState extends State<_MarkSheet> {
  bool _editedReminder = false;
  int? _rule;
  late DateTime date = widget.edit?.date ?? widget.date;
  late int lesson = widget.edit?.lesson ?? widget.lesson ?? 0;
  late bool custom =
      widget.customEntry ||
      (widget.edit != null && !kMarkPresets.contains(widget.edit!.label));
  late String preset = (widget.edit != null && !custom)
      ? widget.edit!.label
      : kMarkPresets.first;
  late final TextEditingController _c = TextEditingController(
    text: custom ? widget.edit?.label ?? '' : '',
  );

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  String get label => custom ? _c.text.trim() : preset;

  /// «Сокращённый день» всегда относится ко всему дню: по нему подставляются сокращённые звонки.
  bool get _isShortDay => !widget.customEntry && label == kShortDayMark;

  void _save() {
    final text = label;
    if (text.isEmpty) return;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final edit = widget.edit;
    final beforeNew = store.snapshotMarks(date);
    final beforeOld = (edit != null && !sameDay(edit.date, date))
        ? store.snapshotMarks(edit.date)
        : null;
    final id = edit?.id ?? newId();
    final key = 'mark/$id';
    final oldRule = store.personal[key];
    store.saveMark(
      DayMark(
        id: id,
        date: date,
        lesson: _isShortDay ? 0 : lesson,
        label: text,
      ),
    );
    if (_editedReminder) store.setPersonal(key, _rule);
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(
      messenger,
      edit == null ? 'Пометка добавлена · $text' : 'Пометка изменена',
      () {
        if (_editedReminder) store.setPersonal(key, oldRule);
        store.restoreMarks(date, beforeNew);
        if (beforeOld != null) store.restoreMarks(edit!.date, beforeOld);
      },
    );
  }

  void _delete() {
    final m = widget.edit!;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final before = store.snapshotMarks(m.date);
    store.deleteMark(m.id);
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(
      messenger,
      'Пометка удалена',
      () => store.restoreMarks(m.date, before),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final editing = widget.edit != null;
    final existing = store.markFor(date, lesson);
    final replaces = existing != null && existing.id != widget.edit?.id;
    final shortHint = _isShortDay;
    final sched = store.cachedSchedule(store.settings.group, date);
    String? lessonName;
    if (lesson > 0 && sched != null) {
      for (final s in sched.slots) {
        if (s.number == lesson) lessonName = s.subjects.join(' / ');
      }
    }

    return SheetScaffold(
      title: editing ? 'Изменить пометку' : 'Новая пометка',
      subtitle: widget.customEntry
          ? '${widget.lesson}-я пара · ${dayCaption(date)}'
          : dayCaption(date),
      leading: IconBox(icon: Icons.bookmark_rounded, size: 52),
      trailing: editing
          ? IconButton(
              tooltip: 'Удалить пометку',
              icon: Icon(
                Icons.delete_outline_rounded,
                color: iconTone(context.cs).fg,
              ),
              onPressed: _delete,
            )
          : null,
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: const Icon(Icons.check_rounded, size: 22),
          onPressed: label.isEmpty ? null : _save,
          label: Text(editing ? 'Готово' : 'Сохранить'),
        ),
      ),
      children: [
        if (!widget.customEntry) ...[
          FieldLabel('Дата', top: 8, trailing: dayCaption(date)),
          DayChips(date: date, onChanged: (d) => setState(() => date = d)),
        ],
        if (!widget.customEntry) ...[
          const FieldLabel('Что это'),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final p in kMarkPresets)
                ChoiceTag(
                  label: p,
                  icon: p == kShortDayMark
                      ? Icons.timelapse_rounded
                      : Icons.bookmark_outline_rounded,
                  selected: !custom && preset == p,
                  onTap: () => setState(() {
                    custom = false;
                    preset = p;
                    // «Сокращённый день» — всегда пометка на весь день
                    if (p == kShortDayMark) lesson = 0;
                  }),
                ),
              ChoiceTag(
                label: 'Своя',
                icon: Icons.edit_rounded,
                selected: custom,
                onTap: () => setState(() => custom = true),
              ),
            ],
          ),
        ],
        Smooth(
          child: custom
              ? Padding(
                  key: const ValueKey('custom'),
                  padding: const JournalInsets.only(top: 12),
                  child: TextField(
                    controller: _c,
                    autofocus:
                        widget.customEntry ||
                        widget.edit == null ||
                        !kMarkPresets.contains(widget.edit!.label),
                    textCapitalization: TextCapitalization.sentences,
                    textInputAction: TextInputAction.done,
                    inputFormatters: [LengthLimitingTextInputFormatter(24)],
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _save(),
                    decoration: const InputDecoration(
                      labelText: 'Название пометки',
                      hintText: 'Например, Консультация',
                      prefixIcon: Icon(Icons.label_outline_rounded),
                    ),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('custom-none')),
        ),
        if (!widget.customEntry) ...[
          const FieldLabel('К чему относится'),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              ChoiceTag(
                label: 'Весь день',
                icon: Icons.today_rounded,
                selected: lesson == 0,
                onTap: () => setState(() => lesson = 0),
              ),
              for (var n = 1; n <= kMaxPairs; n++)
                ChoiceSquare(
                  label: '$n',
                  semantics: '$n-я пара',
                  size: 44,
                  selected: lesson == n,
                  marked: store.markFor(date, n) != null,
                  tone: Tone(cs.secondaryContainer, cs.onSecondaryContainer),
                  accent: cs.primary,
                  onTap: () => setState(() => lesson = n),
                ),
            ],
          ),
        ],
        ReminderField(
          day: date,
          mark: true,
          lesson: _isShortDay ? 0 : lesson,
          rule: _editedReminder
              ? _rule
              : StoreScope.of(context).personal['mark/${widget.edit?.id}'],
          onChanged: (v) => setState(() {
            _editedReminder = true;
            _rule = v;
          }),
        ),
        Smooth(
          child: (lessonName != null || replaces || shortHint)
              ? Padding(
                  key: ValueKey('hint-$lesson-$replaces-$shortHint'),
                  padding: const JournalInsets.fromLTRB(4, 10, 4, 0),
                  child: Text(
                    [
                      if (shortHint)
                        'Звонки этого дня станут сокращёнными: пары по часу.',
                      if (lessonName != null && !shortHint)
                        '$lesson-я пара: $lessonName',
                      if (replaces)
                        'Прежняя пометка «${existing.label}» заменится.',
                    ].join('\n'),
                    style: context.tt.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('hint-none')),
        ),
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Пометки дня: на весь день и на пары, которых нет в расписании (или расписания нет совсем).
/// Пометки на пары из расписания видны плашкой на самой карточке пары.
class MarksSection extends StatelessWidget {
  const MarksSection({
    super.key,
    required this.date,
    required this.store,
    required this.slots,
  });
  final DateTime date;
  final AppStore store;
  final List<LessonSlot> slots;

  @override
  Widget build(BuildContext context) {
    final numbers = {for (final s in slots) s.number};
    final list = [
      for (final m in store.marksOn(date))
        if (m.wholeDay || !numbers.contains(m.lesson)) m,
    ];
    return Smooth(
      child: list.isEmpty
          ? const SizedBox(key: ValueKey('marks-none'), width: double.infinity)
          : Padding(
              key: ValueKey('marks-${list.map((m) => m.id).join(',')}'),
              padding: const JournalInsets.only(bottom: 12),
              child: JournalGroup(
                header: const SectionHeader('Пометки дня', top: 0),
                children: [
                  for (var i = 0; i < list.length; i++)
                    _MarkTile(
                      mark: list[i],
                      store: store,
                      index: i,
                      count: list.length,
                    ),
                ],
              ),
            ),
    );
  }
}

class _MarkTile extends StatelessWidget {
  const _MarkTile({
    required this.mark,
    required this.store,
    required this.index,
    required this.count,
  });
  final DayMark mark;
  final AppStore store;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tone = markTone(context);
    final m = mark;
    return SegmentCard(
      index: index,
      count: count,
      color: tone.bg.withValues(alpha: 0.55),
      dismissKey: ValueKey('mark-${m.id}'),
      onDelete: () {
        final messenger = ScaffoldMessenger.of(context);
        final before = store.snapshotMarks(m.date);
        store.deleteMark(m.id);
        Haptics.medium();
        showUndo(
          messenger,
          'Пометка удалена',
          () => store.restoreMarks(m.date, before),
        );
      },
      onTap: () => showMarkSheet(context, m.date, edit: m),
      child: JournalRow(
        leading: IconBox(icon: markIcon(m.label)),
        title: m.label,
        subtitle: m.wholeDay ? 'Весь день' : '${m.lesson}-я пара',
        trailing: Icon(
          Icons.edit_outlined,
          size: 20,
          color: cs.onSurfaceVariant,
        ),
      ),
    );
  }
}
