import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../../logic/stats.dart';
import '../app/record_day.dart';
import '../app/scope.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/empty_records.dart';
import '../kit/components/expressive.dart';
import '../kit/components/feedback.dart';
import '../kit/components/overview.dart';
import '../kit/components/record_list.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import '../settings/settings_button.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart';
import '../settings/settings_pages.dart';
import 'absence_heatmap.dart';
import 'absence_limit.dart';
import 'absence_sheet.dart';

class AbsencesPage extends StatefulWidget {
  const AbsencesPage({super.key});
  @override
  State<AbsencesPage> createState() => _AbsencesPageState();
}

class _AbsencesPageState extends State<AbsencesPage>
    with WidgetsBindingObserver {
  int _mode = 0; // 0 — календарь, 1 — журнал
  DateTime? _calendarMonth;
  int _filter = 0; // 0 все, 1 без уважительной, 2 по уважительной
  final FreshTracker _fresh = FreshTracker();
  final FreshTracker _freshSubjects = FreshTracker();
  final _projection = RecordProjection<Absence, _AbsenceRecords>();
  _AbsenceRecords? _tracked;
  bool _allowInsertion = false;
  bool _firstOverview = true;

  void _selectMode(int next) {
    if (next == _mode) return;
    setState(() {
      _mode = next;
      _allowInsertion = false;
      _firstOverview = false;
    });
  }

  void _selectFilter(int next) {
    if (next == _filter) return;
    setState(() {
      _filter = next;
      _allowInsertion = false;
    });
  }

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

  // Приложение могло пролежать в фоне до нового месяца — счётчики пересчитываются при возвращении.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) setState(() {});
  }

  void _openSemester(BuildContext context, Semester sem, int hours) {
    showAdaptiveSheet<void>(
      context,
      (ctx) => _SemesterSheet(semester: sem, hours: hours),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return RecordPresence(
      populated: store.absences.isNotEmpty,
      child: _content(context, store),
    );
  }

  Widget _content(BuildContext context, AppStore store) {
    final records = _projection.read(store.absences, _AbsenceRecords.new);
    final empty = records.source.isEmpty;
    final stats = records.stats;
    final now = journalNow();
    final semester = store.semesterOn(now);
    final (monthHours, semesterHours) = records.limits(now, semester);
    if (!identical(_tracked, records)) {
      _allowInsertion = _tracked != null;
      _tracked = records;
      _fresh.sync(records.source.map((a) => a.id));
      _freshSubjects.sync(stats.bySubjectHours.keys);
    }

    if (empty) {
      return EmptyRecordsPage(
        settingsAction: const SettingsButton(),
        kind: EmptyRecordsKind.absences,
        onAdd: () => showAbsenceSheet(context),
        onDetails: () => _openSemester(context, semester, semesterHours),
      );
    }
    final switcher = ExpressiveSwitch<int>(
      segments: const [
        ButtonSegment(
          value: 0,
          icon: Icon(Icons.calendar_today_outlined),
          label: Text('Календарь'),
        ),
        ButtonSegment(
          value: 1,
          icon: Icon(Icons.history_rounded),
          label: Text('Журнал'),
        ),
      ],
      value: _mode,
      onChanged: _selectMode,
    );

    return LargePage(
      title: 'Пропуски',
      actions: [
        if (usesLandscapeLayout(context))
          IconButton.filledTonal(
            key: const ValueKey('landscape-add-absence'),
            tooltip: 'Добавить пропуск',
            visualDensity: VisualDensity.standard,
            onPressed: () {
              Haptics.selection();
              showAbsenceSheet(context);
            },
            icon: const Icon(Icons.add_rounded),
          ),
        const SettingsButton(),
        const SizedBox(width: 4),
      ],
      subtitle: hoursMissed(stats.totalHours),
      slivers: [
        Inset(children: [switcher, const SizedBox(height: 8)]),
        RecordModeSlivers(
          mode: _mode,
          slivers: _mode == 0
              ? [
                  Inset(
                    children: [
                      LayoutBuilder(
                        builder: (context, bounds) {
                          final scale =
                              MediaQuery.textScalerOf(context).scale(16) / 16;
                          final summary = Column(
                            key: const ValueKey('absence-summary-group'),
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              LimitCounters(
                                animateEntrance: _firstOverview,
                                monthHours: monthHours,
                                semesterHours: semesterHours,
                                semester: semester,
                                onSemesterTap: () => _openSemester(
                                  context,
                                  semester,
                                  semesterHours,
                                ),
                              ),
                              const SizedBox(height: JournalLayout.groupGap),
                              LimitBanners(
                                monthHours: monthHours,
                                semesterHours: semesterHours,
                                semester: semester,
                              ),
                              AbsencesHero(
                                stats: stats,
                                animateEntrance: _firstOverview,
                              ),
                            ],
                          );
                          final heatMap = AbsenceHeatmap(
                            animateEntrance: _firstOverview,
                            store: store,
                            recordsToken: records,
                            initialMonth: _calendarMonth,
                            onMonthChanged: (month) => _calendarMonth = month,
                          );
                          if (usesLandscapeLayout(context) &&
                              bounds.maxWidth >= 640 &&
                              scale <= 1.35) {
                            return Row(
                              key: const ValueKey('absence-landscape-overview'),
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(flex: 6, child: summary),
                                const SizedBox(width: 14),
                                Expanded(flex: 5, child: heatMap),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              summary,
                              const SizedBox(
                                height: JournalLayout.groupSeparation,
                              ),
                              heatMap,
                            ],
                          );
                        },
                      ),
                    ],
                  ),
                  ..._subjects(records),
                ]
              : _journal(context, store, records),
        ),
      ],
    );
  }

  List<Widget> _journal(
    BuildContext context,
    AppStore store,
    _AbsenceRecords records,
  ) {
    final rows = records.journal(_filter);
    return [
      Inset(
        children: [
          Row(
            children: [
              Expanded(
                child: FilledButton.tonal(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(64, 48),
                    padding: const JournalInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                  ),
                  onPressed: () => showSelectSheet<int>(
                    context,
                    title: 'Показать пропуски',
                    value: _filter,
                    options: const [
                      MenuOption(0, 'Все пропуски', icon: Icons.apps_rounded),
                      MenuOption(
                        1,
                        'Без уважительной',
                        icon: Icons.event_busy_rounded,
                      ),
                      MenuOption(
                        2,
                        'По уважительной',
                        icon: Icons.verified_rounded,
                      ),
                    ],
                    onSelected: _selectFilter,
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.filter_list_rounded),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          const [
                            'Все пропуски',
                            'Без уважительной',
                            'По уважительной',
                          ][_filter],
                        ),
                      ),
                      const Icon(Icons.expand_more_rounded),
                    ],
                  ),
                ),
              ),
              if (_filter != 0) ...[
                const SizedBox(width: 4),
                IconButton.filledTonal(
                  tooltip: 'Сбросить фильтр',
                  onPressed: () => _selectFilter(0),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ],
          ),
        ],
      ),
      if (rows.entries.isEmpty)
        const SliverNote(
          'Нет пропусков с таким фильтром',
          key: ValueKey('absence-filter-empty'),
        ),
      if (rows.entries.isNotEmpty)
        RecordSliver<Absence>(
          rowsOwnSurface: true,
          top: 16,
          rows: rows,
          itemBuilder: (context, i, absence, key) => _absenceTile(
            context,
            absence,
            store,
            i,
            rows.entries.length,
            key,
            _allowInsertion && _fresh.isFresh(absence.id),
          ),
        ),
    ];
  }

  List<Widget> _subjects(_AbsenceRecords records) {
    final stats = records.stats;
    final rows = records.subjects;
    final maxV = rows.entries.isEmpty ? 1 : rows.entries.first.value;
    return [
      RecordSliver<MapEntry<String, int>>(
        rowsOwnSurface: true,
        top: 8,
        rows: rows,
        header: SectionHeader(
          'Часы по предметам',
          trailing: subjectsText(rows.entries.length),
          top: 4,
        ),
        itemBuilder: (context, i, entry, key) => _subjectCard(
          context,
          name: entry.key.isEmpty ? 'Без предмета' : entry.key,
          hours: entry.value,
          records: stats.bySubjectCount[entry.key] ?? 0,
          last: stats.lastBySubject[entry.key],
          share: entry.value / maxV,
          index: i,
          count: rows.entries.length,
          key: key,
          fresh: _allowInsertion && _freshSubjects.isFresh(entry.key),
        ),
      ),
    ];
  }
}

class _AbsenceRecords {
  _AbsenceRecords(this.source);

  final List<Absence> source;
  late final AbsenceStats stats = AbsenceStats.of(source);
  late final subjects = RecordRows<MapEntry<String, int>>(
    stats.bySubjectHours.entries.toList()..sort((a, b) {
      final c = b.value.compareTo(a.value);
      return c != 0 ? c : a.key.compareTo(b.key);
    }),
    (subject) => 'subj-${subject.key}',
  );
  final _journals = <int, RecordRows<Absence>>{};
  (int, int, DateTime, DateTime)? _limitsKey;
  (int, int)? _limits;

  (int, int) limits(DateTime now, Semester semester) {
    final key = (now.year, now.month, semester.start, semester.end);
    if (key == _limitsKey) return _limits!;
    _limitsKey = key;
    return _limits = (
      monthUnexcusedHours(source, now),
      semesterUnexcusedHours(source, semester),
    );
  }

  RecordRows<Absence> journal(int filter) => _journals.putIfAbsent(
    filter,
    () => RecordRows<Absence>(
      source
          .where((a) => filter == 0 || (filter == 1 ? !a.excused : a.excused))
          .toList()
        ..sort((a, b) {
          final c = b.date.compareTo(a.date);
          return c != 0 ? c : a.lesson.compareTo(b.lesson);
        }),
      (absence) => 'ab-${absence.id}',
    ),
  );
}

/// Карточка предмета в соединённой ленивой группе без второй подложки.
Widget _subjectCard(
  BuildContext context, {
  required String name,
  required int hours,
  required int records,
  required DateTime? last,
  required double share,
  required int index,
  required int count,
  required Key key,
  required bool fresh,
}) => SegmentCard(
  key: key,
  index: index,
  count: count,
  appear: false,
  child: Reveal(
    animate: fresh,
    child: RecordModeRow(
      child: Padding(
        padding: const JournalInsets.fromLTRB(16, 12, 12, 12),
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final info = Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: context.tt.titleMedium?.copyWith(
                    fontWeight: JournalType.emphasis,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  last == null
                      ? absencesText(records)
                      : '${absencesText(records)} · последний ${shortDate(last)}',
                  style: context.tt.bodySmall?.copyWith(
                    color: context.cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 9),
                _AnimatedBar(value: share, color: context.cs.primary),
              ],
            );
            final total = ValuePill(
              key: ValueKey('absence-subject-total-$name'),
              tone: neutralTone(context),
              child: AnimatedNumber(
                value: hours.toDouble(),
                format: (v) => '${v.round()} ч',
              ),
            );
            // Use the same typography-aware breakpoint as the grades subject
            // card. At 200% a value must not squeeze a subject into letters.
            return box.maxWidth / scale < 250
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      info,
                      const SizedBox(height: JournalLayout.itemGap),
                      total,
                    ],
                  )
                : Row(
                    children: [
                      Expanded(child: info),
                      const SizedBox(width: JournalLayout.titleGap),
                      total,
                    ],
                  );
          },
        ),
      ),
    ),
  ),
);

/// Итоговая карточка пропусков: всего часов и доля уважительных. Цвета — из палитры Material Design.
class AbsencesHero extends StatelessWidget {
  const AbsencesHero({
    super.key,
    required this.stats,
    this.animateEntrance = true,
  });
  final bool animateEntrance;
  final AbsenceStats stats;

  @override
  Widget build(BuildContext context) {
    final tone = Tone(context.cs.surfaceContainerLow, context.cs.onSurface);
    final fg = tone.fg;
    final unex = stats.unexcusedHours;
    final ex = stats.excusedHours;
    final pairsValue = stats.totalHours / 2;
    final pairs = '≈ ${pairsText(pairsValue)}';
    final unexColor = absenceAccent(context, excused: false);
    final exColor = absenceAccent(context, excused: true);
    return SegmentCard(
      appear: animateEntrance,
      index: 0,
      count: 1,
      color: tone.bg,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(8),
        bottom: Radius.circular(28),
      ),
      child: Padding(
        padding: const JournalInsets.fromLTRB(20, 16, 20, 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'По причинам',
              style: context.tt.titleLarge?.copyWith(
                color: fg,
                fontWeight: JournalType.emphasis,
              ),
            ),
            const SizedBox(height: 3),
            Text(
              '${hoursText(stats.totalHours)} за всё время · $pairs',
              style: context.tt.bodyMedium?.copyWith(color: fg),
            ),
            const SizedBox(height: 12),
            _SplitBar(
              unexcused: unex,
              excused: ex,
              unexColor: unexColor,
              exColor: exColor,
              gapColor: tone.bg,
              emptyColor: fg.withValues(alpha: .20),
            ),
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, box) {
                final un = _ReasonTile(
                  label: 'Без уважительной',
                  hours: unex,
                  tone: absenceTone(context, excused: false),
                );
                final exc = _ReasonTile(
                  label: 'По уважительной',
                  hours: ex,
                  tone: absenceTone(context, excused: true),
                );
                if (box.maxWidth /
                        (MediaQuery.textScalerOf(context).scale(16) / 16) <
                    255)
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [un, const SizedBox(height: 4), exc],
                  );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: un),
                    const SizedBox(width: 4),
                    Expanded(child: exc),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// Двухцветная шкала «без уважительной / по уважительной»: границы плавно сдвигаются при изменении данных.
class _SplitBar extends StatelessWidget {
  const _SplitBar({
    required this.unexcused,
    required this.excused,
    required this.unexColor,
    required this.exColor,
    required this.gapColor,
    required this.emptyColor,
  });
  final int unexcused;
  final int excused;
  final Color unexColor;
  final Color exColor;
  final Color gapColor;
  final Color emptyColor;

  @override
  Widget build(BuildContext context) {
    final total = unexcused + excused;
    final share = total == 0 ? 0.0 : unexcused / total;
    return ClipRRect(
      borderRadius: BorderRadius.circular(8),
      child: SizedBox(
        height: 10,
        child: LayoutBuilder(
          builder: (context, box) {
            return MotionValue(
              target: share,
              domain: MotionDomain.effects,
              builder: (context, v, _) {
                final filled = total == 0 ? 0.0 : box.maxWidth * v.clamp(0, 1);
                final gap = math.min(
                  3.0,
                  math.min(filled, box.maxWidth - filled),
                );
                return Stack(
                  key: const ValueKey('absence-split-contour'),
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: total == 0 ? emptyColor : gapColor,
                      ),
                    ),
                    if (total > 0) ...[
                      PositionedDirectional(
                        start: 0,
                        top: 0,
                        bottom: 0,
                        width: filled - gap,
                        child: ColoredBox(
                          key: const ValueKey('absence-split-unexcused'),
                          color: unexColor,
                        ),
                      ),
                      PositionedDirectional(
                        start: filled,
                        top: 0,
                        bottom: 0,
                        width: box.maxWidth - filled,
                        child: ColoredBox(
                          key: const ValueKey('absence-split-excused'),
                          color: exColor,
                        ),
                      ),
                    ],
                  ],
                );
              },
            );
          },
        ),
      ),
    );
  }
}

/// Полоса прогресса, которая плавно подрастает или сокращается.
class _AnimatedBar extends StatelessWidget {
  const _AnimatedBar({required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => MotionValue(
    target: value.clamp(0.0, 1.0).toDouble(),
    domain: MotionDomain.effects,
    builder: (context, v, _) => Bar(value: v, color: color),
  );
}

class _ReasonTile extends StatelessWidget {
  const _ReasonTile({
    required this.label,
    required this.hours,
    required this.tone,
  });
  final String label;
  final int hours;
  final Tone tone;
  @override
  Widget build(BuildContext context) => Container(
    padding: const JournalInsets.all(11),
    decoration: BoxDecoration(
      color: tone.bg,
      borderRadius: BorderRadius.circular(18),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '$hours ч',
          style: context.tt.headlineSmall?.copyWith(
            color: tone.fg,
            fontWeight: JournalType.heading,
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
        const SizedBox(height: 2),
        Text(label, style: context.tt.labelMedium?.copyWith(color: tone.fg)),
      ],
    ),
  );
}

Widget _absenceTile(
  BuildContext context,
  Absence a,
  AppStore store,
  int index,
  int count,
  Key key,
  bool fresh,
) {
  final tone = absenceTone(context, excused: a.excused);
  final cs = context.cs;
  final details = [
    if (a.lesson > 0) '${a.lesson}-я пара',
    if (a.note.isNotEmpty) a.note,
  ].join(' · ');
  final status = a.excused ? 'По уважительной' : 'Без уважительной';
  final accent = absenceAccent(context, excused: a.excused);
  double contrast(Color background) {
    final a = accent.computeLuminance() + .05;
    final b = background.computeLuminance() + .05;
    return math.max(a, b) / math.min(a, b);
  }

  final statusInk =
      contrast(journalGroupRow(cs)) >= 4.5 &&
          contrast(cs.surfaceContainerLow) >= 4.5
      ? accent
      : cs.onSurfaceVariant;
  final open = RecordDayScope.of(context);
  void edit() => showAbsenceSheet(context, edit: a);
  return SegmentCard(
    key: key,
    index: index,
    count: count,
    appear: false,
    dismissKey: ValueKey('a-${a.id}'),
    swipeRightIcon: a.excused
        ? Icons.event_busy_rounded
        : Icons.verified_rounded,
    onSwipeRight: () {
      final m = ScaffoldMessenger.of(context);
      final before = store.snapshotDay(a.date);
      store.saveAbsence(a.copyWith(excused: !a.excused));
      Haptics.selection();
      showUndo(
        m,
        a.excused ? 'Отмечено как неуважительная' : 'Отмечено как уважительная',
        () => store.restoreDay(a.date, before),
      );
    },
    onDelete: () {
      final m = ScaffoldMessenger.of(context);
      final before = store.snapshotDay(a.date);
      store.deleteAbsence(a.id);
      Haptics.medium();
      showUndo(m, 'Пропуск удалён', () => store.restoreDay(a.date, before));
    },
    onTap: open == null
        ? edit
        : () =>
              open(RecordDay(a.date, absence: a, group: store.settings.group)),
    child: Semantics(
      hint: open == null ? null : 'Открыть расписание на дату пропуска',
      child: Reveal(
        animate: fresh,
        child: RecordModeRow(
          child: Padding(
            padding: const JournalInsets.symmetric(
              vertical: 12,
              horizontal: 14,
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                CookieIcon(
                  size: 48,
                  bg: tone.bg,
                  glyph: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '${a.hours} ч',
                      style: context.tt.labelLarge?.copyWith(color: tone.fg),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        longDate(a.date),
                        style: context.tt.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        a.subject.isEmpty ? 'Без предмета' : a.subject,
                        style: context.tt.titleMedium?.copyWith(
                          fontWeight: JournalType.heading,
                        ),
                      ),
                      if (details.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          details,
                          style: context.tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                      const SizedBox(height: 4),
                      Text(
                        status,
                        style: context.tt.labelMedium?.copyWith(
                          color: statusInk,
                        ),
                      ),
                    ],
                  ),
                ),
                if (open != null)
                  IconButton(
                    tooltip: 'Изменить пропуск',
                    onPressed: edit,
                    icon: const Icon(Icons.edit_outlined),
                  ),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Подробности семестра: период, часы и переход к настройкам (там же кнопка «Завершить 1-й семестр»).
class _SemesterSheet extends StatelessWidget {
  const _SemesterSheet({required this.semester, required this.hours});
  final Semester semester;
  final int hours;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final left = kSemesterLimit - hours;
    final period = semester.upcoming
        ? 'Начнётся ${fullDate(semester.start)}'
        : '${fullDate(semester.start)} — ${semester.number == 1 && !StoreScope.of(context).settings.semesterSplits.containsKey('${semester.year}') ? 'до конца 1-го семестра' : fullDate(semester.end)}';
    final media = MediaQuery.of(context);
    final scale = media.textScaler.scale(16) / 16;
    final viewport =
        media.size.height - media.viewInsets.bottom - media.padding.vertical;
    final compact =
        media.size.width / scale < 250 || viewport < 360 + 64 * scale;

    void openSettings() {
      final nav = Navigator.of(context);
      nav.pop();
      nav.push(
        MaterialPageRoute<void>(builder: (_) => const AbsenceSettingsPage()),
      );
    }

    const settingsLabel = 'Настройки семестра';
    final settings = SizedBox(
      width: double.infinity,
      child: compact
          ? FilledButton.tonal(
              onPressed: openSettings,
              style: FilledButton.styleFrom(
                textStyle: context.tt.labelLarge,
                padding: const JournalInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
              ),
              child: const Text(settingsLabel, textAlign: TextAlign.center),
            )
          : FilledButton.tonalIcon(
              icon: const Icon(Icons.tune_rounded),
              label: const Text(settingsLabel),
              onPressed: openSettings,
            ),
    );

    return SheetScaffold(
      scrollHeader: compact,
      title: semester.title,
      subtitle: 'Учебный год ${semester.years}',
      leading: IconBox(icon: Icons.school_rounded, size: 52),
      footer: compact ? null : settings,
      children: [
        JournalGroup(
          key: const ValueKey('semester-details-group'),
          children: [
            _row(context, Icons.event_rounded, 'Период', period),
            _row(
              context,
              Icons.event_busy_rounded,
              'Без уважительной причины',
              '${hoursText(hours)} из $kSemesterLimit',
            ),
            _row(
              context,
              Icons.hourglass_bottom_rounded,
              'Осталось до лимита',
              left > 0
                  ? hoursText(left)
                  : 'лимит ${left == 0 ? 'достигнут' : 'превышен'}',
            ),
          ],
        ),
        Padding(
          padding: const JournalInsets.fromLTRB(4, 8, 4, 0),
          child: Text(
            'Считаются только пропуски без уважительной причины. Первый семестр идёт с 1 сентября, пока вы не завершите его '
            'в настройках; сразу после этого начинается второй — до 1 августа.',
            style: context.tt.bodySmall?.copyWith(
              color: cs.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        ),
        if (compact) ...[const SizedBox(height: 12), settings],
      ],
    );
  }

  Widget _row(BuildContext context, IconData icon, String title, String value) {
    final cs = context.cs;
    return Padding(
      padding: const JournalInsets.symmetric(horizontal: 12, vertical: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.secondaryContainer,
              borderRadius: BorderRadius.circular(JournalLayout.shapeM),
            ),
            child: Icon(icon, size: 22, color: cs.onSecondaryContainer),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: context.tt.labelLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                Text(
                  value,
                  style: context.tt.titleMedium?.copyWith(
                    fontWeight: JournalType.emphasis,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
