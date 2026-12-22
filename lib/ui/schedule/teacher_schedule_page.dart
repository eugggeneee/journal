import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/bells.dart';
import '../../logic/schedule/schedule_service.dart';
import '../app/scope.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/calendar_picker.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart' show infoDialog;
import 'schedule_date_heading.dart';

/// Расписание одного преподавателя, собранное из тех же строк, что и расписание
/// группы. Важно: группировка выполняется после загрузки страницы целиком, поэтому
/// в результат попадают все группы, а не только выбранная пользователем.
class TeacherSchedulePage extends StatefulWidget {
  const TeacherSchedulePage({super.key});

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

class _TeacherSchedulePageState extends State<TeacherSchedulePage> {
  late DateTime _from = addDays(studyDay(), 1 - studyDay().weekday);
  late DateTime _to = addDays(_from, 6);
  String _teacher = '';
  List<String> _teachers = const [];
  // Полный снимок загруженных пар. Каждый выбор преподавателя фильтруется
  // только из него, поэтому последовательность A → B → A восстанавливается.
  List<_TeacherLesson> _allLessons = const [];
  List<_TeacherLesson> _lessons = const [];
  static const _maxDays = 90;
  // Снимки живут не дольше репозитория текущей сессии.
  static final _session = Expando<Map<DateTime, List<_TeacherLesson>>>();
  List<DateTime> _loadedDates = const [];
  final _byLoadedDay = <DateTime, List<_TeacherLesson>>{};
  String? _error;
  bool _loading = false;
  int _generation = 0;

  String _key(String value) => value.trim().toLowerCase().replaceAll('ё', 'е');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedDates.isEmpty && !_loading) _load();
  }

  Future<void> _load({bool force = false}) async {
    if (_loading && force) return;
    final service = StoreScope.repoOf(context).service;
    final store = StoreScope.of(context);
    final length = dayDiff(_to, _from) + 1;
    if (length < 1 || length > _maxDays) return;
    final generation = ++_generation;
    final dates = [for (var i = 0; i < length; i++) addDays(_from, i)];
    final samePeriod =
        _loadedDates.length == dates.length &&
        _loadedDates.firstOrNull == dates.first;
    final saved = _session[service] ??= {};
    final previous = samePeriod
        ? Map<DateTime, List<_TeacherLesson>>.of(_byLoadedDay)
        : <DateTime, List<_TeacherLesson>>{
            for (final d in dates)
              if (saved.containsKey(d)) d: saved[d]!,
          };
    setState(() {
      _loading = true;
      _error = null;
      if (!samePeriod) {
        _allLessons = const [];
        _lessons = const [];
        _byLoadedDay.clear();
      }
      _loadedDates = dates;
    });

    final current = studyDay();
    final work = <DateTime>[
      if (dates.contains(current)) current,
      for (final date in dates)
        if (!sameDay(date, current)) date,
    ];
    final next = <DateTime, List<_TeacherLesson>>{};
    var failed = 0;
    var retained = 0;
    var cursor = 0;

    void preview(DateTime date) {
      if (!sameDay(date, current) || next[date]?.isNotEmpty != true) return;
      final visible = next[date]!;
      final names = visible.map((e) => e.entry.teacher.trim()).toSet().toList()
        ..sort();
      setState(() {
        _teachers = names;
        if (_teacher.isEmpty) _teacher = names.first;
        _allLessons = visible;
        _lessons = _filterLessons(visible, _teacher, store.settings.group);
      });
    }

    Future<void> downloadWorker() async {
      while (mounted && generation == _generation && cursor < work.length) {
        final date = work[cursor++];
        if (force) service.invalidateDownload(date);
        final FetchResult result;
        try {
          result = await service.download(date);
        } catch (_) {
          if (!mounted || generation != _generation) return;
          failed++;
          if (previous[date] case final old? when old.isNotEmpty) {
            next[date] = old;
            retained++;
            preview(date);
          }
          continue;
        }
        if (!mounted || generation != _generation) return;
        if (result.status == FetchStatus.offline ||
            result.status == FetchStatus.error ||
            !result.dateVerified) {
          failed++;
          if (previous[date] case final old? when old.isNotEmpty) {
            next[date] = old;
            retained++;
            preview(date);
          }
          continue;
        }
        final page = result.page;
        if (result.status != FetchStatus.ok || page == null) continue;
        // Project lessons now; do not retain full downloaded/parsed responses.
        next[date] = [
          for (final row in page.rows)
            if (row.entry.teacher.trim().isNotEmpty)
              _TeacherLesson(
                date: date,
                group: row.group,
                lesson: row.lesson,
                entry: row.entry,
              ),
        ];
        saved.remove(date);
        saved[date] = next[date]!;
        if (saved.length > _maxDays) saved.remove(saved.keys.first);
        preview(date);
      }
    }

    await Future.wait([downloadWorker(), downloadWorker()]);
    if (!mounted || generation != _generation) return;
    final all = [for (final date in dates) ...?next[date]];
    final teachers = <String, Set<String>>{};
    for (final lesson in all) {
      teachers
          .putIfAbsent(lesson.entry.teacher.trim(), () => <String>{})
          .add(lesson.group);
    }

    final currentGroup = store.settings.group;
    final names = teachers.keys.toList()
      ..sort((a, b) {
        final ag = teachers[a]!.contains(currentGroup);
        final bg = teachers[b]!.contains(currentGroup);
        if (ag != bg) return ag ? -1 : 1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    final selected = names.contains(_teacher)
        ? _teacher
        : (names.isEmpty ? '' : names.first);
    final filtered = _filterLessons(all, selected, currentGroup);
    if (!mounted || generation != _generation) return;
    setState(() {
      _teachers = names;
      _teacher = selected;
      _allLessons = all;
      _byLoadedDay
        ..clear()
        ..addAll(next);
      _lessons = filtered;
      _loading = false;
      _error = failed == 0
          ? null
          : retained > 0
          ? 'Не удалось подтвердить дни: $failed. Сохранены предыдущие данные за $retained дн. Потяните вниз, чтобы повторить.'
          : 'Не удалось подтвердить дни: $failed. Потяните вниз, чтобы повторить.';
    });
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
      final groupA = a.group == currentGroup ? 0 : 1;
      final groupB = b.group == currentGroup ? 0 : 1;
      final group = groupA.compareTo(groupB);
      if (group != 0) return group;
      final date = a.date.compareTo(b.date);
      if (date != 0) return date;
      final lesson = a.lesson.compareTo(b.lesson);
      if (lesson != 0) return lesson;
      return a.group.compareTo(b.group);
    });
    return filtered;
  }

  Future<void> _pickRange() async {
    final picked = await showRangePicker(
      context,
      initial: DateTimeRange(start: _from, end: _to),
      title: 'Период расписания',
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
    setState(() {
      _from = dateOnly(picked.start);
      _to = dateOnly(picked.end);
      _teacher = '';
      _loadedDates = const [];
    });
    _load();
  }

  void _periodMenu() {
    final current = studyDay();
    final monday = addDays(current, 1 - current.weekday);
    final choices = <(String, DateTime, DateTime)>[
      ('Этот день', current, current),
      ('Эта неделя', monday, addDays(monday, 6)),
      ('Следующая неделя', addDays(monday, 7), addDays(monday, 13)),
    ];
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
          setState(() {
            _from = choices[index].$2;
            _to = choices[index].$3;
            _loadedDates = const [];
          });
          _load();
        }
      },
    );
  }

  String get _periodLabel {
    final current = studyDay();
    final monday = addDays(current, 1 - current.weekday);
    final range = '${shortDate(_from)} – ${shortDate(_to)}';
    if (sameDay(_from, _to)) return shortDate(_from);
    if (sameDay(monday, _from) && sameDay(addDays(monday, 6), _to))
      return 'Эта неделя · $range';
    if (sameDay(addDays(monday, 7), _from) && sameDay(addDays(monday, 13), _to))
      return 'Следующая неделя · $range';
    return range;
  }

  void _pickTeacher() {
    showSelectSheet<String>(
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
        final currentGroup = StoreScope.of(context).settings.group;
        setState(() {
          _teacher = name;
          _lessons = _filterLessons(_allLessons, name, currentGroup);
        });
      },
    );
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
    final pick = _loading || _teachers.isEmpty ? null : _pickTeacher;
    final name = Text(
      _teacher.isEmpty ? 'Выбрать преподавателя' : _teacher,
      style: compact
          ? context.tt.titleMedium?.copyWith(fontWeight: JournalType.heading)
          : context.tt.headlineLarge,
      maxLines: compact ? 1 : null,
      overflow: TextOverflow.ellipsis,
    );
    final button = FilledButton.tonal(
      key: const ValueKey('teacher-picker'),
      style: FilledButton.styleFrom(
        minimumSize: const Size(0, JournalLayout.touchTarget),
        backgroundColor: const Color(0x00000000),
        foregroundColor: cs.onSurface,
        padding: JournalInsets.zero,
      ),
      onPressed: pick,
      child: compact
          ? Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(child: name),
                if (pick != null) ...[
                  const SizedBox(width: 4),
                  const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
                ],
              ],
            )
          : name,
    );
    return compact
        ? Tooltip(message: 'Выбрать преподавателя', child: button)
        : button;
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
    final onPressed = _loading ? null : _periodMenu;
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
                              onPressed: _loading ? null : _periodMenu,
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
                        if (_loading) ...[
                          SizedBox(height: compact ? 8 : 20),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: const LinearProgressIndicator(minHeight: 6),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Проверяем дни и группы…',
                            style: context.tt.bodySmall?.copyWith(
                              color: cs.onSurfaceVariant,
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
                        if (!_loading && _teacher.isEmpty)
                          const Padding(
                            padding: JournalInsets.only(top: 56),
                            child: EmptyState(
                              icon: Icons.person_search_rounded,
                              title: 'Выберите преподавателя',
                              message: 'После загрузки дней здесь будут доступны все преподаватели из таблицы расписания.',
                            ),
                          ),
                        if (!_loading && _teacher.isNotEmpty && byDay.isEmpty)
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
                                  trailing: pairsText(entry.value.length),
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
                                                'ауд. ${entry.value[i].entry.room}',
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
    child: Text('$lesson', style: context.tt.titleMedium),
  );
}
