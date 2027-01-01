import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/bells.dart';
import '../../logic/schedule/schedule_service.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/calendar_picker.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart' show infoDialog;
import 'schedule_date_heading.dart';
import 'lesson_labels.dart';
import 'week_agenda_reveal.dart';

/// Расписание одного преподавателя, собранное из тех же строк, что и расписание
/// группы. Важно: группировка выполняется после загрузки страницы целиком, поэтому
/// в результат попадают все группы, а не только выбранная пользователем.
class TeacherSchedulePage extends StatefulWidget {
  const TeacherSchedulePage({super.key, this.now = journalNow});

  final DateTime Function() now;

  @override
  State<TeacherSchedulePage> createState() => _TeacherSchedulePageState();
}

class _TeacherLesson {
  const _TeacherLesson({
    required this.date,
    required this.group,
    required this.lesson,
    required this.entry,
  });
  final DateTime date;
  final String group;
  final int lesson;
  final LessonEntry entry;
}

class _TeacherSnapshot {
  const _TeacherSnapshot(this.lessons, this.checkedAt, this.published);
  final List<_TeacherLesson> lessons;
  final Duration checkedAt;
  final bool published;
}

class _TeacherSession {
  final clock = Stopwatch()..start();
  final days = <DateTime, _TeacherSnapshot>{};
  static const freshness = Duration(seconds: 30);

  void put(
    DateTime day,
    List<_TeacherLesson> lessons,
    int limit, {
    required bool published,
  }) {
    days.remove(day);
    days[day] = _TeacherSnapshot(lessons, clock.elapsed, published);
    if (days.length > limit) days.remove(days.keys.first);
  }
}

class _TeacherSchedulePageState extends State<TeacherSchedulePage>
    with WidgetsBindingObserver {
  DateTime get _today => studyDay(widget.now());
  late DateTime _displayDay;
  late DateTime _from = _displayDay;
  late DateTime _to = _from;
  bool _followsToday = true;
  Timer? _midnight;
  Timer? _paintTimer;
  String _teacher = '';
  bool _selectingTeacher = false;
  String _preferredTeacher = '';
  List<String> _teachers = const [];
  List<_TeacherLesson> _allLessons = const [];
  List<_TeacherLesson> _lessons = const [];
  static const _maxDays = 90;
  // Projected, bounded snapshots only; the raw page and HTTP request
  // coalescing remain the responsibility of ScheduleService.
  static final _sessions = Expando<_TeacherSession>();
  ScheduleService? _service;
  String? _error;
  bool _loading = false;
  bool _notPublished = false;
  int _completed = 0;
  int _total = 1;
  int _generation = 0;

  String _key(String value) => value.trim().toLowerCase().replaceAll('ё', 'е');

  @override
  void initState() {
    super.initState();
    _displayDay = _today;
    WidgetsBinding.instance.addObserver(this);
    _armClock();
  }

  @override
  void dispose() {
    _generation++;
    _paintTimer?.cancel();
    _midnight?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _armClock() {
    _midnight?.cancel();
    _midnight = Timer(untilStudyMidnight(widget.now()), _onClock);
  }

  void _onClock() {
    if (!mounted) return;
    final today = _today;
    if (!sameDay(_displayDay, today)) {
      _displayDay = today;
      if (_followsToday) {
        _choosePeriod(today, today, followsToday: true);
      } else {
        // Keep the explicit dates; only their relative label can change.
        setState(() {});
      }
    }
    _armClock();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _onClock();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final service = StoreScope.repoOf(context).service;
    if (!identical(service, _service)) {
      _service = service;
      _preferredTeacher = '';
      _load();
    }
  }

  Future<void> _load({bool force = false}) async {
    if (_loading && force) return;
    final service = _service!;
    final store = StoreScope.of(context);
    final length = dayDiff(_to, _from) + 1;
    if (length < 1 || length > _maxDays) return;
    final generation = ++_generation;
    _paintTimer?.cancel();
    bool active() => mounted && generation == _generation;
    final dates = [for (var i = 0; i < length; i++) addDays(_from, i)];
    final session = _sessions[service] ??= _TeacherSession();
    final now = session.clock.elapsed;
    final byDate = <DateTime, List<_TeacherLesson>>{};
    final pending = <DateTime>[];
    final unpublished = <DateTime>{};
    var automatic = _key(_teacher);
    for (final date in dates) {
      final cached = session.days[date];
      if (cached != null) {
        byDate[date] = cached.lessons;
        if (!cached.published) unpublished.add(date);
      }
      if (force ||
          cached == null ||
          now - cached.checkedAt >= _TeacherSession.freshness) {
        pending.add(date);
      }
    }
    final current = _today;
    if (pending.remove(current)) pending.insert(0, current);
    var completed = dates.length - pending.length;
    var failed = 0;
    var retained = 0;
    var cursor = 0;

    void publish({required bool loading}) {
      if (!active()) return;
      final rows = [for (final date in dates) ...?byDate[date]];
      final namesByKey = <String, String>{};
      final local = <String>{};
      final group = store.settings.group;
      for (final row in rows) {
        final name = row.entry.teacher.trim();
        final key = _key(name);
        namesByKey.putIfAbsent(key, () => name);
        if (row.group == group) local.add(key);
      }
      final names = namesByKey.keys.toList()
        ..sort((a, b) {
          if (local.contains(a) != local.contains(b))
            return local.contains(a) ? -1 : 1;
          return a.compareTo(b);
        });
      // A selected teacher belongs to the user, not to the result set:
      // a genuinely empty day must not silently switch to a different person.
      final preferred = namesByKey[_key(_preferredTeacher)];
      final selected =
          preferred ??
          (_preferredTeacher.isNotEmpty
              ? _preferredTeacher
              : names.isEmpty
              ? ''
              : namesByKey[automatic] ?? namesByKey[names.first]!);
      if (selected.isNotEmpty) automatic = _key(selected);
      setState(() {
        _allLessons = rows;
        _teachers = [
          if (names.isNotEmpty &&
              preferred == null &&
              _preferredTeacher.isNotEmpty)
            _preferredTeacher,
          for (final name in names) namesByKey[name]!,
        ];
        _teacher = selected;
        _lessons = _filterLessons(rows, selected, group);
        _loading = loading;
        _total = dates.length;
        _notPublished = unpublished.length == dates.length;
        _completed = completed;
        _error = loading || failed == 0
            ? null
            : retained > 0
            ? 'Не удалось подтвердить дни: $failed. Сохранены предыдущие данные за ${daysText(retained)}. Потяните вниз, чтобы повторить.'
            : 'Не удалось подтвердить дни: $failed. Потяните вниз, чтобы повторить.';
      });
    }

    publish(loading: pending.isNotEmpty);
    if (pending.isEmpty) return;

    Future<void> worker() async {
      while (active() && cursor < pending.length) {
        final date = pending[cursor++];
        if (force) service.invalidateDownload(date);
        FetchResult result;
        try {
          final request = service.download(date);
          if (sameDay(date, current)) service.prioritize(date);
          result = await request;
        } catch (_) {
          result = const FetchResult(FetchStatus.error);
        }
        if (!active()) return;
        final page = result.page;
        if (result.dateVerified &&
            result.status == FetchStatus.ok &&
            page != null) {
          final lessons = [
            for (final row in page.rows)
              if (row.entry.teacher.trim().isNotEmpty)
                _TeacherLesson(
                  date: date,
                  group: row.group,
                  lesson: row.lesson,
                  entry: row.entry,
                ),
          ];
          byDate[date] = lessons;
          unpublished.remove(date);
          session.put(date, lessons, _maxDays, published: true);
        } else if (result.dateVerified &&
            result.status == FetchStatus.notPublished) {
          // A confirmed removal must evict the earlier published entries.
          byDate[date] = const [];
          unpublished.add(date);
          session.put(date, const [], _maxDays, published: false);
        } else {
          failed++;
          if (byDate[date]?.isNotEmpty == true) retained++;
        }
        completed++;
        if (completed < dates.length) {
          if (_allLessons.isEmpty && byDate[date]?.isNotEmpty == true) {
            publish(loading: true);
          } else if (_paintTimer?.isActive != true) {
            // Batch closely spaced results instead of sorting a 90-day
            // projection and rebuilding the filter for every HTTP response.
            _paintTimer = Timer(
              const Duration(milliseconds: 100),
              () => publish(loading: true),
            );
          }
        }
      }
    }

    await Future.wait([worker(), if (pending.length > 1) worker()]);
    if (!active()) return;
    _paintTimer?.cancel();
    publish(loading: false);
  }

  void _choosePeriod(DateTime from, DateTime to, {required bool followsToday}) {
    _followsToday = followsToday;
    if (sameDay(from, _from) && sameDay(to, _to)) return;
    _from = dateOnly(from);
    _to = dateOnly(to);
    _load();
  }

  List<_TeacherLesson> _filterLessons(
    Iterable<_TeacherLesson> source,
    String teacher,
    String currentGroup,
  ) {
    if (teacher.isEmpty) return [];
    final filtered = source
        .where((x) => _key(x.entry.teacher) == _key(teacher))
        .toList();
    filtered.sort((a, b) {
      final date = a.date.compareTo(b.date);
      if (date != 0) return date;
      final lesson = a.lesson.compareTo(b.lesson);
      if (lesson != 0) return lesson;
      if ((a.group == currentGroup) != (b.group == currentGroup)) {
        return a.group == currentGroup ? -1 : 1;
      }
      return a.group.compareTo(b.group);
    });
    return filtered;
  }

  Future<void> _pickRange() async {
    final picked = await showRangePicker(
      context,
      initial: DateTimeRange(start: _from, end: _to),
      title: 'Период расписания',
      currentDay: () => _today,
    );
    if (!mounted || picked == null) return;
    final length = dayDiff(picked.end, picked.start) + 1;
    if (length > _maxDays) {
      await infoDialog(
        context,
        'Большой диапазон',
        'Можно проверить не более 90 дней за раз. Сократите период или проверьте его по частям.',
        problem: true,
      );
      return;
    }
    _choosePeriod(picked.start, picked.end, followsToday: false);
  }

  List<(String, DateTime, DateTime)> _relativePeriods(DateTime current) {
    final monday = addDays(current, 1 - current.weekday);
    return [
      ('Этот день', current, current),
      ('Эта неделя', monday, addDays(monday, 6)),
      ('Следующая неделя', addDays(monday, 7), addDays(monday, 13)),
    ];
  }

  void _periodMenu() {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    final choices = _relativePeriods(_today);
    int? selected;
    for (var i = 0; i < choices.length; i++) {
      if (sameDay(choices[i].$2, _from) && sameDay(choices[i].$3, _to))
        selected = i;
    }
    showSelectSheet<int>(
      context,
      title: 'Период',
      subtitle: 'Какие дни показывать',
      adaptiveChrome: ScheduleDateHeading.landscapeChromeOf(context),
      value: selected,
      options: [
        for (var i = 0; i < choices.length; i++) MenuOption(i, choices[i].$1),
        const MenuOption(3, 'Выбрать даты…', icon: Icons.date_range_rounded),
      ],
      onSelected: (index) {
        if (index == 3) {
          _pickRange();
        } else {
          // A sheet can stay open through Minsk midnight. Resolve relative
          // choices on tap; explicitly picked calendar dates remain fixed.
          final chosen = _relativePeriods(_today)[index];
          _choosePeriod(chosen.$2, chosen.$3, followsToday: index == 0);
        }
      },
    );
  }

  String get _periodLabel {
    final current = _today;
    final monday = addDays(current, 1 - current.weekday);
    final range = '${shortDate(_from)} – ${shortDate(_to)}';
    if (sameDay(_from, _to)) {
      return sameDay(_from, _today)
          ? 'Сегодня · ${shortDate(_from)}'
          : shortDate(_from);
    }
    if (sameDay(monday, _from) && sameDay(addDays(monday, 6), _to))
      return 'Эта неделя · $range';
    if (sameDay(addDays(monday, 7), _from) && sameDay(addDays(monday, 13), _to))
      return 'Следующая неделя · $range';
    return range;
  }

  Future<void> _pickTeacher() async {
    if (_selectingTeacher ||
        _teachers.isEmpty ||
        ModalRoute.of(context)?.isCurrent == false)
      return;
    setState(() => _selectingTeacher = true);
    try {
      await showSelectSheet<String>(
        context,
        title: 'Преподаватель',
        subtitle: 'Чьи занятия показывать',
        adaptiveChrome: ScheduleDateHeading.landscapeChromeOf(context),
        value: _teacher,
        options: [
          for (final name in _teachers)
            MenuOption(name, name, icon: Icons.person_outline_rounded),
        ],
        onSelected: (name) {
          if (!mounted || !_teachers.contains(name)) return;
          final currentGroup = StoreScope.of(context).settings.group;
          setState(() {
            _preferredTeacher = _teacher = name;
            _lessons = _filterLessons(_allLessons, name, currentGroup);
          });
        },
      );
    } finally {
      if (mounted) setState(() => _selectingTeacher = false);
    }
  }

  Map<DateTime, List<_TeacherLesson>> get _byDay {
    final result = <DateTime, List<_TeacherLesson>>{};
    for (final lesson in _lessons)
      result.putIfAbsent(lesson.date, () => []).add(lesson);
    final chronological = result.keys.toList()..sort();
    return {for (final date in chronological) date: result[date]!};
  }

  Widget _teacherPicker({required bool compact}) {
    final cs = context.cs;
    final pick = _teachers.isEmpty ? null : _pickTeacher;
    final caption = _loading
        ? 'Загрузка…'
        : _teacher.isEmpty
        ? 'Преподаватели'
        : _teacher;
    final title = Text(
      caption,
      style: (compact ? context.tt.titleMedium : context.tt.titleLarge)
          ?.copyWith(fontWeight: JournalType.heading),
      maxLines: compact ? 1 : null,
      overflow: compact ? TextOverflow.ellipsis : null,
    );
    final expressive = MotionPolicy.levelOf(context) == 0;
    final button = MotionValue(
      target: _selectingTeacher ? 1 : 0,
      speed: MotionSpeed.fast,
      child: title,
      builder: (context, phase, text) {
        final u = phase.clamp(0.0, 1.0);
        final flex = expressive ? 4 * u * (1 - u) : 0.0;
        final resting = compact ? 24.0 : 20.0;
        final shoulder = Radius.circular(resting - 9 * flex * flex);
        return FilledButton.tonal(
          key: const ValueKey('teacher-picker'),
          style: FilledButton.styleFrom(
            animationDuration: Duration.zero,
            minimumSize: Size(0, compact ? JournalLayout.touchTarget : 60),
            padding: JournalInsets.symmetric(
              horizontal: compact ? 12 : 16,
              vertical: compact ? 4 : 12,
            ),
            backgroundColor: cs.primaryContainer,
            foregroundColor: cs.onPrimaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadiusDirectional.only(
                topStart: Radius.circular(resting),
                bottomStart: Radius.circular(resting),
                topEnd: shoulder,
                bottomEnd: shoulder,
              ),
            ),
          ),
          onPressed: pick,
          child: Row(
            mainAxisSize: compact ? MainAxisSize.min : MainAxisSize.max,
            children: [
              if (!compact) ...[
                const Icon(Icons.person_outline_rounded, size: 24),
                const SizedBox(width: 12),
              ],
              Flexible(
                fit: compact ? FlexFit.loose : FlexFit.tight,
                child: text!,
              ),
              if (pick != null) ...[
                SizedBox(width: compact ? 4 : 12),
                ScheduleDisclosureTurn(
                  phase: phase,
                  child: const Icon(
                    Icons.keyboard_arrow_down_rounded,
                    size: 20,
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
    return pick == null
        ? button
        : Tooltip(message: 'Выбрать преподавателя', child: button);
  }

  String get _compactPeriodLabel {
    if (sameDay(_from, _to)) return shortDate(_from);
    if (_from.year == _to.year && _from.month == _to.month) {
      return [_from.day, shortDate(_to)].join('–');
    }
    String numeric(DateTime date) => [two(date.day), two(date.month)].join('.');
    return [numeric(_from), numeric(_to)].join('–');
  }

  Widget _landscapePeriod(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final onPressed = _periodMenu;
    const key = ValueKey('teacher-compact-period');
    if (width < 620 || scale > 1.15) {
      return IconButton(
        key: key,
        tooltip: 'Выбрать период · $_periodLabel',
        onPressed: onPressed,
        icon: const Icon(Icons.calendar_today_outlined),
      );
    }
    return Padding(
      padding: const JournalInsets.symmetric(horizontal: 4),
      child: Tooltip(
        message: 'Выбрать период · $_periodLabel',
        child: FilledButton.tonalIcon(
          key: key,
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, JournalLayout.touchTarget),
            padding: const JournalInsets.symmetric(horizontal: 12),
          ),
          onPressed: onPressed,
          icon: const Icon(Icons.calendar_today_outlined, size: 18),
          label: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 240),
            child: Text(
              _compactPeriodLabel,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final byDay = _byDay;
    final store = StoreScope.of(context);
    final cs = context.cs;
    final safe = MediaQuery.paddingOf(context);
    final compact = ScheduleDateHeading.landscapeChromeOf(context);
    final currentGroup = store.settings.group;
    return Scaffold(
      appBar: AppBar(
        toolbarHeight: compact ? JournalLayout.touchTarget : null,
        titleSpacing: compact ? 8 : null,
        title: compact
            ? _teacherPicker(compact: true)
            : Text('Расписание преподавателя', style: context.tt.labelLarge),
        actions: [
          if (compact) _landscapePeriod(context),
          IconButton(
            tooltip: 'Обновить',
            onPressed: _loading ? null : () => _load(force: true),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: ContentFrame(
        child: RefreshIndicator(
          onRefresh: () => _load(force: true),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              SliverPadding(
                padding: JournalInsets.fromLTRB(
                  16,
                  compact ? 0 : 8,
                  16,
                  (compact ? 12 : 24) + safe.bottom,
                ),
                sliver: SliverMainAxisGroup(
                  slivers: [
                    SliverList.list(
                      children: [
                        if (!compact) ...[
                          Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: _teacherPicker(compact: false),
                          ),
                          const SizedBox(height: 8),
                          Tooltip(
                            message: 'Выбрать период',
                            child: FilledButton.tonalIcon(
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 48),
                                padding: const JournalInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 8,
                                ),
                              ),
                              onPressed: _periodMenu,
                              icon: const Icon(
                                Icons.calendar_today_outlined,
                                size: 18,
                              ),
                              label: Text(
                                _periodLabel,
                                textAlign: TextAlign.center,
                              ),
                            ),
                          ),
                        ],
                        if (_loading && _total > 1) ...[
                          SizedBox(height: compact ? 8 : 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: Semantics(
                              // Expose the network fact immediately. Do not speak
                              // the spring's intermediate fractions as new data.
                              label: 'Проверено дней: $_completed из $_total',
                              value: '${(_completed * 100 / _total).round()}%',
                              child: ExcludeSemantics(
                                child: MotionValue(
                                  key: ValueKey(_generation),
                                  target: _completed / _total,
                                  speed: MotionSpeed.fast,
                                  domain: MotionDomain.effects,
                                  builder: (context, fraction, _) =>
                                      LinearProgressIndicator(
                                        value: fraction.clamp(0.0, 1.0),
                                        minHeight: 4,
                                      ),
                                ),
                              ),
                            ),
                          ),
                        ],
                        if (_error != null)
                          Padding(
                            padding: const JournalInsets.only(top: 12),
                            child: Material(
                              color: cs.errorContainer,
                              borderRadius: BorderRadius.circular(
                                JournalLayout.tileRadius,
                              ),
                              child: Padding(
                                padding: const JournalInsets.all(16),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      Icons.cloud_off_rounded,
                                      color: cs.onErrorContainer,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Text(
                                        _error!,
                                        style: context.tt.bodyMedium?.copyWith(
                                          color: cs.onErrorContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        if (!_loading &&
                            (_teacher.isEmpty || _notPublished) &&
                            _error == null)
                          Padding(
                            padding: const JournalInsets.only(top: 48),
                            child: EmptyState(
                              icon: _notPublished
                                  ? Icons.event_note_rounded
                                  : Icons.person_search_rounded,
                              title: _notPublished
                                  ? 'Расписание не опубликовано'
                                  : 'Преподаватели не найдены',
                              message: _notPublished
                                  ? 'За выбранный период расписания пока нет. Выберите другие даты или проверьте позже.'
                                  : 'В опубликованном расписании нет занятий с именами преподавателей. Выберите другой период.',
                            ),
                          ),
                        if (!_loading &&
                            _error == null &&
                            _teacher.isNotEmpty &&
                            !_notPublished &&
                            byDay.isEmpty)
                          const Padding(
                            padding: JournalInsets.only(top: 56),
                            child: EmptyState(
                              icon: Icons.event_busy_rounded,
                              title: 'Пар не найдено',
                              message: 'В выбранном диапазоне у этого преподавателя нет опубликованных занятий.',
                            ),
                          ),
                      ],
                    ),
                    for (final entry in byDay.entries)
                      JournalSliverGroup(
                        key: ValueKey('teacher-day-${ymd(entry.key)}'),
                        margin: JournalInsets.only(top: compact ? 12 : 20),
                        sliver: SliverList.builder(
                          itemCount: 1 + entry.value.length,
                          itemBuilder: (context, index) {
                            if (index == 0) {
                              return JournalGroupHeading(
                                child: SectionHeader(
                                  longDate(entry.key),
                                  top: 0,
                                  trailing: pairsText(
                                    entry.value
                                        .map((row) => row.lesson)
                                        .toSet()
                                        .length,
                                  ),
                                ),
                              );
                            }
                            final i = index - 1;
                            return JournalGroupRow(
                              key: ValueKey((entry.key, i)),
                              first: i == 0,
                              last: index == entry.value.length,
                              child: Padding(
                                padding: JournalInsets.symmetric(
                                  horizontal: 16,
                                  vertical: compact ? 10 : 14,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    _TeacherBadge(entry.value[i].lesson),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          if (store.bellFor(
                                                entry.key,
                                                entry.value[i].lesson,
                                              )
                                              case final bell?
                                              when entry.value[i].group ==
                                                  currentGroup)
                                            Text(
                                              shortRange(bell.start, bell.end),
                                              style: context.tt.labelMedium
                                                  ?.copyWith(
                                                    color: cs.onSurfaceVariant,
                                                  ),
                                            ),
                                          Text(
                                            entry.value[i].entry.subject,
                                            style: context.tt.titleLarge
                                                ?.copyWith(
                                                  fontWeight:
                                                      JournalType.heading,
                                                ),
                                          ),
                                          Text(
                                            [
                                              if (entry
                                                  .value[i]
                                                  .entry
                                                  .room
                                                  .isNotEmpty)
                                                lessonRoomLabel(
                                                  entry.value[i].entry.room,
                                                ),
                                              'гр. ${entry.value[i].group}',
                                            ].join(' · '),
                                            style: context.tt.bodyMedium
                                                ?.copyWith(
                                                  color: cs.onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TeacherBadge extends StatelessWidget {
  const _TeacherBadge(this.lesson);
  final int lesson;

  @override
  Widget build(BuildContext context) => Container(
    width: 44,
    height: 44,
    alignment: Alignment.center,
    decoration: ShapeDecoration(
      color: context.cs.surfaceContainer,
      shape: expressiveShape(JournalShape.cookie),
    ),
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        '$lesson',
        semanticsLabel: '$lesson-я пара',
        style: context.tt.titleMedium,
      ),
    ),
  );
}
