import '../../data/models.dart';

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../logic/stats.dart';
import '../../logic/grade_balance.dart';
import '../app/record_day.dart';
import '../app/scope.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
import '../kit/components/overview.dart';
import '../kit/components/record_list.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import 'goal_card.dart';
import 'grade_calculator_sheet.dart';
import 'grade_sheet.dart';
import 'grades_page.dart';

/// Отметки по одному предмету: средний балл, динамика и список.
class SubjectPage extends StatefulWidget {
  const SubjectPage({super.key, required this.subject});
  final String subject;

  /// Сохраняет позицию на странице предмета на время перехода к дню.
  static void open(BuildContext context, String subject) {
    // A second pointer can reach either entry before the route repaints.
    if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) return;
    final navigator = Navigator.of(context);
    final open = RecordDayScope.of(context);
    final storage = PageStorageBucket();
    void show() {
      if (!navigator.mounted) return;
      navigator.push(
        MaterialPageRoute<void>(
          builder: (routeContext) {
            final page = PageStorage(
              bucket: storage,
              child: SubjectPage(
                key: PageStorageKey(subject),
                subject: subject,
              ),
            );
            if (open == null) return page;
            return RecordDayScope(
              open: (day, {restore}) {
                if (ModalRoute.of(routeContext)?.isCurrent != true) return;
                navigator.pop();
                open(day, restore: show);
              },
              child: page,
            );
          },
        ),
      );
    }

    show();
  }

  @override
  State<SubjectPage> createState() => _SubjectPageState();
}

class _SubjectPageState extends State<SubjectPage> {
  final FreshTracker _fresh = FreshTracker();
  final _projection = RecordProjection<Grade, _SubjectRecords>();
  _SubjectRecords? _tracked;

  @override
  Widget build(BuildContext context) {
    final subject = widget.subject;
    final store = StoreScope.of(context);
    final cs = context.cs;
    final records = _projection.read(
      store.gradesOf(subject),
      _SubjectRecords.new,
    );
    final grades = records.rows.entries;
    if (!identical(_tracked, records)) {
      _tracked = records;
      _fresh.sync(grades.map((g) => g.id));
    }
    return Scaffold(
      floatingActionButton: grades.isEmpty
          ? null
          : RecordAddFab(
              label: 'Отметка',
              action: 'Добавить отметку',
              onPressed: () => showGradeSheet(context, subject: subject),
            ),
      body: SubPageScroll(
        title: subject,
        maxLines: 2,
        actions: [
          IconButton(
            tooltip: gradeCalculatorActionLabel,
            icon: const Icon(Icons.calculate_outlined),
            onPressed: () => showGradeCalculator(context, subject: subject),
          ),
        ],
        slivers: [
          if (grades.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: JournalInsets.only(
                  bottom: MediaQuery.paddingOf(context).bottom,
                ),
                child: ExpressiveState(
                  startAligned: true,
                  highlighted: true,
                  icon: Icons.star_outline_rounded,
                  title: 'Отметок нет',
                  message: 'По этому предмету пока ничего не записано.',
                  action: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Добавить отметку'),
                    onPressed: () => showGradeSheet(context, subject: subject),
                  ),
                ),
              ),
            )
          else ...[
            Inset(
              children: [
                GradesHero(stats: records.stats, details: records.details),
                JournalGroup(
                  key: const ValueKey('subject-insights-group'),
                  margin: const JournalInsets.only(top: 12),
                  header: const SectionHeader('Сводка по предмету', top: 0),
                  children: [
                    GoalCard(
                      subject: subject,
                      balance: records.balance,
                      store: store,
                    ),
                    _GradeTrend(grades: records.chronological),
                  ],
                ),
              ],
            ),
            RecordSliver<Grade>(
              rowsOwnSurface: true,
              top: 12,
              rows: records.rows,
              header: SectionHeader(
                'Все отметки',
                trailing: '${grades.length}',
                top: 0,
              ),
              itemBuilder: (_, i, grade, key) => Reveal(
                key: key,
                animate: _fresh.isFresh(grade.id),
                child: GradeTile(
                  grade: grade,
                  store: store,
                  index: i,
                  count: grades.length,
                  showSubject: false,
                ),
              ),
            ),
          ],
          if (grades.isNotEmpty)
            SliverToBoxAdapter(
              child: SizedBox(
                height: kFabClearance + MediaQuery.paddingOf(context).bottom,
              ),
            ),
        ],
      ),
      backgroundColor: cs.surface,
    );
  }
}

/// Одни и те же данные питают сводку и ленивый список; при смене темы или цели
/// записи не пересортировываются, а состояние строк сохраняется по ID.
class _SubjectRecords {
  _SubjectRecords(List<Grade> grades)
    : stats = GradeStats.of(grades),
      balance = GradeBalance.of(grades);
  final GradeStats stats;
  final GradeBalance balance;
  late final chronological = stats.subjects.isEmpty
      ? <Grade>[]
      : stats.subjects.single.grades;
  late final rows = RecordRows<Grade>(
    chronological.reversed,
    (g) => 'gr-${g.id}',
  );

  late final List<String> details = _details();

  List<String> _details() {
    final minValue = stats.distribution.indexWhere((n) => n > 0) + 1;
    final maxValue = stats.distribution.lastIndexWhere((n) => n > 0) + 1;
    final delta = stats.subjects.single.lastImpact;
    return [
      gradesText(rows.entries.length),
      'от $minValue до $maxValue',
      if (delta != null && delta.abs() >= .005)
        '${delta > 0 ? '+' : '−'}${fmtAvg(delta.abs())}',
    ];
  }
}

/// Диапазон дат и столбики всегда описывают один и тот же видимый отрезок.
class _GradeTrend extends StatelessWidget {
  const _GradeTrend({required this.grades});
  final List<Grade> grades;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.fromLTRB(16, 14, 16, 16),
    child: LayoutBuilder(
      builder: (context, box) {
        final capacity = (box.maxWidth / 8).floor().clamp(1, 24);
        final window = grades
            .skip((grades.length - capacity).clamp(0, grades.length))
            .toList();
        final first = window.first.date, last = window.last.date;
        final dates = sameDay(first, last)
            ? shortDate(last)
            : '${shortDate(first)} – ${shortDate(last)}';
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Semantics(
              header: true,
              child: Text('Динамика отметок', style: context.tt.titleMedium),
            ),
            const SizedBox(height: 4),
            if (window.length == 1)
              Text(
                'Первая отметка: ${window.single.value} · $dates',
                style: context.tt.bodyMedium,
              )
            else ...[
              Text(
                '${gradesText(window.length)} · $dates',
                style: context.tt.bodySmall?.copyWith(
                  color: context.cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              Spark(grades: window, height: 44, barWidth: 24, spread: true),
            ],
          ],
        );
      },
    ),
  );
}
