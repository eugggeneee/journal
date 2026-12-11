import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../app/scope.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
import '../kit/components/record_list.dart';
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

class _TasksPageState extends State<TasksPage> with WidgetsBindingObserver {
  final _arrivals = FreshTracker();
  final _projection = RecordProjection<Task, _TaskRecords>();
  _TaskSections? _tracked;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        mounted &&
        _tracked?.day != today()) {
      setState(() {});
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final records = _projection.read(store.tasks, _TaskRecords.new);
    final sections = records.sections(today());
    final open = records.open;
    final empty = records.source.isEmpty;
    if (!identical(_tracked, sections)) {
      _tracked = sections;
      _arrivals.sync(sections.rows.keys);
    }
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
              RecordSliver<_TaskEntry>(
                rows: sections.rows,
                itemBuilder: (_, __, entry, key) => switch (entry) {
                  _TaskHeading(:final title, :final count) => Reveal(
                    key: key,
                    animate: _arrivals.isFresh(entry.key),
                    child: SectionHeader(title, trailing: '$count'),
                  ),
                  _TaskRow(:final value, :final index, :final count) => Reveal(
                    key: key,
                    animate: _arrivals.isFresh(entry.key),
                    child: TaskTile(
                      key: ValueKey('t-${value.id}'),
                      task: value,
                      store: store,
                      index: index,
                      count: count,
                      highlighted: open.isNotEmpty && value.id == open.first.id,
                    ),
                  ),
                },
              ),
            if (!empty)
              const SliverToBoxAdapter(child: SizedBox(height: kFabClearance)),
          ],
        ),
      ),
    );
  }
}

class _TaskRecords {
  _TaskRecords(this.source);

  final List<Task> source;
  // Тот же порядок, что у AppStore.openTasks; сортировка переиспользуется,
  // когда меняются настройки, а также при смене дня без изменений заданий.
  late final open = source.where((task) => !task.done).toList()
    ..sort((a, b) {
      final c = a.due.compareTo(b.due);
      return c != 0 ? c : a.id.compareTo(b.id);
    });
  late final done = source.where((task) => task.done).toList()
    ..sort((a, b) => b.due.compareTo(a.due));
  _TaskSections? _sections;

  _TaskSections sections(DateTime day) {
    final cached = _sections;
    if (cached != null && cached.day == day) return cached;
    final next = addDays(day, 1);
    final overdue = <Task>[];
    final todayList = <Task>[];
    final tomorrow = <Task>[];
    final later = <Task>[];
    for (final task in open) {
      if (task.due.isBefore(day)) overdue.add(task);
      if (sameDay(task.due, day)) todayList.add(task);
      if (sameDay(task.due, next)) tomorrow.add(task);
      if (task.due.isAfter(next)) later.add(task);
    }
    final groups = [
      ('overdue', 'Просрочено', overdue),
      ('today', 'Сегодня', todayList),
      ('tomorrow', 'Завтра', tomorrow),
      ('later', 'Позже', later),
      ('done', 'Выполнено', done),
    ];
    return _sections = _TaskSections(
      day,
      RecordRows<_TaskEntry>([
        for (final (id, title, list) in groups)
          if (list.isNotEmpty) ...[
            _TaskHeading(id, title, list.length),
            for (var i = 0; i < list.length; i++)
              _TaskRow(id, list[i], i, list.length),
          ],
      ], (entry) => entry.key),
    );
  }
}

class _TaskSections {
  const _TaskSections(this.day, this.rows);
  final DateTime day;
  final RecordRows<_TaskEntry> rows;
}

sealed class _TaskEntry {
  const _TaskEntry();
  String get key;
}

class _TaskHeading extends _TaskEntry {
  const _TaskHeading(this.group, this.title, this.count);
  final String group, title;
  final int count;
  @override
  String get key => 'task-group-$group';
}

class _TaskRow extends _TaskEntry {
  const _TaskRow(this.group, this.value, this.index, this.count);
  final String group;
  final Task value;
  final int index, count;
  @override
  String get key => 'task-arrival-$group:${value.id}';
}
