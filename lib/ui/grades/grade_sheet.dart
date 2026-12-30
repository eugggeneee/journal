import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../app/current_lesson.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/components/overview.dart';
import '../kit/components/feedback.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/pickers.dart';
import '../kit/sheets/sheet.dart';

import 'grade_wash.dart';

const _kinds = [
  'Ответ',
  Grade.okrKind,
  'Контрольная',
  'Лабораторная',
  'Практическая',
  'Самостоятельная',
  'Тест',
  'Зачёт',
  'Экзамен',
];

/// Добавление и правка отметки.
Future<void> showGradeSheet(
  BuildContext context, {
  Grade? edit,
  String? subject,
  DateTime? date,
}) {
  final now = minskClock(journalNow());
  final day = date ?? dateOnly(now);
  final slot = edit == null && subject == null && sameDay(day, now)
      ? currentLessonForForm(context, now)?.slot
      : null;
  return showAdaptiveSheet<void>(
    context,
    (_) => _GradeForm(edit: edit, subject: subject ?? slot?.subject, date: day),
    allowDragDismiss: false,
  );
}

class _GradeForm extends StatefulWidget {
  const _GradeForm({this.edit, this.subject, this.date});
  final Grade? edit;
  final String? subject;
  final DateTime? date;
  @override
  State<_GradeForm> createState() => _GradeFormState();
}

class _GradeFormState extends State<_GradeForm> {
  late String subject = widget.edit?.subject ?? widget.subject ?? '';
  late int? value = widget.edit?.value;
  late DateTime date = widget.edit?.date ?? widget.date ?? today();
  late String kind = widget.edit?.kind ?? '';
  late final TextEditingController note = TextEditingController(
    text: widget.edit?.note ?? '',
  );
  int _added = 0;

  bool get _canSave => subject.isNotEmpty && value != null;

  @override
  void dispose() {
    note.dispose();
    super.dispose();
  }

  void _commit({required bool another}) {
    if (!_canSave) return;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final old = widget.edit;
    final g = Grade(
      id: old?.id ?? newId(),
      subject: subject,
      value: value!,
      date: date,
      kind: kind,
      note: note.text.trim(),
    );
    store.saveGrade(g);
    Haptics.medium();
    final what = '${g.value} · ${g.subject}';
    if (another) {
      setState(() {
        value = null;
        note.clear();
        _added++;
      });
      showSuccess(messenger, 'Добавлено: $what');
      return;
    }
    Navigator.of(context).pop();
    showUndo(
      messenger,
      old == null ? 'Отметка добавлена: $what' : 'Отметка изменена: $what',
      () => old == null ? store.deleteGrade(g.id) : store.saveGrade(old),
    );
  }

  void _delete() {
    final g = widget.edit!;
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    store.deleteGrade(g.id);
    Haptics.medium();
    Navigator.of(context).pop();
    showUndo(messenger, 'Отметка удалена', () => store.saveGrade(g));
  }

  /// Превью отражает введённую отметку, предмет и дату.
  Widget _preview(BuildContext context) {
    final cs = context.cs;
    final v = value;
    final tone = v == null ? neutralTone(context) : gradeTone(context, v);
    final accent = v == null ? cs.surfaceContainerLow : gradeAccent(context, v);
    final onAccent = v == null ? cs.onSurfaceVariant : onColorFor(accent);
    final details = [dayCaption(date), if (kind.isNotEmpty) kind].join(' · ');
    final sealShape = expressiveShape(JournalShape.cookie);
    final badge = SizedBox.square(
      dimension: 60,
      child: GradeWash(
        background: accent,
        foreground: onAccent,
        builder: (_, fill, ink) {
          return RecordShapeLag(
            target: v?.toDouble() ?? 0,
            compliance: .58,
            builder: (_, lag, label) {
              // Меняется сам силуэт оттиска; текст и место касания неподвижны.
              final strain = .055 * lag;
              final soft = lag * lag * .68;
              final face = DecoratedBox(
                key: const ValueKey('grade-seal-contour'),
                decoration: ShapeDecoration(
                  color: fill,
                  shape: soft == 0
                      ? sealShape
                      : ShapeBorder.lerp(
                          sealShape,
                          expressiveShape(JournalShape.softCookie),
                          soft,
                        )!,
                ),
              );
              return Stack(
                fit: StackFit.expand,
                children: [
                  Transform.scale(
                    key: const ValueKey('grade-seal-strain'),
                    scaleX: 1 + strain,
                    scaleY: 1 / (1 + strain),
                    child: face,
                  ),
                  label!,
                ],
              );
            },
            child: Semantics(
              label: v == null ? 'Отметка не выбрана' : 'Отметка $v',
              excludeSemantics: true,
              child: Padding(
                padding: const JournalInsets.all(8),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    v == null ? '–' : '$v',
                    style: context.tt.headlineMedium?.copyWith(color: ink),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
    return GradeWash(
      background: tone.bg,
      foreground: tone.fg,
      builder: (_, fill, ink) {
        final copy = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              subject.isEmpty ? 'Предмет не выбран' : subject,
              style: context.tt.titleLarge?.copyWith(color: ink),
            ),
            const SizedBox(height: 2),
            Text(details, style: context.tt.bodyMedium?.copyWith(color: ink)),
          ],
        );
        return Container(
          padding: const JournalInsets.all(16),
          decoration: BoxDecoration(
            color: fill,
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(28),
              topRight: Radius.circular(28),
              bottomRight: Radius.circular(28),
              bottomLeft: Radius.circular(12),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              return box.maxWidth / scale < 180
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        badge,
                        const SizedBox(height: JournalLayout.itemGap),
                        copy,
                      ],
                    )
                  : Row(
                      children: [
                        badge,
                        const SizedBox(width: JournalLayout.inset),
                        Expanded(child: copy),
                      ],
                    );
            },
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final sched = store.cachedSchedule(store.settings.group, date);
    final suggested = <String>[
      if (sched != null)
        for (final s in sched.slots) ...s.subjects,
    ];
    final editing = widget.edit != null;

    final media = MediaQuery.of(context);
    final viewport =
        media.size.height - media.viewInsets.bottom - media.padding.vertical;
    final scale = media.textScaler.scale(16) / 16;
    // В совсем коротком окне действия остаются доступны в той же прокрутке.
    // На обычной высоте они закреплены, а клавиатура не прячет форму.
    final compactFooter = viewport < 210 + (scale - 1) * 55;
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
                    subject.isEmpty && value == null
                        ? 'Выберите отметку и предмет'
                        : (subject.isEmpty
                              ? 'Выберите предмет'
                              : 'Выберите отметку'),
                    style: context.tt.bodySmall?.copyWith(
                      color: context.cs.onSurfaceVariant,
                    ),
                  ),
                ),
        ),
        _GradeActions(
          editing: editing,
          onSave: _canSave ? () => _commit(another: false) : null,
          onAnother: _canSave ? () => _commit(another: true) : null,
        ),
      ],
    );

    return SheetScaffold(
      title: editing ? 'Изменить отметку' : 'Новая отметка',
      scrollHeader:
          viewport < 380 + 65 * scale || media.size.width / scale < 250,
      subtitle: _added > 0
          ? 'Добавлено подряд: $_added'
          : (editing ? 'Редактирование' : 'Запись в журнал'),
      leading: CookieIcon(icon: Icons.star_outline_rounded, size: 56),
      trailing: editing
          ? IconButton.filled(
              tooltip: 'Удалить отметку',
              style: IconButton.styleFrom(
                backgroundColor: context.cs.errorContainer,
                foregroundColor: context.cs.onErrorContainer,
              ),
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            )
          : null,
      footer: compactFooter ? null : actions,
      children: [
        _preview(context),
        const FieldLabel('Отметка', top: 16),
        GradePad(value: value, onChanged: (v) => setState(() => value = v)),
        const SizedBox(height: 16),
        SubjectPicker(
          selected: subject,
          suggested: suggested,
          onSelect: (s) => setState(() => subject = s),
        ),
        const SizedBox(height: 4),
        KindPicker(
          kind: kind,
          kinds: _kinds,
          onChanged: (k) => setState(() => kind = k),
        ),
        FieldLabel('Дата', trailing: dayCaption(date)),
        DayChips(date: date, onChanged: (d) => setState(() => date = d)),
        const SizedBox(height: 20),
        TextField(
          controller: note,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          textInputAction: TextInputAction.done,
          decoration: const InputDecoration(
            labelText: 'Заметка',
            hintText: 'Необязательно — например, «ответ у доски»',
            prefixIcon: Icon(Icons.notes_rounded),
          ),
        ),
        if (compactFooter) ...[const SizedBox(height: 16), actions],
      ],
    );
  }
}

/// Размер ряда определяется по целым надписям, а не по процентам ширины:
/// длинная подпись никогда не разбивается на отдельные буквы.
class _GradeActions extends StatelessWidget {
  const _GradeActions({
    required this.editing,
    required this.onSave,
    required this.onAnother,
  });

  final bool editing;
  final VoidCallback? onSave;
  final VoidCallback? onAnother;

  static const _padding = 16.0;
  static const _gap = 12.0;
  static const _anotherLabel = 'Ещё одну';
  static const _anotherIcon = 20.0;
  static const _saveIcon = 22.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final labelStyle = context.tt.titleMedium;
      double measure(String text, double icon) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: labelStyle),
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          maxLines: 1,
        )..layout();
        final width = painter.width.ceilToDouble() + icon + _padding * 2 + 12;
        painter.dispose();
        return width;
      }

      Widget label(String text) => FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(text, maxLines: 1, softWrap: false),
      );
      const padding = JournalInsets.symmetric(horizontal: _padding);
      final saveLabel = editing ? 'Готово' : 'Сохранить';
      final save = FilledButton.icon(
        style: FilledButton.styleFrom(padding: padding, textStyle: labelStyle),
        icon: const Icon(Icons.check_rounded, size: _saveIcon),
        onPressed: onSave,
        label: label(saveLabel),
      );
      if (editing) return SizedBox(width: double.infinity, child: save);

      final another = OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          padding: padding,
          textStyle: labelStyle,
        ),
        icon: const Icon(Icons.library_add_rounded, size: _anotherIcon),
        onPressed: onAnother,
        label: label(_anotherLabel),
      );
      final anotherWidth = measure(_anotherLabel, _anotherIcon);
      final saveWidth = measure(saveLabel, _saveIcon);
      if (anotherWidth + saveWidth + _gap > box.maxWidth) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [save, const SizedBox(height: 8), another],
        );
      }
      return Row(
        children: [
          SizedBox(
            width:
                anotherWidth +
                (.4 * (box.maxWidth - _gap - anotherWidth - saveWidth)),
            child: another,
          ),
          const SizedBox(width: _gap),
          Expanded(child: save),
        ],
      );
    },
  );
}
