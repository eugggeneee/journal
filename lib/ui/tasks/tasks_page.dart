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
  final _allProjection = RecordProjection<Task, _TaskRecords>();
  final _projection = RecordProjection<Task, _TaskRecords>();
  _TaskRecords? _observed;
  _TaskSections? _tracked;
  bool _allowInsertion = false;
  String? _subject;
  bool _hideDone = false;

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
    final subjects =
        store.tasks
            .map((t) => t.subject)
            .where((s) => s.isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final filtered = _subject != null || _hideDone;
    final hasDone = store.tasks.any((task) => task.done);
    final hasFilters = filtered || subjects.isNotEmpty || hasDone;
    final all = _allProjection.read(store.tasks, _TaskRecords.new);
    // Freshness is a property of the task, not of its current section or
    // whether a filter happens to expose it.
    if (!identical(_observed, all)) {
      _allowInsertion = _observed != null;
      _observed = all;
      _arrivals.sync(all.source.map((task) => task.id));
    }
    final source = filtered
        ? all.source
              .where(
                (t) =>
                    (!_hideDone || !t.done) &&
                    (_subject == null || t.subject == _subject),
              )
              .toList()
        : all.source;
    final records = filtered ? _projection.read(source, _TaskRecords.new) : all;
    final sections = records.sections(today());
    final open = records.open;
    final empty = store.tasks.isEmpty;
    void resetFilter() => setState(() {
      _subject = null;
      _hideDone = false;
      _allowInsertion = false;
    });
    _tracked = sections;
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
                  : source.isEmpty
                  ? 'Нет совпадений'
                  : open.isEmpty
                  ? 'Всё сделано'
                  : 'К выполнению: ${tasksText(open.length)}',
            ),
            if (!empty && hasFilters)
              Inset(
                children: [
                  JournalGroup(
                    key: const ValueKey('task-filters-group'),
                    children: [
                      Padding(
                        padding: const JournalInsets.symmetric(
                          horizontal: 8,
                          vertical: 4,
                        ),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            if (subjects.isNotEmpty)
                              PopupMenuButton<String>(
                                tooltip: 'Фильтр по предмету',
                                initialValue: _subject ?? '',
                                onSelected: (subject) => setState(() {
                                  _subject = subject.isEmpty ? null : subject;
                                  _allowInsertion = false;
                                }),
                                itemBuilder: (_) => [
                                  for (final subject in ['', ...subjects])
                                    PopupMenuItem<String>(
                                      value: subject,
                                      height: 52,
                                      padding: const JournalInsets.symmetric(
                                        vertical: 2,
                                      ),
                                      child: JournalMenuRow(
                                        label: subject.isEmpty
                                            ? 'Все предметы'
                                            : subject,
                                        selected: subject == (_subject ?? ''),
                                        reserveCheck: true,
                                      ),
                                    ),
                                ],
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(
                                    minHeight: 48,
                                  ),
                                  child: Padding(
                                    padding: const JournalInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 8,
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Flexible(
                                          child: Text(
                                            _subject ?? 'Все предметы',
                                          ),
                                        ),
                                        const SizedBox(width: 4),
                                        const Icon(
                                          Icons.expand_more_rounded,
                                          size: 20,
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            if (_hideDone || hasDone)
                              FilterChip(
                                label: Text(
                                  'Только невыполненные',
                                  style: context.tt.labelLarge?.copyWith(
                                    color: _hideDone
                                        ? cs.onSecondaryContainer
                                        : cs.onSurface,
                                  ),
                                ),
                                selectedColor: cs.secondaryContainer,
                                selected: _hideDone,
                                onSelected: (value) => setState(() {
                                  _hideDone = value;
                                  _allowInsertion = false;
                                }),
                              ),
                            if (filtered && source.isNotEmpty)
                              TextButton(
                                onPressed: resetFilter,
                                child: const Text('Сбросить фильтр'),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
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
                  title: 'Добавьте первое задание',
                  message: 'Добавляйте домашние задания и заметки со сроком — они появятся на главной.',
                  action: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Задание'),
                    onPressed: () => showTaskSheet(context),
                  ),
                ),
              )
            else if (source.isEmpty)
              Inset(
                top: JournalLayout.itemGap,
                children: [
                  SegmentCard(
                    index: 0,
                    count: 1,
                    appear: false,
                    onTap: resetFilter,
                    child: JournalRow(
                      leading: Icon(
                        Icons.filter_alt_off_outlined,
                        color: cs.onSurfaceVariant,
                      ),
                      title: 'Сбросить фильтр',
                      subtitle: 'По выбранным условиям заданий нет. Показать все задания.',
                      trailing: const Icon(Icons.chevron_right_rounded),
                    ),
                  ),
                ],
              )
            else
              RecordSliver<_TaskEntry>(
                rowsOwnSurface: true,
                rows: sections.rows,
                top: 8,
                groupOf: (entry) => entry.group,
                isGroupHeader: (entry) => entry is _TaskHeading,
                itemBuilder: (_, __, entry, key) => switch (entry) {
                  _TaskHeading(:final title, :final count) => Reveal(
                    key: key,
                    // Retain the approved centered heading geometry, without
                    // replaying an entrance when a task changes its section.
                    animate: false,
                    child: SectionHeader(title, trailing: '$count', top: 4),
                  ),
                  _TaskRow(:final value, :final index, :final count) => Reveal(
                    key: key,
                    animate: _allowInsertion && _arrivals.isFresh(value.id),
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
  String get group;
  String get key;
}

class _TaskHeading extends _TaskEntry {
  const _TaskHeading(this.group, this.title, this.count);
  @override
  final String group;
  final String title;
  final int count;
  @override
  String get key => 'task-group-$group';
}

class _TaskRow extends _TaskEntry {
  const _TaskRow(this.group, this.value, this.index, this.count);
  @override
  final String group;
  final Task value;
  final int index, count;
  @override
  // One identity survives reassignment to a different section. Offscreen
  // destinations still remain lazy; visible destinations keep their motion.
  String get key => 'task-row-${value.id}';
}
