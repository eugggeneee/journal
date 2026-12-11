import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../../logic/stats.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/expressive.dart';
import '../kit/components/feedback.dart';
import '../kit/components/overview.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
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
    final empty = store.absences.isEmpty;
    final stats = AbsenceStats.of(store.absences);
    final now = journalNow();
    final semester = store.semesterOn(now);
    final monthHours = monthUnexcusedHours(store.absences, now);
    final semesterHours = semesterUnexcusedHours(store.absences, semester);
    _fresh.sync(store.absences.map((a) => a.id));
    _freshSubjects.sync(stats.bySubjectHours.keys);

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
      onChanged: (m) => setState(() => _mode = m),
    );

    return LargePage(
      title: 'Пропуски',
      actions: const [SettingsButton(), SizedBox(width: 4)],
      subtitle: empty
          ? 'Посещаемость'
          : '${hoursText(stats.totalHours)} пропущено',
      bottomGap: empty ? 0 : null,
      slivers: empty
          ? [
              SliverFillRemaining(
                hasScrollBody: false,
                child: ExpressiveState(
                  startAligned: true,
                  highlighted: true,
                  icon: Icons.verified_user_outlined,
                  eyebrow: 'Запас часов не тронут',
                  title: 'Пропусков нет',
                  message: 'Так держать! Если пропустите пару — отметьте её, и здесь появится статистика.',
                  action: FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Пропуск'),
                    onPressed: () => showAbsenceSheet(context),
                  ),
                ),
              ),
              Inset(
                children: [
                  TextButton.icon(
                    onPressed: () =>
                        _openSemester(context, semester, semesterHours),
                    icon: const Icon(Icons.school_outlined),
                    label: const Text('Подробнее о семестре'),
                  ),
                ],
              ),
            ]
          : [
              Inset(children: [switcher, const SizedBox(height: 8)]),
              if (_mode == 0) ...[
                Inset(
                  children: [
                    LimitCounters(
                      monthHours: monthHours,
                      semesterHours: semesterHours,
                      semester: semester,
                      onSemesterTap: () =>
                          _openSemester(context, semester, semesterHours),
                    ),
                    const SizedBox(height: 8),
                    LimitBanners(
                      monthHours: monthHours,
                      semesterHours: semesterHours,
                      semester: semester,
                    ),
                    AbsencesHero(stats: stats),
                    const SizedBox(height: 4),
                    AbsenceHeatmap(
                      store: store,
                      initialMonth: _calendarMonth,
                      onMonthChanged: (month) => _calendarMonth = month,
                    ),
                  ],
                ),
                ..._subjects(context, stats),
              ] else
                ..._journal(context, store),
            ],
    );
  }

  List<Widget> _journal(BuildContext context, AppStore store) {
    final sorted =
        store.absences
            .where(
              (a) => _filter == 0 || (_filter == 1 ? !a.excused : a.excused),
            )
            .toList()
          ..sort((a, b) {
            final c = b.date.compareTo(a.date);
            return c != 0 ? c : a.lesson.compareTo(b.lesson);
          });
    return [
      SliverFilterRow(
        label: const [
          'Все пропуски',
          'Без уважительной',
          'По уважительной',
        ][_filter],
        active: _filter != 0,
        onClear: () => setState(() => _filter = 0),
        onTap: () => showSelectSheet<int>(
          context,
          title: 'Показать пропуски',
          value: _filter,
          options: const [
            MenuOption(0, 'Все пропуски', icon: Icons.apps_rounded),
            MenuOption(1, 'Без уважительной', icon: Icons.event_busy_rounded),
            MenuOption(2, 'По уважительной', icon: Icons.verified_rounded),
          ],
          onSelected: (v) => setState(() => _filter = v),
        ),
      ),
      if (sorted.isEmpty)
        const FadeInSlivers(
          key: ValueKey('absence-filter-empty'),
          slivers: [SliverNote('Нет пропусков с таким фильтром')],
        ),
      if (sorted.isNotEmpty)
        Inset(
          top: 16,
          children: [
            for (var i = 0; i < sorted.length; i++)
              Reveal(
                key: ValueKey('ab-${sorted[i].id}'),
                animate: _fresh.isFresh(sorted[i].id),
                child: _AbsenceTile(
                  absence: sorted[i],
                  store: store,
                  index: i,
                  count: sorted.length,
                ),
              ),
          ],
        ),
    ];
  }

  List<Widget> _subjects(BuildContext context, AbsenceStats stats) {
    final entries = stats.bySubjectHours.entries.toList()
      ..sort((a, b) {
        final c = b.value.compareTo(a.value);
        return c != 0 ? c : a.key.compareTo(b.key);
      });
    final maxV = entries.isEmpty ? 1 : entries.first.value;
    return [
      Inset(
        top: 8,
        children: [
          SectionHeader(
            'Часы по предметам',
            trailing: subjectsText(entries.length),
          ),
          for (var i = 0; i < entries.length; i++)
            Reveal(
              key: ValueKey('subj-${entries[i].key}'),
              animate: _freshSubjects.isFresh(entries[i].key),
              child: _SubjectCard(
                name: entries[i].key.isEmpty ? 'Без предмета' : entries[i].key,
                hours: entries[i].value,
                records: stats.bySubjectCount[entries[i].key] ?? 0,
                last: stats.lastBySubject[entries[i].key],
                share: entries[i].value / maxV,
                index: i,
                count: entries.length,
              ),
            ),
        ],
      ),
    ];
  }
}

/// Карточка предмета в обзоре пропусков: устроена так же, как карточка предмета в отметках.
class _SubjectCard extends StatelessWidget {
  const _SubjectCard({
    required this.name,
    required this.hours,
    required this.records,
    required this.last,
    required this.share,
    required this.index,
    required this.count,
  });
  final String name;
  final int hours;
  final int records;
  final DateTime? last;
  final double share;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final date = last;
    return OverviewCard(
      index: index,
      count: count,
      title: name,
      subtitle: date == null
          ? absencesText(records)
          : '${absencesText(records)} · последний ${shortDate(date)}',
      bottom: _AnimatedBar(value: share, color: context.cs.onSurfaceVariant),
      trailing: ValuePill(
        tone: neutralTone(context),
        child: AnimatedNumber(
          value: hours.toDouble(),
          format: (v) => '${v.round()} ч',
        ),
      ),
    );
  }
}

/// Итоговая карточка пропусков: всего часов и доля уважительных. Цвета — из палитры Material Design.
class AbsencesHero extends StatelessWidget {
  const AbsencesHero({super.key, required this.stats});
  final AbsenceStats stats;

  @override
  Widget build(BuildContext context) {
    final tone = Tone(context.cs.surfaceContainerLow, context.cs.onSurface);
    final fg = tone.fg;
    final unex = stats.unexcusedHours;
    final ex = stats.excusedHours;
    final pairsValue = stats.totalHours / 2;
    final pairs = stats.totalHours.isEven
        ? '≈ ${pairsText(pairsValue.round())}'
        : '≈ ${pairsValue.toStringAsFixed(1).replaceAll('.', ',')} пары';
    final unexColor = absenceAccent(context, excused: false);
    final exColor = absenceAccent(context, excused: true);
    return HeroCard(
      tone: tone,
      expressive: false,
      padding: const JournalInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'По причинам',
            style: context.tt.titleMedium?.copyWith(
              color: fg,
              fontWeight: JournalType.emphasis,
            ),
          ),
          Text(
            '${hoursText(stats.totalHours)} за всё время · $pairs',
            style: context.tt.bodyMedium?.copyWith(color: fg),
          ),
          const SizedBox(height: 8),
          _SplitBar(
            unexcused: unex,
            excused: ex,
            unexColor: unexColor,
            exColor: exColor,
            gapColor: tone.bg,
            emptyColor: fg.withValues(alpha: 0.2),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 16,
            runSpacing: 4,
            children: [
              _Legend(
                color: unexColor,
                label: 'Без уважительной',
                hours: unex,
                fg: fg,
              ),
              _Legend(
                color: exColor,
                label: 'По уважительной',
                hours: ex,
                fg: fg,
              ),
            ],
          ),
        ],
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
            return TweenAnimationBuilder<double>(
              tween: Tween<double>(end: share),
              duration: context.motion(Motion.long),
              curve: Motion.standard,
              builder: (context, v, _) {
                final inner = v > 0.001 && v < 0.999;
                return Stack(
                  children: [
                    Positioned.fill(
                      child: ColoredBox(
                        color: total == 0 ? emptyColor : exColor,
                      ),
                    ),
                    Positioned(
                      left: 0,
                      top: 0,
                      bottom: 0,
                      width: box.maxWidth * v,
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: unexColor,
                          border: Border(
                            right: BorderSide(
                              color: gapColor,
                              width: inner ? 3 : 0,
                            ),
                          ),
                        ),
                      ),
                    ),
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
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween<double>(end: value.clamp(0.0, 1.0).toDouble()),
    duration: context.motion(Motion.long),
    curve: Motion.effects,
    builder: (context, v, _) => Bar(value: v, color: color),
  );
}

class _Legend extends StatelessWidget {
  const _Legend({
    required this.color,
    required this.label,
    required this.hours,
    required this.fg,
  });
  final Color color;
  final String label;
  final int hours;
  final Color fg;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          '$hours ч · $label',
          style: context.tt.labelMedium?.copyWith(color: fg),
        ),
      ),
    ],
  );
}

class _AbsenceTile extends StatelessWidget {
  const _AbsenceTile({
    required this.absence,
    required this.store,
    required this.index,
    required this.count,
  });
  final Absence absence;
  final AppStore store;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final a = absence;
    final tone = absenceTone(context, excused: a.excused);
    final cs = context.cs;
    final description = [
      a.subject.isEmpty ? 'Без предмета' : a.subject,
      if (a.lesson > 0) '${a.lesson} пара',
      if (a.note.isNotEmpty) a.note,
    ].join(' · ');
    final status = a.excused ? 'По уважительной' : 'Без уважительной';
    return SegmentCard(
      index: index,
      count: count,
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
          a.excused
              ? 'Отмечено как неуважительная'
              : 'Отмечено как уважительная',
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
      onTap: () => showAbsenceSheet(context, edit: a),
      child: Padding(
        padding: const JournalInsets.symmetric(vertical: 12, horizontal: 16),
        child: Row(
          children: [
            CookieIcon(
              size: 52,
              bg: tone.bg,
              glyph: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  '${a.hours} ч',
                  style: context.tt.labelLarge?.copyWith(color: tone.fg),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(longDate(a.date), style: context.tt.titleLarge),
                  Text(
                    description,
                    style: context.tt.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    status,
                    style: context.tt.labelMedium?.copyWith(
                      color: a.excused
                          ? absenceAccent(context, excused: true)
                          : cs.error,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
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
    return SheetScaffold(
      title: semester.title,
      subtitle: 'Учебный год ${semester.years}',
      leading: IconBox(icon: Icons.school_rounded, size: 52),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.tonalIcon(
          icon: const Icon(Icons.tune_rounded),
          label: const Text('Настройки семестра'),
          onPressed: () {
            final nav = Navigator.of(context);
            nav.pop();
            nav.push(
              MaterialPageRoute<void>(
                builder: (_) => const AbsenceSettingsPage(),
              ),
            );
          },
        ),
      ),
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
      ],
    );
  }

  Widget _row(BuildContext context, IconData icon, String title, String value) {
    final cs = context.cs;
    return Padding(
      padding: const JournalInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: cs.secondaryContainer,
              borderRadius: BorderRadius.circular(14),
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
