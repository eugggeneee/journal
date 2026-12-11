import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../app/scope.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import 'task_sheet.dart';
import 'task_tile.dart';

/// Задания: домашняя работа и заметки со сроком, сгруппированные по срочности.
/// Просроченное сверху, выполненное внизу. Отметка слева, смахивание влево удаляет с отменой.
class TasksPage extends StatefulWidget {
  const TasksPage({super.key});

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  final _arrivals = FreshTracker();

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final t = today();
    final open = store.openTasks;
    final overdue = [
      for (final x in open)
        if (x.due.isBefore(t)) x,
    ];
    final todayList = [
      for (final x in open)
        if (sameDay(x.due, t)) x,
    ];
    final tomorrow = [
      for (final x in open)
        if (sameDay(x.due, addDays(t, 1))) x,
    ];
    final later = [
      for (final x in open)
        if (x.due.isAfter(addDays(t, 1))) x,
    ];
    final done = [
      for (final x in store.tasks)
        if (x.done) x,
    ]..sort((a, b) => b.due.compareTo(a.due));

    final groups = [
      ('overdue', 'Просрочено', overdue),
      ('today', 'Сегодня', todayList),
      ('tomorrow', 'Завтра', tomorrow),
      ('later', 'Позже', later),
      ('done', 'Выполнено', done),
    ];
    String entryId(String group, Task task) => '$group:${task.id}';
    _arrivals.sync([
      for (final (id, _, list) in groups)
        if (list.isNotEmpty) ...[
          id,
          for (final task in list) entryId(id, task),
        ],
    ]);

    Widget group(String id, String title, List<Task> list) {
      if (list.isEmpty) return const SizedBox.shrink();
      return Column(
        key: ValueKey('task-group-$id'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Reveal(
            animate: _arrivals.isFresh(id),
            child: SectionHeader(title, trailing: '${list.length}'),
          ),
          for (var i = 0; i < list.length; i++)
            Reveal(
              key: ValueKey('task-arrival-${entryId(id, list[i])}'),
              animate: _arrivals.isFresh(entryId(id, list[i])),
              child: TaskTile(
                key: ValueKey('t-${list[i].id}'),
                task: list[i],
                store: store,
                index: i,
                count: list.length,
                highlighted: open.isNotEmpty && list[i].id == open.first.id,
              ),
            ),
        ],
      );
    }

    final empty = store.tasks.isEmpty;
    return Scaffold(
      backgroundColor: cs.surface,
      floatingActionButton: empty
          ? null
          : FloatingActionButton.extended(
              onPressed: () {
                Haptics.selection();
                showTaskSheet(context);
              },
              icon: const Icon(Icons.add_rounded),
              label: const Text('Задание'),
            ),
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            SubHeader(
              'Задания',
              subtitle: empty
                  ? 'Заданий пока нет'
                  : open.isEmpty
                  ? 'Всё сделано'
                  : '${open.length} ${plural(open.length, 'невыполненное', 'невыполненных', 'невыполненных')}',
            ),
            if (empty)
              SliverFillRemaining(
                hasScrollBody: false,
                child: ExpressiveState(
                  startAligned: true,
                  highlighted: true,
                  icon: Icons.task_alt_rounded,
                  shape: JournalShape.cookie,
                  eyebrow: 'Список пуст',
                  title: 'Всё сделано',
                  message: 'Добавляйте домашние задания и заметки со сроком — они появятся на главной.',
                  action: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Задание'),
                    onPressed: () => showTaskSheet(context),
                  ),
                ),
              )
            else
              Inset(
                children: [
                  for (final (id, title, list) in groups)
                    if (list.isNotEmpty) group(id, title, list),
                ],
              ),
            if (!empty)
              const SliverToBoxAdapter(child: SizedBox(height: kFabClearance)),
          ],
        ),
      ),
    );
  }
}
