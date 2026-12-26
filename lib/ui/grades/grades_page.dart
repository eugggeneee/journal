import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/stats.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/empty_records.dart';
import '../kit/components/expressive.dart';
import '../kit/components/feedback.dart';
import '../kit/components/overview.dart';
import '../kit/components/shapes.dart';
import '../kit/components/record_list.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import '../settings/settings_button.dart';
import '../kit/sheets/select_sheet.dart';
import 'grade_calculator_sheet.dart';
import 'grade_sheet.dart';
import 'subject_page.dart';

class GradesPage extends StatefulWidget {
  const GradesPage({super.key});
  @override
  State<GradesPage> createState() => _GradesPageState();
}

class _GradesPageState extends State<GradesPage> {
  int _mode = 0; // 0 — предметы, 1 — журнал
  String? _filter; // предмет в журнале
  final FreshTracker _freshGrades = FreshTracker();
  final FreshTracker _freshSubjects = FreshTracker();
  final _projection = RecordProjection<Grade, _GradeRecords>();
  _GradeRecords? _tracked;
  bool _allowInsertion = false;

  void _selectMode(int next) {
    if (next == _mode) return;
    setState(() {
      _mode = next;
      _allowInsertion = false;
    });
  }

  void _selectFilter(String? next) {
    if (next == _filter) return;
    setState(() {
      _filter = next;
      _allowInsertion = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return RecordPresence(
      populated: store.grades.isNotEmpty,
      child: _content(context, store),
    );
  }

  Widget _content(BuildContext context, AppStore store) {
    final records = _projection.read(store.grades, _GradeRecords.new);
    final stats = records.stats;
    final empty = records.source.isEmpty;
    if (!identical(_tracked, records)) {
      _allowInsertion = _tracked != null;
      _tracked = records;
      _freshGrades.sync(records.source.map((g) => g.id));
      _freshSubjects.sync(stats.subjects.map((s) => s.subject));
    }

    if (empty) {
      return EmptyRecordsPage(
        settingsAction: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton.filledTonal(
              tooltip: gradeCalculatorActionLabel,
              icon: const Icon(Icons.calculate_outlined),
              onPressed: () => showGradeCalculator(context),
            ),
            const SizedBox(width: 4),
            const SettingsButton(),
          ],
        ),
        kind: EmptyRecordsKind.grades,
        onAdd: () => showGradeSheet(context),
      );
    }
    return LargePage(
      title: 'Отметки',
      actions: [
        if (usesLandscapeLayout(context))
          IconButton.filledTonal(
            key: const ValueKey('landscape-add-grade'),
            tooltip: 'Добавить отметку',
            visualDensity: VisualDensity.standard,
            onPressed: () {
              Haptics.selection();
              showGradeSheet(context);
            },
            icon: const Icon(Icons.add_rounded),
          ),
        const SettingsButton(),
        const SizedBox(width: 4),
      ],
      slivers: [
        Inset(
          children: [
            GradesHero(
              stats: stats,
              onCalculator: () => showGradeCalculator(context),
            ),
            const SizedBox(height: 12),
            ExpressiveSwitch<int>(
              segments: const [
                ButtonSegment(
                  value: 0,
                  icon: Icon(Icons.menu_book_outlined),
                  label: Text('Предметы'),
                ),
                ButtonSegment(
                  value: 1,
                  icon: Icon(Icons.history_rounded),
                  label: Text('Журнал'),
                ),
              ],
              value: _mode,
              onChanged: _selectMode,
            ),
          ],
        ),
        RecordModeSlivers(
          mode: _mode,
          slivers: _mode == 0
              ? _subjects(records)
              : _journal(context, store, records),
        ),
      ],
    );
  }

  List<Widget> _subjects(_GradeRecords records) {
    final rows = records.subjects;
    return [
      RecordSliver<SubjectStat>(
        rowsOwnSurface: true,
        top: 8,
        rows: rows,
        header: _GradeSectionHeading(
          'Предметы',
          trailing: subjectsText(rows.entries.length),
        ),
        itemBuilder: (_, i, subject, key) => Reveal(
          key: key,
          animate: _allowInsertion && _freshSubjects.isFresh(subject.subject),
          child: _SubjectCard(
            stat: subject,
            index: i,
            count: rows.entries.length,
          ),
        ),
      ),
    ];
  }

  List<Widget> _journal(
    BuildContext context,
    AppStore store,
    _GradeRecords records,
  ) {
    final subjects = records.subjectNames;
    final filter = subjects.contains(_filter) ? _filter : null;
    final rows = records.journal(filter);
    return [
      _GradeFilterRow(
        label: filter == null ? 'Все предметы' : filter,
        active: filter != null,
        onClear: () => _selectFilter(null),
        onTap: () => showSelectSheet<String>(
          context,
          title: 'Предмет',
          subtitle: 'Показать отметки только по одному предмету',
          value: filter ?? '',
          options: [
            const MenuOption('', 'Все предметы', icon: Icons.apps_rounded),
            for (final s in subjects)
              MenuOption(s, s, icon: Icons.menu_book_outlined),
          ],
          onSelected: (v) => _selectFilter(v.isEmpty ? null : v),
        ),
      ),
      RecordSliver<_GradeJournalEntry>(
        rowsOwnSurface: true,
        rows: rows,
        groupOf: (entry) => entry.month,
        isGroupHeader: (entry) => entry is _GradeMonth,
        itemBuilder: (_, __, entry, key) => switch (entry) {
          _GradeMonth(:final label, :final count) => _GradeSectionHeading(
            label,
            key: key,
            trailing: gradesText(count),
          ),
          _GradeRow(:final grade, :final index, :final count) => Reveal(
            key: key,
            animate: _allowInsertion && _freshGrades.isFresh(grade.id),
            child: GradeTile(
              grade: grade,
              store: store,
              index: index,
              count: count,
            ),
          ),
        },
      ),
    ];
  }
}

/// Prominent overview heading, aligned to the cards without another panel.
class _GradeSectionHeading extends StatelessWidget {
  const _GradeSectionHeading(this.label, {super.key, required this.trailing});
  final String label, trailing;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.fromLTRB(0, 0, 2, 4),
    child: Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 4,
      children: [
        Text(
          label,
          style: context.tt.titleLarge?.copyWith(
            color: context.cs.onSurface,
            fontWeight: JournalType.heading,
          ),
        ),
        Text(
          trailing,
          style: context.tt.labelLarge?.copyWith(
            color: context.cs.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

/// Full-width filter stays solid while the journal scrolls beneath chrome.
class _GradeFilterRow extends StatelessWidget {
  const _GradeFilterRow({
    required this.label,
    required this.active,
    required this.onClear,
    required this.onTap,
  });
  final String label;
  final bool active;
  final VoidCallback onClear, onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final bg = active ? cs.secondaryContainer : journalGroupRow(cs);
    final fg = active ? cs.onSecondaryContainer : cs.onSurface;
    return SliverToBoxAdapter(
      child: Padding(
        padding: const JournalInsets.fromLTRB(16, 8, 16, 8),
        child: Material(
          color: bg,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: onTap,
                  child: Padding(
                    padding: const JournalInsets.fromLTRB(16, 12, 12, 12),
                    child: Row(
                      children: [
                        Icon(Icons.filter_list_rounded, color: fg),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            label,
                            style: context.tt.titleMedium?.copyWith(color: fg),
                          ),
                        ),
                        Icon(Icons.expand_more_rounded, color: fg),
                      ],
                    ),
                  ),
                ),
              ),
              if (active)
                IconButton(
                  tooltip: 'Сбросить фильтр',
                  onPressed: onClear,
                  icon: Icon(Icons.close_rounded, color: fg),
                ),
              if (active) const SizedBox(width: 4),
            ],
          ),
        ),
      ),
    );
  }
}

class _GradeRecords {
  _GradeRecords(this.source);

  final List<Grade> source;
  late final GradeStats stats = GradeStats.of(source);
  late final subjects = RecordRows<SubjectStat>(
    [...stats.subjects]..sort((a, b) => a.subject.compareTo(b.subject)),
    (subject) => 'sub-${subject.subject}',
  );
  late final List<String> subjectNames = [
    for (final s in subjects.entries) s.subject,
  ];
  final _journals = <String?, RecordRows<_GradeJournalEntry>>{};

  RecordRows<_GradeJournalEntry> journal(String? filter) =>
      _journals.putIfAbsent(filter, () {
        final sorted =
            source.where((g) => filter == null || g.subject == filter).toList()
              ..sort((a, b) {
                final c = b.date.compareTo(a.date);
                return c != 0 ? c : compareGradeIds(b.id, a.id);
              });
        final byMonth = <String, List<Grade>>{};
        for (final g in sorted) {
          byMonth.putIfAbsent(monthYear(g.date), () => []).add(g);
        }
        return RecordRows<_GradeJournalEntry>([
          for (final entry in byMonth.entries) ...[
            _GradeMonth(entry.key, entry.value.length),
            for (var i = 0; i < entry.value.length; i++)
              _GradeRow(entry.key, entry.value[i], i, entry.value.length),
          ],
        ], (row) => row.key);
      });
}

sealed class _GradeJournalEntry {
  const _GradeJournalEntry(this.month);
  final String month;
  String get key;
}

class _GradeMonth extends _GradeJournalEntry {
  const _GradeMonth(super.month, this.count);
  String get label => month;
  final int count;
  @override
  String get key => 'month-$label';
}

class _GradeRow extends _GradeJournalEntry {
  const _GradeRow(super.month, this.grade, this.index, this.count);
  final Grade grade;
  final int index, count;
  @override
  String get key => 'gr-${grade.id}';
}

/// Итоговая карточка: средний балл и распределение по 10-балльной шкале.
class GradesHero extends StatelessWidget {
  const GradesHero({
    super.key,
    required this.stats,
    this.details,
    this.onCalculator,
  });
  final GradeStats stats;
  final List<String>? details;
  final VoidCallback? onCalculator;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final fg = primaryTone(cs).fg;
    final highest = stats.distribution.fold<int>(0, (a, b) => a > b ? a : b);
    final summary = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            return Row(
              children: [
                Expanded(
                  child: Text(
                    'Средний балл',
                    style: tt.labelLarge?.copyWith(color: fg),
                  ),
                ),
                if (onCalculator != null)
                  Tooltip(
                    message: gradeCalculatorActionLabel,
                    child: box.maxWidth / scale < 264
                        ? IconButton.filledTonal(
                            visualDensity: VisualDensity.standard,
                            onPressed: onCalculator,
                            icon: const Icon(Icons.calculate_outlined),
                          )
                        : FilledButton.tonalIcon(
                            onPressed: onCalculator,
                            icon: const Icon(
                              Icons.calculate_outlined,
                              size: 20,
                            ),
                            label: const Text('Калькулятор'),
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(48, 48),
                              padding: const JournalInsets.symmetric(
                                horizontal: 12,
                              ),
                            ),
                          ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: AnimatedNumber(
            value: stats.average ?? 0,
            format: fmtApproxAvg,
            style: tt.displayMedium?.copyWith(
              color: fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(height: 6),
        if (details != null)
          Text(details!.join(' · '), style: tt.labelLarge?.copyWith(color: fg))
        else
          _GradeMetricPair(stats: stats),
      ],
    );
    final chartBg = cs.surfaceContainerHigh;
    Widget chart(BorderRadius radius) => Material(
      color: chartBg,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const JournalInsets.fromLTRB(16, 12, 16, 12),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          label: 'Распределение отметок',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ExcludeSemantics(
                child: Text('Распределение отметок', style: tt.titleMedium),
              ),
              const SizedBox(height: 8),
              LayoutBuilder(
                builder: (context, box) {
                  // На крупном шрифте «10» не сжимается относительно остальных
                  // делений: две строки используют прежнюю общую шкалу высот.
                  final minSlot =
                      MediaQuery.textScalerOf(context)
                              .scale(tt.labelMedium?.fontSize ?? 14) *
                          1.4 +
                      4;
                  final perRow =
                      box.maxWidth >= minSlot * stats.distribution.length
                      ? stats.distribution.length
                      : 5;
                  final labelStyle = tt.labelMedium;
                  final labelHeight =
                      MediaQuery.textScalerOf(context)
                          .scale(labelStyle?.fontSize ?? 12) *
                      (labelStyle?.height ?? 1.33);
                  final rowHeight = 38 + 7 + 2 * labelHeight;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (
                        var start = 0;
                        start < stats.distribution.length;
                        start += perRow
                      ) ...[
                        if (start > 0)
                          const SizedBox(height: JournalLayout.titleGap),
                        ConstrainedBox(
                          constraints: BoxConstraints(minHeight: rowHeight),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (
                                var i = start;
                                i < start + perRow &&
                                    i < stats.distribution.length;
                                i++
                              )
                                Expanded(
                                  child: _DistributionBar(
                                    grade: i + 1,
                                    count: stats.distribution[i],
                                    highest: highest,
                                    color: cs.onSurfaceVariant,
                                    background: chartBg,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    final tone = primaryTone(cs);
    Widget hero(BorderRadius radius) => SegmentCard(
      key: const ValueKey('grades-summary-hero'),
      index: 0,
      count: 1,
      color: tone.bg,
      borderRadius: radius,
      appear: false,
      child: Stack(
        children: [
          if (!MediaQuery.highContrastOf(context))
            PositionedDirectional(
              top: -64,
              end: -44,
              child: IgnorePointer(
                child: Builder(
                  builder: (context) => Container(
                    width: 224,
                    height: 224,
                    decoration: ShapeDecoration(
                      color: tone.fg.withValues(alpha: .075),
                      shape: RecordPresence.shapeOf(
                        context,
                        expressiveShape(JournalShape.softCookie),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const JournalInsets.all(JournalLayout.cardPad),
            child: summary,
          ),
        ],
      ),
    );
    // The former HeroCard revealed its summary and plot as one unit.
    return Appear(
      child: LayoutBuilder(
        builder: (context, bounds) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          if (usesLandscapeLayout(context) &&
              bounds.maxWidth >= 500 &&
              scale <= 1.55) {
            return Row(
              key: const ValueKey('grades-landscape-summary'),
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  flex: 4,
                  child: hero(
                    const BorderRadius.horizontal(
                      left: Radius.circular(40),
                      right: Radius.circular(8),
                    ),
                  ),
                ),
                const SizedBox(width: JournalLayout.groupGap),
                Expanded(
                  flex: 5,
                  child: chart(
                    const BorderRadius.horizontal(
                      left: Radius.circular(8),
                      right: Radius.circular(28),
                    ),
                  ),
                ),
              ],
            );
          }
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            key: const ValueKey('grades-summary-group'),
            children: [
              hero(
                const BorderRadius.vertical(
                  top: Radius.circular(40),
                  bottom: Radius.circular(8),
                ),
              ),
              const SizedBox(height: JournalLayout.groupGap),
              chart(
                const BorderRadius.vertical(
                  top: Radius.circular(8),
                  bottom: Radius.circular(28),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _GradeMetricPair extends StatelessWidget {
  const _GradeMetricPair({required this.stats});
  final GradeStats stats;

  Widget tile(BuildContext context, String label, int value, bool first) {
    final cs = context.cs;
    return Material(
      color: Color.lerp(cs.primaryContainer, cs.surfaceContainerLow, .6),
      borderRadius: BorderRadius.horizontal(
        left: Radius.circular(first ? 24 : 8),
        right: Radius.circular(first ? 8 : 24),
      ),
      child: Semantics(
        label: '$value $label',
        excludeSemantics: true,
        child: Padding(
          padding: const JournalInsets.fromLTRB(12, 8, 12, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$value',
                style: context.tt.headlineSmall?.copyWith(
                  fontWeight: JournalType.heading,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                label,
                style: context.tt.labelMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final labels = [
      gradesText(stats.count),
      subjectsText(stats.subjects.length),
    ];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: tile(
            context,
            labels[0].split(' ').skip(1).join(' '),
            stats.count,
            true,
          ),
        ),
        const SizedBox(width: 3),
        Expanded(
          child: tile(
            context,
            labels[1].split(' ').skip(1).join(' '),
            stats.subjects.length,
            false,
          ),
        ),
      ],
    );
  }
}

class _DistributionBar extends StatelessWidget {
  const _DistributionBar({
    required this.grade,
    required this.count,
    required this.highest,
    required this.color,
    required this.background,
  });
  final int grade, count, highest;
  final Color color, background;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    label: 'Отметка $grade, ${gradesText(count)}',
    excludeSemantics: true,
    child: Padding(
      padding: const JournalInsets.symmetric(horizontal: 2),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (count > 1)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '$count',
                style: context.tt.labelSmall?.copyWith(color: color),
              ),
            ),
          const SizedBox(height: 3),
          MotionValue.sampled(
            target: count == 0 ? 4 : 8 + 30 * count / highest,
            bounds: (4, 38),
            builder: (context, extent, speed, child) => SizedBox(
              width: double.infinity,
              height: extent,
              child: _ChartInkCap(speed: speed / 90, child: child!),
            ),
            child: AnimatedContainer(
              duration: context.paletteMotion(Motion.short),
              curve: Motion.effects,
              decoration: BoxDecoration(
                color: count == 0
                    ? color.withValues(alpha: .24)
                    : gradeChartFill(context, grade, background: background),
                borderRadius: BorderRadius.circular(8),
              ),
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              '$grade',
              style: context.tt.labelMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    ),
  );
}

class _SubjectCard extends StatelessWidget {
  const _SubjectCard({
    required this.stat,
    required this.index,
    required this.count,
  });
  final SubjectStat stat;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final impact = stat.lastImpact;
    final last = stat.grades.length > 12
        ? stat.grades.sublist(stat.grades.length - 12)
        : stat.grades;
    final goal = StoreScope.of(context).settings.goals[stat.subject];
    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          stat.subject,
          style: context.tt.titleMedium?.copyWith(
            fontWeight: JournalType.emphasis,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          '${gradesText(stat.count)} · последняя ${stat.last.value}',
          style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 6),
        Spark(grades: last, height: 24, barWidth: 10),
      ],
    );
    final average = DecoratedBox(
      decoration: BoxDecoration(
        color: cs.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Padding(
        padding: const JournalInsets.fromLTRB(12, 10, 12, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            AnimatedNumber(
              value: stat.average,
              format: fmtApproxAvg,
              style: context.tt.headlineSmall?.copyWith(
                color: cs.onSecondaryContainer,
                fontWeight: JournalType.heading,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            Wrap(
              spacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  goal == null ? 'средний балл' : 'цель $goal',
                  style: context.tt.labelSmall?.copyWith(
                    color: cs.onSecondaryContainer,
                  ),
                ),
                if (impact != null && impact.abs() >= .005)
                  Icon(
                    impact > 0
                        ? Icons.trending_up_rounded
                        : Icons.trending_down_rounded,
                    size: 14,
                    color: cs.onSecondaryContainer,
                    semanticLabel: impact > 0
                        ? 'Средний балл вырос'
                        : 'Средний балл снизился',
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    return SegmentCard(
      index: index,
      count: count,
      appear: false,
      child: RecordModeRow(
        child: Padding(
          padding: const JournalInsets.fromLTRB(16, 12, 12, 12),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              return box.maxWidth / scale < 250
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [info, const SizedBox(height: 10), average],
                    )
                  : Row(
                      children: [
                        Expanded(child: info),
                        const SizedBox(width: 12),
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: box.maxWidth * .4,
                          ),
                          child: SizedBox(width: 116 * scale, child: average),
                        ),
                      ],
                    );
            },
          ),
        ),
      ),
      onTap: () {
        // A second pointer packet may arrive before the first route repaints.
        // The source route's live state changes synchronously at push time.
        if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
          return;
        }
        Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => SubjectPage(subject: stat.subject),
          ),
        );
      },
    );
  }
}

/// Компактный график в списке предметов, либо полноширинная история на странице предмета.
class Spark extends StatelessWidget {
  const Spark({
    super.key,
    required this.grades,
    this.height = 28,
    this.barWidth = 8,
    this.spread = false,
  });
  final List<Grade> grades;
  final double height, barWidth;
  final bool spread;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: spread ? null : height,
    child: LayoutBuilder(
      builder: (context, box) {
        if (grades.isEmpty) return const SizedBox.shrink();
        final capacity = (box.maxWidth / 8).floor().clamp(1, 30);
        final window = grades
            .skip((grades.length - capacity).clamp(0, grades.length))
            .toList();
        final change = window.last.value - window.first.value;
        final trend = change == 0
            ? 'без изменений'
            : change > 0
            ? 'рост на $change'
            : 'снижение на ${-change}';
        final slot = box.maxWidth / window.length;
        final step = slot.clamp(0.0, barWidth + 3).toDouble();
        final gap = step > 4 ? 3.0 : step * .25;
        final width = spread
            ? (slot * .72).clamp(0.0, barWidth).toDouble()
            : step - gap;
        // Не ужимаем цифры при увеличении шрифта. Густую серию можно прочесть
        // в журнале ниже; экранному диктору всё равно доступны точные значения.
        final labels =
            spread &&
            window.length <= 8 &&
            slot >= MediaQuery.textScalerOf(context).scale(18) + 4;
        Widget bar(Grade g) => MotionValue.sampled(
          key: ValueKey(g.id),
          // Анимируем отметку, не ширину колонки: поворот экрана и смена
          // масштаба шрифта сразу дают графику новое место.
          target: g.value.toDouble(),
          bounds: (1, 10),
          builder: (_, value, speed, child) => Padding(
            padding: spread
                ? JournalInsets.zero
                : JournalInsets.only(right: gap),
            child: SizedBox(
              width: width,
              height: 4 + (height - 4) * value / 10,
              child: _ChartInkCap(speed: speed / 15, child: child!),
            ),
          ),
          child: AnimatedContainer(
            duration: context.paletteMotion(Motion.short),
            curve: Motion.effects,
            decoration: BoxDecoration(
              color: gradeChartFill(
                context,
                g.value,
                background: journalGroupRow(context.cs),
              ),
              borderRadius: BorderRadius.circular(spread ? 100 : 4),
            ),
          ),
        );
        return Semantics(
          label: [
            'Показано ${window.length} из ${grades.length}, с ${shortDate(window.first.date)} по ${shortDate(window.last.date)}, $trend',
            if (spread) 'Отметки: ${window.map((g) => g.value).join(', ')}',
          ].join('. '),
          excludeSemantics: true,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight:
                  height +
                  (labels
                      ? 4 + MediaQuery.textScalerOf(context).scale(12) * 1.4
                      : 0),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final g in window)
                  if (!spread)
                    bar(g)
                  else
                    Expanded(
                      key: ValueKey('history-grade-${g.id}'),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          bar(g),
                          if (labels) ...[
                            const SizedBox(height: 4),
                            Text(
                              '${g.value}',
                              style: context.tt.labelSmall?.copyWith(
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                                color: context.cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
              ],
            ),
          ),
        );
      },
    ),
  );
}

class GradeTile extends StatelessWidget {
  const GradeTile({
    super.key,
    required this.grade,
    required this.store,
    required this.index,
    required this.count,
    this.showSubject = true,
  });
  final Grade grade;
  final AppStore store;
  final int index;
  final int count;
  final bool showSubject;

  @override
  Widget build(BuildContext context) {
    final tone = gradeTone(context, grade.value);
    final sub = [
      if (showSubject && grade.kind.isNotEmpty) grade.kind,
      if (grade.note.isNotEmpty) grade.note,
    ].join(' · ');
    final title = showSubject
        ? grade.subject
        : (grade.kind.isEmpty ? 'Без пометки' : grade.kind);
    final subtitle = showSubject ? sub : grade.note;
    // Истинные вставки анимирует Reveal по id. Переключение фильтра или
    // повторное появление при прокрутке не должно скрывать запись.
    return EntryTile(
      appear: false,
      index: index,
      count: count,
      dismissKey: ValueKey('g-${grade.id}'),
      onDelete: () {
        final m = ScaffoldMessenger.of(context);
        store.deleteGrade(grade.id);
        Haptics.medium();
        showUndo(m, 'Отметка удалена', () => store.saveGrade(grade));
      },
      onTap: () => showGradeSheet(context, edit: grade),
      badge: CookieIcon(
        size: 50,
        bg: tone.bg,
        glyph: Semantics(
          label: 'Отметка ${grade.value}',
          excludeSemantics: true,
          child: Padding(
            padding: const JournalInsets.all(6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                '${grade.value}',
                maxLines: 1,
                softWrap: false,
                style: context.tt.titleLarge?.copyWith(
                  color: tone.fg,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
      title: title,
      subtitle: subtitle,
      trailing: shortDate(grade.date),
    );
  }
}

/// The leading shoulder bends inside the already measured bar. Its top and
/// baseline keep representing exactly the spring's bounded data value.
class _ChartInkCap extends StatelessWidget {
  const _ChartInkCap({required this.speed, required this.child});
  final double speed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final strain = speed / (1 + speed.abs());
    return ClipPath(
      clipper: _ChartShoulder(strain),
      clipBehavior: strain == 0 ? Clip.none : Clip.antiAlias,
      child: child,
    );
  }
}

class _ChartShoulder extends CustomClipper<Path> {
  const _ChartShoulder(this.strain);
  final double strain;

  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    // The top rolls across the column as it rises, the waist draws
    // inward as it falls. The baseline and the maximum stay fixed.
    final pull = strain.abs();
    final roll = w * .68 * pull;
    final drop = h.clamp(0, 24) * pull;
    final waist = w * .23 * pull;
    final right = strain > 0;
    final cap = right ? w - roll : roll;
    return Path()
      ..moveTo(0, h)
      ..cubicTo(waist, h * .65, 0, drop, 0, right ? 0 : drop)
      ..cubicTo(0, 0, cap * .67, 0, cap, 0)
      ..cubicTo(cap + (w - cap) * .52, 0, w, 0, w, right ? drop : 0)
      ..cubicTo(w, drop, w - waist, h * .65, w, h)
      ..close();
  }

  @override
  bool shouldReclip(_ChartShoulder old) => old.strain != strain;
}
