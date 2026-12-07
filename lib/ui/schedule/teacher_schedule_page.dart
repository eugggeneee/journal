import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/schedule/schedule_service.dart';
import '../app/scope.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/calendar_picker.dart';
import '../kit/sheets/select_sheet.dart';

/// Расписание одного преподавателя, собранное из тех же строк, что и расписание
/// группы. Важно: группировка выполняется после загрузки страницы целиком, поэтому
/// в результат попадают все группы, а не только выбранная пользователем.
class TeacherSchedulePage extends StatefulWidget {
  const TeacherSchedulePage({super.key});

  @override
  State<TeacherSchedulePage> createState() => _TeacherSchedulePageState();
}

class _TeacherLesson {
  const _TeacherLesson({required this.date, required this.group, required this.lesson, required this.entry});
  final DateTime date;
  final String group;
  final int lesson;
  final LessonEntry entry;
}

class _TeacherSchedulePageState extends State<TeacherSchedulePage> {
  late DateTime _from = today();
  late DateTime _to = addDays(_from, 6);
  String _teacher = '';
  List<String> _teachers = const [];
  // Полный снимок загруженных пар. Каждый выбор преподавателя фильтруется
  // только из него, поэтому последовательность A → B → A восстанавливается.
  List<_TeacherLesson> _allLessons = const [];
  List<_TeacherLesson> _lessons = const [];
  List<DateTime> _loadedDates = const [];
  String? _error;
  bool _loading = false;
  int _generation = 0;

  String _key(String value) => value.trim().toLowerCase().replaceAll('ё', 'е');

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loadedDates.isEmpty && !_loading) _load();
  }

  Future<void> _load() async {
    final service = StoreScope.repoOf(context).service;
    final store = StoreScope.of(context);
    final generation = ++_generation;
    final dates = <DateTime>[];
    for (var d = dateOnly(_from); !d.isAfter(_to); d = addDays(d, 1)) {
      dates.add(d);
    }
    setState(() {
      _loading = true;
      _error = null;
      _allLessons = const [];
      _lessons = const [];
      _loadedDates = dates;
    });

    final teachers = <String, Set<String>>{};
    final all = <_TeacherLesson>[];
    var failed = 0;
    for (final date in dates) {
      final result = await service.download(date);
      if (!mounted || generation != _generation) return;
      if (result.status != FetchStatus.ok || result.page == null) {
        if (result.status == FetchStatus.offline || result.status == FetchStatus.error) failed++;
        continue;
      }
      for (final row in result.page!.rows) {
        final teacher = row.entry.teacher.trim();
        if (teacher.isEmpty) continue;
        teachers.putIfAbsent(teacher, () => <String>{}).add(row.group);
        all.add(_TeacherLesson(date: date, group: row.group, lesson: row.lesson, entry: row.entry));
      }
    }

    final currentGroup = store.settings.group;
    final names = teachers.keys.toList()
      ..sort((a, b) {
        final ag = teachers[a]!.contains(currentGroup);
        final bg = teachers[b]!.contains(currentGroup);
        if (ag != bg) return ag ? -1 : 1;
        return a.toLowerCase().compareTo(b.toLowerCase());
      });
    final selected = names.contains(_teacher) ? _teacher : (names.isEmpty ? '' : names.first);
    final filtered = _filterLessons(all, selected, currentGroup);
    if (!mounted || generation != _generation) return;
    setState(() {
      _teachers = names;
      _teacher = selected;
      _allLessons = all;
      _lessons = filtered;
      _loading = false;
      _error = failed > 0 ? 'Часть дней не загрузилась ($failed). Потяните вниз, чтобы повторить.' : null;
    });
  }

  List<_TeacherLesson> _filterLessons(
    Iterable<_TeacherLesson> source,
    String teacher,
    String currentGroup,
  ) {
    if (teacher.isEmpty) return [];
    final filtered = source.where((x) => _key(x.entry.teacher) == _key(teacher)).toList();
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
    final length = picked.end.difference(picked.start).inDays + 1;
    if (length > 90) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Большой диапазон'),
          content: Text('Будет проверено $length дней. Загрузка может занять время и использует сайт колледжа. Продолжить?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Отмена')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Продолжить')),
          ],
        ),
      );
      if (proceed != true || !mounted) return;
    }
    setState(() {
      _from = dateOnly(picked.start);
      _to = dateOnly(picked.end);
      _teacher = '';
      _loadedDates = const [];
    });
    _load();
  }

  void _pickTeacher() {
    showSelectSheet<String>(
      context,
      title: 'Преподаватель',
      subtitle: 'ФИО берётся из таблицы расписания',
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
    for (final lesson in _lessons) result.putIfAbsent(lesson.date, () => []).add(lesson);
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final byDay = _byDay;
    final store = StoreScope.of(context);
    final cs = context.cs;
    final safeBottom = MediaQuery.paddingOf(context).bottom;
    final currentGroup = store.settings.group;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Расписание преподавателя'),
        actions: [
          IconButton(tooltip: 'Обновить', onPressed: _loading ? null : _load, icon: const Icon(Icons.refresh_rounded)),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: JournalInsets.fromLTRB(16, 8, 16, 24 + safeBottom),
          children: [
            Row(children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _loading ? null : _pickTeacher,
                  icon: const Icon(Icons.person_search_rounded),
                  label: Text(_teacher.isEmpty ? 'Выбрать преподавателя' : _teacher, overflow: TextOverflow.ellipsis),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: 'Выбрать период',
                style: IconButton.styleFrom(minimumSize: const Size(56, 56)),
                onPressed: _loading ? null : _pickRange,
                icon: const Icon(Icons.date_range_rounded),
              ),
            ]),
            const SizedBox(height: 12),
            Wrap(spacing: 8, runSpacing: 8, children: [
              Pill('${shortDate(_from)} – ${shortDate(_to)}', tone: secondaryTone(cs)),
              Pill('$currentGroup первой', tone: tertiaryTone(cs)),
            ]),
            if (_loading) ...[
              const SizedBox(height: 20),
              ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: const LinearProgressIndicator(minHeight: 6),
              ),
              const SizedBox(height: 8),
              Text('Проверяем дни и группы…', style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ],
            if (_error != null)
              Padding(
                padding: const JournalInsets.only(top: 12),
                child: Material(
                  color: cs.errorContainer,
                  borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
                  child: Padding(
                    padding: const JournalInsets.all(16),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.cloud_off_rounded, color: cs.onErrorContainer),
                        const SizedBox(width: 12),
                        Expanded(child: Text(_error!, style: context.tt.bodyMedium?.copyWith(color: cs.onErrorContainer))),
                      ],
                    ),
                  ),
                ),
              ),
            if (!_loading && _teacher.isEmpty)
              const Padding(
                padding: JournalInsets.only(top: 56),
                child: EmptyState(icon: Icons.person_search_rounded, title: 'Выберите преподавателя', message: 'После загрузки дней здесь будут доступны все преподаватели из таблицы расписания.'),
              ),
            if (!_loading && _teacher.isNotEmpty && byDay.isEmpty)
              const Padding(
                padding: JournalInsets.only(top: 56),
                child: EmptyState(icon: Icons.event_busy_rounded, title: 'Пар не найдено', message: 'В выбранном диапазоне у этого преподавателя нет опубликованных занятий.'),
              ),
            for (final entry in byDay.entries) ...[
              Padding(
                padding: const JournalInsets.fromLTRB(4, 24, 4, 8),
                child: Row(children: [
                  Expanded(
                    child: Text(
                      '${relativeDay(entry.key)} · ${shortDate(entry.key)}',
                      style: context.tt.titleMedium?.copyWith(fontWeight: JournalType.heading),
                    ),
                  ),
                  Text(pairsText(entry.value.length), style: context.tt.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                ]),
              ),
              for (var i = 0; i < entry.value.length; i++)
                SegmentCard(
                  index: i,
                  count: entry.value.length,
                  child: Padding(
                    padding: const JournalInsets.fromLTRB(16, 14, 16, 14),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Пары своей группы — основным цветом, остальных групп — третичным.
                        NumberBadge(
                          '${entry.value[i].lesson}',
                          tone: entry.value[i].group == currentGroup ? primaryTone(cs) : tertiaryTone(cs),
                          size: 44,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(entry.value[i].entry.subject, style: context.tt.titleSmall?.copyWith(fontWeight: JournalType.emphasis)),
                            const SizedBox(height: 4),
                            Text(
                              [
                                'Группа ${entry.value[i].group}',
                                if (entry.value[i].entry.room.isNotEmpty) 'ауд. ${entry.value[i].entry.room}',
                              ].join(' · '),
                              style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ]),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
