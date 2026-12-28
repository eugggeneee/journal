import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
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

double _contrast(Color foreground, Color background) {
  final a = foreground.computeLuminance() + .05;
  final b = background.computeLuminance() + .05;
  return math.max(a, b) / math.min(a, b);
}

Color _taskInk(Color preferred, Color painted) {
  return _contrast(preferred, painted) >= 4.5 ? preferred : onColorFor(painted);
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
    // Avoid ancestor walks and luminance work for settled rows.
    late final surface = _taskSurface(context);
    late final finalContrast = _contrast(cs.onPrimary, cs.primary);
    void toggle() {
      if (!context.mounted) return;
      // A rapid second pointer event may reuse this callback before build.
      // Capture the live record, not the last painted done value.
      final before = store.tasks.where((t) => t.id == task.id).firstOrNull;
      if (before == null) return;
      final messenger = ScaffoldMessenger.of(context);
      Haptics.selection();
      store.toggleTask(before.id);
      showUndo(
        messenger,
        before.done ? 'Задание снова открыто' : 'Задание выполнено',
        () {
          final live = store.tasks.where((t) => t.id == before.id).firstOrNull;
          // Undo only the changed field. A later text/deadline edit or
          // deletion must not be overwritten by this old notification.
          if (live == null || live.done == before.done) return;
          store.saveTask(live.copyWith(done: before.done));
        },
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
            child: MotionValue(
              target: done ? 1 : 0,
              bounds: (0, 1),
              speed: MotionSpeed.fast,
              builder: (context, value, _) {
                final phase = value.clamp(0.0, 1.0).toDouble();
                // Контур чуть расширяется по мере прорисовки галочки.
                // Сама галочка и зона нажатия 48 dp не деформируются.
                final swell = 4 * phase * (1 - phase);
                final fill = cs.primary.withValues(alpha: phase);
                var stroke = phase;
                // Let the fill establish contrast before drawing the check.
                // No ink-color switch or extra clock when the toggle reverses.
                if (phase > 0 && phase < 1 && finalContrast > 3) {
                  final painted = Color.alphaBlend(fill, surface);
                  final ratio = _contrast(cs.onPrimary, painted);
                  stroke *= ((ratio - 3) / (finalContrast - 3)).clamp(0, 1);
                }
                return Stack(
                  alignment: Alignment.center,
                  children: [
                    Transform.scale(
                      key: ValueKey('task-stamp-${task.id}'),
                      scaleX: 1 + .055 * swell,
                      scaleY: 1 - .16 * swell,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          // An elastic stamp: opposite shoulders flatten
                          // locally while the tick is drawn on its own plane.
                          // Exact circular endpoints, one surface, no clipping.
                          shape: swell == 0
                              ? BoxShape.circle
                              : BoxShape.rectangle,
                          borderRadius: swell == 0
                              ? null
                              : BorderRadius.only(
                                  topLeft: Radius.elliptical(
                                    13 - 10 * swell,
                                    13 - 4 * swell,
                                  ),
                                  bottomRight: Radius.elliptical(
                                    13 - 10 * swell,
                                    13 - 4 * swell,
                                  ),
                                  topRight: const Radius.circular(13),
                                  bottomLeft: const Radius.circular(13),
                                ),
                          color: fill,
                          border: Border.all(
                            color: Color.lerp(
                              highlighted ? cs.primary : cs.outline,
                              cs.primary,
                              phase,
                            )!,
                            width: 2,
                          ),
                        ),
                        child: const SizedBox.square(dimension: 26),
                      ),
                    ),
                    if (stroke > 0)
                      SelectionMark.progress(
                        fraction: stroke,
                        color: cs.onPrimary,
                        size: 18,
                      ),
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
    final check = TaskCheck(task: task, store: store, highlighted: highlighted);
    final content = Padding(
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
    );
    return Padding(
      padding: const JournalInsets.fromLTRB(8, 8, 16, 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          // Как и у JournalRow, в узкой карточке при доступном размере
          // текста действие уступает полную ширину длинному содержимому.
          if (scale >= 1.6 && box.maxWidth / scale < 180) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: check,
                ),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8),
                  child: content,
                ),
              ],
            );
          }
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              check,
              const SizedBox(width: 8),
              Expanded(child: content),
            ],
          );
        },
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
    final surface = _taskSurface(context);
    final target = tone.bg.withValues(alpha: outlined ? 0 : 1);
    final label = dueText(task.due);
    Widget paint(Color background) {
      final ink = _taskInk(tone.fg, Color.alphaBlend(background, surface));
      final edge = 1 - background.a;
      return DecoratedBox(
        key: ValueKey('task-due-${task.id}'),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(JournalLayout.shapeXs),
          border: edge == 0
              ? null
              : Border.all(
                  color: context.cs.outlineVariant.withValues(
                    alpha: context.cs.outlineVariant.a * edge,
                  ),
                  width: edge,
                ),
        ),
        child: Padding(
          padding: JournalInsets.symmetric(
            horizontal: 8 + edge,
            vertical: 3 + edge,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.calendar_today_outlined, size: 14, color: ink),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  label,
                  style: context.tt.labelMedium?.copyWith(color: ink),
                ),
              ),
            ],
          ),
        ),
      );
    }

    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      return paint(target);
    }
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: target),
      duration: context.paletteMotion(Motion.short),
      curve: Motion.effects,
      builder: (_, fill, _) => paint(fill ?? target),
    );
  }
}
