import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/selection_mark.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import 'task_sheet.dart';

/// Срок задания словами: «Сегодня», «Завтра», день недели, дата или «Просрочено на 2 дня».
String dueText(DateTime due) {
  final d = dayDiff(due, today());
  if (d < 0) return 'Просрочено на ${daysText(-d)}';
  if (d == 0) return 'Сегодня';
  if (d == 1) return 'Завтра';
  return d < 7 ? weekdayName(due) : shortDate(due);
}

/// Срок просрочки красный; ближайшее невыполненное задание выделяется темой.
Tone dueTone(BuildContext context, Task t, {bool highlighted = false}) {
  final cs = context.cs;
  if (t.done) return neutralTone(context);
  if (dayDiff(t.due, today()) < 0)
    return Tone(cs.errorContainer, cs.onErrorContainer);
  if (highlighted) return primaryTone(cs);
  return Tone(cs.surfaceContainerHigh, cs.onSurfaceVariant);
}

/// Contrast uses the actual enclosing record surface, including a tinted
/// current lesson. Transparent ink carriers are not the background.
Color _taskSurface(BuildContext context) {
  Color? color;
  context.visitAncestorElements((element) {
    final candidate = element.widget;
    if (candidate is Material &&
        candidate.type != MaterialType.transparency &&
        candidate.color?.a == 1) {
      color = candidate.color;
      return false;
    }
    return true;
  });
  return color ?? Theme.of(context).scaffoldBackgroundColor;
}

Color _taskInk(Color preferred, Color painted) {
  final a = preferred.computeLuminance() + .05;
  final b = painted.computeLuminance() + .05;
  return math.max(a, b) / math.min(a, b) >= 4.5
      ? preferred
      : onColorFor(painted);
}

/// Круглая отметка «сделано»: нажатие переключает, сама зона нажатия 48 на 48.
class TaskCheck extends StatelessWidget {
  const TaskCheck({
    super.key,
    required this.task,
    required this.store,
    this.highlighted = false,
  });
  final Task task;
  final AppStore store;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final done = task.done;
    void toggle() {
      Haptics.selection();
      store.toggleTask(task.id);
      showUndo(
        ScaffoldMessenger.of(context),
        done ? 'Задание снова открыто' : 'Задание выполнено',
        () => store.saveTask(task),
      );
    }

    return Semantics(
      container: true,
      button: true,
      onTap: toggle,
      checked: done,
      label: done ? 'Вернуть в невыполненные' : 'Отметить выполненным',
      excludeSemantics: true,
      child: InkResponse(
        onTap: toggle,
        radius: 28,
        child: SizedBox(
          width: 48,
          height: 48,
          child: Center(
            child: AnimatedContainer(
              duration: context.motion(Motion.short),
              curve: Motion.standard,
              width: 26,
              height: 26,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: done ? cs.primary : const Color(0x00000000),
                border: Border.all(
                  color: done || highlighted ? cs.primary : cs.outline,
                  width: 2,
                ),
              ),
              alignment: Alignment.center,
              child: SelectionMark(
                selected: done,
                color: cs.onPrimary,
                size: 18,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Строка задания: отметка слева, текст целиком, под ним вид, предмет и срок. Смахивание влево удаляет с отменой.
class TaskTile extends StatelessWidget {
  const TaskTile({
    super.key,
    required this.task,
    required this.store,
    required this.index,
    required this.count,
    this.highlighted = false,
  });
  final Task task;
  final AppStore store;
  final int index;
  final int count;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final t = task;
    return SegmentCard(
      index: index,
      count: count,
      appear: false, // Въезд контролирует журнал по id и группе.
      color: t.done ? context.cs.surfaceContainer : null,
      dismissKey: ValueKey('task-${t.id}'),
      onDelete: () {
        final messenger = ScaffoldMessenger.of(context);
        final undo = store.deleteTask(t.id);
        Haptics.medium();
        showUndo(messenger, 'Задание удалено', undo);
      },
      onTap: () => showTaskSheet(context, edit: t),
      child: TaskSummary(
        task: t,
        store: store,
        showKind: !t.homework,
        highlighted: highlighted,
      ),
    );
  }
}

/// Содержимое задания на главной, в журнале и в расписании.
class TaskSummary extends StatelessWidget {
  const TaskSummary({
    super.key,
    required this.task,
    required this.store,
    this.showKind = false,
    this.highlighted = false,
  });
  final Task task;
  final AppStore store;
  final bool showKind;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Padding(
      padding: const JournalInsets.fromLTRB(8, 8, 16, 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          TaskCheck(task: task, store: store, highlighted: highlighted),
          const SizedBox(width: 8),
          Expanded(
            child: Padding(
              padding: const JournalInsets.symmetric(vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    task.text,
                    style: context.tt.titleMedium?.copyWith(
                      color: task.done ? cs.onSurfaceVariant : cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _DueTag(task: task, highlighted: highlighted),
                      if (showKind)
                        Text(
                          task.homework ? 'Домашнее задание' : 'Заметка',
                          style: context.tt.labelMedium,
                        ),
                      if (task.subject.isNotEmpty)
                        Text(
                          task.subject,
                          style: context.tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DueTag extends StatelessWidget {
  const _DueTag({required this.task, required this.highlighted});
  final Task task;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final tone = dueTone(context, task, highlighted: highlighted);
    final outlined = !highlighted && (task.done || !task.due.isBefore(today()));
    final painted = outlined ? _taskSurface(context) : tone.bg;
    final ink = _taskInk(tone.fg, painted);
    return AnimatedContainer(
      duration: context.motion(Motion.short),
      curve: Motion.effects,
      decoration: BoxDecoration(
        color: outlined ? const Color(0x00000000) : tone.bg,
        borderRadius: BorderRadius.circular(JournalLayout.shapeXs),
        border: outlined ? Border.all(color: context.cs.outlineVariant) : null,
      ),
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 8, vertical: 3),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.calendar_today_outlined, size: 14, color: ink),
            const SizedBox(width: 6),
            Flexible(
              child: AnimatedDefaultTextStyle(
                duration: context.motion(Motion.short),
                curve: Motion.effects,
                style:
                    context.tt.labelMedium?.copyWith(color: ink) ??
                    TextStyle(color: ink),
                child: Text(dueText(task.due)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
