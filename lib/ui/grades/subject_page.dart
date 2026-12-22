import '../../data/models.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../logic/stats.dart';
import '../../logic/grade_balance.dart';
import '../app/scope.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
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

  @override
  State<SubjectPage> createState() => _SubjectPageState();
}

class _SubjectPageState extends State<SubjectPage> {
  final FreshTracker _fresh = FreshTracker();

  @override
  Widget build(BuildContext context) {
    final subject = widget.subject;
    final store = StoreScope.of(context);
    final cs = context.cs;
    final grades = store.gradesOf(subject)
      ..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : compareGradeIds(b.id, a.id);
      });
    _fresh.sync(grades.map((g) => g.id));
    final balance = GradeBalance.of(grades);
    final chrono = grades.reversed.toList();
    final minValue = grades.isEmpty
        ? 0
        : grades.map((g) => g.value).reduce((a, b) => a < b ? a : b);
    final maxValue = grades.isEmpty
        ? 0
        : grades.map((g) => g.value).reduce((a, b) => a > b ? a : b);
    String? trend;
    if (grades.length >= 2) {
      final before = chrono.sublist(0, chrono.length - 1);
      final diff = balance.average! - GradeBalance.of(before).average!;
      if (diff.abs() >= 0.005) {
        trend = '${diff > 0 ? '+' : '−'}${fmtAvg(diff.abs())}';
      }
    }

    return Scaffold(
      floatingActionButton: grades.isEmpty
          ? null
          : FloatingActionButton.extended(
              onPressed: () => showGradeSheet(context, subject: subject),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Отметка'),
            ),
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            SubHeader(subject, maxLines: 2, actions: [
              IconButton(tooltip: gradeCalculatorActionLabel, icon: const Icon(Icons.calculate_outlined),
                onPressed: () => showGradeCalculator(context, subject: subject)),
            ]),
            if (grades.isEmpty)
              SliverFillRemaining(
                hasScrollBody: false,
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
              )
            else
              Inset(
                children: [
                  GradesHero(
                    stats: GradeStats.of(grades),
                    details: [
                      gradesText(grades.length),
                      'от $minValue до $maxValue',
                      if (trend != null) trend,
                    ],
                  ),
                  const SizedBox(height: 8),
                  GoalCard(
                    subject: subject,
                    balance: balance,
                    store: store,
                  ),
                  SectionHeader('Все отметки', trailing: '${grades.length}'),
                  for (var i = 0; i < grades.length; i++)
                    Reveal(
                      key: ValueKey('gr-${grades[i].id}'),
                      animate: _fresh.isFresh(grades[i].id),
                      child: GradeTile(
                        grade: grades[i],
                        store: store,
                        index: i,
                        count: grades.length,
                        showSubject: false,
                      ),
                    ),
                ],
              ),
            if (grades.isNotEmpty)
              Inset(
                children: [
                  const SectionHeader('Динамика отметок'),
                  if (chrono.length > 24)
                    Text('Последние 24 · ${shortDate(chrono[chrono.length-24].date)} – ${shortDate(chrono.last.date)}'),
                  SegmentCard(
                    index: 0,
                    count: 1,
                    child: Padding(
                      padding: const JournalInsets.all(16),
                      child: Spark(
                        grades: chrono.length > 24
                            ? chrono.sublist(chrono.length - 24)
                            : chrono,
                        height: 32,
                        barWidth: 8,
                      ),
                    ),
                  ),
                ],
              ),
            if (grades.isNotEmpty)
              const SliverToBoxAdapter(child: SizedBox(height: kFabClearance)),
          ],
        ),
      ),
      backgroundColor: cs.surface,
    );
  }
}
