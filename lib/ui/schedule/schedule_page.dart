import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/components/expressive.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';
import '../settings/bells_sheet.dart';
import '../settings/group_picker.dart';
import '../../data/models.dart';
import '../absences/absence_actions.dart';
import '../grades/grade_sheet.dart';
import 'calendar_grid.dart';
import 'day_actions.dart';
import 'marks.dart';
import 'day_view.dart';
import 'schedule_date_heading.dart';
import 'week_view.dart';
import 'teacher_schedule_page.dart';

/// Открывает выбранную дату из других вкладок.
class ScheduleController extends ChangeNotifier {
  DateTime selected = today();
  void Function(DateTime)? _jump;

  /// День, который попросили открыть до того, как страница расписания построилась.
  DateTime? _pending;
  int _jumpRequest = 0;

  void attach(void Function(DateTime) jump) {
    _jump = jump;
    final p = _pending;
    _pending = null;
    if (p != null) {
      final request = _jumpRequest;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (identical(_jump, jump) && request == _jumpRequest) jump(p);
      });
    }
  }

  void detach() => _jump = null;

  void setSelected(DateTime d) {
    if (sameDay(selected, d)) return;
    selected = d;
    notifyListeners();
  }

  void jumpTo(DateTime d) {
    ++_jumpRequest;
    final j = _jump;
    if (j == null) {
      _pending = d;
    } else {
      j(d);
    }
  }
}

class SchedulePage extends StatefulWidget {
  const SchedulePage({super.key, required this.controller});
  final ScheduleController controller;
  @override
  State<SchedulePage> createState() => _SchedulePageState();
}

class _SchedulePageState extends State<SchedulePage>
    with WidgetsBindingObserver {
  static final _first = DateTime(2020);
  static final _last = DateTime(2100);
  int get _back => dayDiff(_base, _first);
  int get _total => dayDiff(_last, _first) + 1;
  int _refresh = 0;
  Timer? _midnight;
  bool _wasWide = false;
  bool _wasWeek = false;
  double _wideDrag = 0;
  int _pageTrip = 0;
  int? _requestedPage;
  int _weekIndex(int dayIndex) => (dayIndex + _first.weekday - 1) ~/ 7;

  late DateTime _base = today();
  late PageController _pc = PageController(keepPage: false, initialPage: _back);
  final _stripKey = GlobalKey(debugLabel: 'schedule-week-strip');
  late final _strip = PageController(
    keepPage: false,
    initialPage: _weekIndex(_back),
  );
  late DateTime _selected = _base;

  DateTime _dateAt(int i) => addDays(_first, i);
  int _indexOf(DateTime d) => dayDiff(d, _first).clamp(0, _total - 1).toInt();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.controller.attach(_jumpTo);
    _scheduleMidnight();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.controller.setSelected(_selected);
      _centerStrip(_indexOf(_selected));
    });
  }

  @override
  void dispose() {
    _midnight?.cancel();
    widget.controller.detach();
    WidgetsBinding.instance.removeObserver(this);
    _pc.dispose();
    _strip.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    StoreScope.repoOf(context).prefetch();
    _updateDate();
    _scheduleMidnight();
  }

  void _scheduleMidnight() {
    _midnight?.cancel();
    final now = journalNow();
    _midnight = Timer(addDays(now, 1).difference(now), () {
      _updateDate();
      _scheduleMidnight();
    });
  }

  void _updateDate() {
    final current = today();
    if (sameDay(_base, current)) return;
    final followedToday = sameDay(_selected, _base);
    setState(() => _base = current);
    if (followedToday) _jumpTo(current);
  }

  /// Ровно та же граница используется в build для переключателя «День / Неделя».
  bool get _wideLayout =>
      MediaQuery.sizeOf(context).width >= 720 &&
      !ScheduleDateHeading.shortLandscapeOf(context);

  /// После возврата к одному дню страница и лента дат снова ставятся на выбранный день.
  void _restoreDayPage() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final i = _indexOf(_selected);
      _requestedPage = null;
      ++_pageTrip;
      if (_pc.hasClients) _pc.jumpToPage(i);
      _centerStrip(i);
    });
  }

  void _shiftWeek(int weeks) {
    Haptics.selection();
    setState(
      () => _selected = _dateAt(_indexOf(addDays(_selected, 7 * weeks))),
    );
    widget.controller.setSelected(_selected);
  }

  void _openFromWeek(DateTime d) {
    setState(() => _selected = dateOnly(d));
    widget.controller.setSelected(_selected);
    StoreScope.of(context).setWeekView(false);
  }

  void _jumpTo(DateTime d) {
    if (!mounted) return;
    final idx = _indexOf(d);
    if (_indexOf(_selected) != idx) Haptics.selection();
    _selectDate(idx);
    if (_wideLayout) return;
    final trip = ++_pageTrip;
    _requestedPage = idx;
    if (_pc.hasClients) {
      unawaited(_moveDay(trip, idx));
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || trip != _pageTrip) return;
        unawaited(_moveDay(trip, idx));
      });
    }
  }

  Future<void> _moveDay(int trip, int target) async {
    try {
      if (!_pc.hasClients) return;
      final current = _pc.page;
      if (current == target.toDouble()) {
        _pc.jumpToPage(target); // Cancel a previous animation at its origin.
        return;
      }
      // Nearby dates travel with the finger/tap. Do not flash through
      // unrelated dates or make the reader wait for a long scroll.
      if (current == null ||
          (target - current).abs() > 1.5 ||
          context.reduceMotion) {
        _pc.jumpToPage(target);
      } else {
        await _pc.animateToPage(
          target,
          duration: Motion.dayPage,
          curve: Motion.dayPageCurve,
        );
      }
    } finally {
      if (mounted && trip == _pageTrip) {
        _requestedPage = null;
        // A finger can interrupt a driven scroll on pointer-down, before
        // any drag notification is emitted (or even if it never drags).
        final visible = _pc.hasClients ? _pc.page?.round() : null;
        if (visible != null && visible != target) _selectDate(visible);
      }
    }
  }

  void _selectDate(int i) {
    final date = _dateAt(i);
    if (!sameDay(_selected, date)) {
      setState(() => _selected = date);
      widget.controller.setSelected(date);
    }
    _centerStrip(i);
  }

  bool _takeOverDaySwipe(ScrollStartNotification notification) {
    if (notification.depth == 0 &&
        notification.dragDetails != null &&
        _requestedPage != null) {
      // A real swipe supersedes a tap's target. Use the presently visible page
      // even if the swipe never crosses a page midpoint.
      final visible = (_pc.page ?? _indexOf(_selected).toDouble()).round();
      ++_pageTrip;
      _requestedPage = null;
      // Scroll notifications are delivered after layout. Reading the current
      // page again after that frame also handles a swipe that already moved.
      final trip = _pageTrip;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || trip != _pageTrip || !_pc.hasClients) return;
        _selectDate((_pc.page ?? visible.toDouble()).round());
      });
    }
    return false;
  }

  void _centerStrip(int index) {
    final week = _weekIndex(index);
    if (_strip.hasClients && _strip.page?.round() != week)
      _strip.jumpToPage(week);
  }

  Widget _menu({required bool compact}) {
    final store = StoreScope.of(context);
    final date = _selected;
    final slots =
        store.cachedSchedule(store.settings.group, date)?.slots ??
        const <LessonSlot>[];
    final mark = store.markFor(date, 0);
    final allAbsent =
        slots.isNotEmpty &&
        slots.every((s) => store.absenceFor(date, s.number) != null);
    final options = <(String, IconData, String, VoidCallback)>[
      if (!sameDay(date, today()))
        ('Сегодня', Icons.today_rounded, 'Переход', () => _jumpTo(today())),
      (
        'Добавить отметку',
        Icons.star_outline_rounded,
        'На выбранную дату',
        () => showGradeSheet(context, date: date),
      ),
      (
        'Пометка на день',
        Icons.bookmark_add_outlined,
        'На выбранную дату',
        () => showMarkSheet(context, date, edit: mark),
      ),
      if (slots.isNotEmpty)
        (
          allAbsent ? 'Снять пропуски за день' : 'Отметить пропуск всего дня',
          Icons.event_busy_outlined,
          'На выбранную дату',
          () => toggleWholeDay(context, store, date, slots),
        ),
      (
        mark?.label == kShortDayMark
            ? 'Вернуть обычные звонки'
            : 'Сокращённый день',
        Icons.timelapse_rounded,
        'На выбранную дату',
        () => toggleShortDay(context, store, date),
      ),
      (
        'Звонки на этот день',
        Icons.notifications_none_rounded,
        'На выбранную дату',
        () => showBellsSheet(context, date),
      ),
      (
        'Обновить расписание',
        Icons.refresh_rounded,
        'Расписание',
        () => setState(() => _refresh++),
      ),
      (
        'Сменить группу',
        Icons.groups_outlined,
        'Расписание',
        () => openGroupPicker(context),
      ),
    ];
    return PopupMenuButton<int>(
      tooltip: 'Ещё',
      position: PopupMenuPosition.under,
      color: context.cs.surfaceContainerHigh,
      surfaceTintColor: const Color(0x00000000),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      padding: compact ? JournalInsets.zero : const JournalInsets.all(8),
      icon: CookieIcon(icon: Icons.more_vert_rounded, size: compact ? 36 : 44),
      onSelected: (i) => options[i].$4(),
      itemBuilder: (context) => [
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0 && options[i].$3 != options[i - 1].$3)
            const PopupMenuDivider(),
          PopupMenuItem(
            value: i,
            child: Row(
              children: [
                Icon(
                  options[i].$2,
                  size: 20,
                  color: context.cs.onSurfaceVariant,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(options[i].$1, style: context.tt.labelLarge),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _teacherAction({required bool label, required bool compact}) {
    const key = ValueKey('open-teacher-schedule');
    final cs = context.cs;
    void open() => Navigator.of(context)
        .push(MaterialPageRoute(builder: (_) => const TeacherSchedulePage()));
    if (!label) {
      return IconButton(
        key: key,
        tooltip: 'Преподаватели',
        padding: JournalInsets.zero,
        onPressed: open,
        icon: CookieIcon(
          icon: Icons.person_search_rounded,
          size: compact ? 36 : 44,
          bg: cs.secondaryContainer,
          fg: cs.onSecondaryContainer,
        ),
      );
    }
    return Padding(
      padding: const JournalInsets.symmetric(horizontal: 4),
      child: FilledButton.tonalIcon(
        key: key,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, JournalLayout.touchTarget),
          padding: const JournalInsets.symmetric(horizontal: 12),
        ),
        onPressed: open,
        icon: const Icon(Icons.person_search_rounded, size: 20),
        label: const Text('Преподаватели'),
      ),
    );
  }

  String get _weekTitle {
    final monday = addDays(_selected, 1 - _selected.weekday);
    final sunday = addDays(monday, 6);
    return monday.month == sunday.month
        ? 'Неделя ${monday.day}–${shortDate(sunday)}'
        : 'Неделя ${shortDate(monday)} – ${shortDate(sunday)}';
  }

  Future<void> _pickDate() async {
    final d = await pickDay(context, _selected);
    if (mounted && d != null) _jumpTo(dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final marked = <String>{for (final a in store.absences) ymd(a.date)};
    final noted = <String>{for (final m in store.marks) ymd(m.date)};
    final isToday = sameDay(_selected, today());
    final wide = _wideLayout;
    final week = wide && store.settings.weekView;
    if ((_wasWide && !wide) || (_wasWeek && !week)) _restoreDayPage();
    _wasWide = wide;
    _wasWeek = week;
    final target = _requestedPage;
    if (!wide && context.reduceMotion && target != null) {
      final trip = _pageTrip;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && trip == _pageTrip && _requestedPage == target) {
          unawaited(_moveDay(trip, target));
        }
      });
    }
    final cs = context.cs;
    final compact = ScheduleDateHeading.compactOf(context);
    final shortLandscape = ScheduleDateHeading.shortLandscapeOf(context);
    final monthSelector = Tooltip(
      message: 'Выбрать дату',
      child: InkWell(
        onTap: _pickDate,
        borderRadius: BorderRadius.circular(16),
        child: Padding(
          padding: const JournalInsets.symmetric(vertical: 4, horizontal: 4),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (!compact)
                Text(
                  'Расписание · ${store.settings.group}',
                  style: context.tt.labelMedium?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
              Row(
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        week ? _weekTitle : monthYear(_selected),
                        style:
                            (compact
                                    ? context.tt.titleMedium
                                    : context.tt.headlineLarge)
                                ?.copyWith(fontWeight: JournalType.heading),
                      ),
                    ),
                  ),
                  if (!week)
                    const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    Widget strip({required bool inline}) => SizedBox(
      key: const ValueKey('schedule-week-strip'),
      height: shortLandscape ? 48 : (compact ? 60 : 76),
      child: PageView.builder(
        key: _stripKey,
        controller: _strip,
        itemCount: _weekIndex(_total - 1) + 1,
        onPageChanged: (w) {
          if (w == _weekIndex(_indexOf(_selected))) return;
          final index = w * 7 - (_first.weekday - 1) + _selected.weekday - 1;
          _jumpTo(_dateAt(index.clamp(0, _total - 1)));
        },
        itemBuilder: (context, w) => Padding(
          padding: JournalInsets.symmetric(horizontal: inline ? 0 : 16),
          child: Row(
            children: [
              for (var i = 0; i < 7; i++)
                Expanded(
                  child: Builder(
                    builder: (context) {
                      final index = w * 7 + i - (_first.weekday - 1);
                      if (index < 0 || index >= _total)
                        return const SizedBox.shrink();
                      final d = _dateAt(index);
                      return CalendarDate(
                        date: d,
                        compact: shortLandscape,
                        selected: sameDay(d, _selected),
                        marked:
                            marked.contains(ymd(d)) || noted.contains(ymd(d)),
                        onTap: () => _jumpTo(d),
                      );
                    },
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    Widget header({required bool inline, required bool teacherLabel}) =>
        SafeArea(
          bottom: false,
          child: Padding(
            key: const ValueKey('schedule-chrome-header'),
            padding: JournalInsets.fromLTRB(
              16,
              shortLandscape ? 0 : 8,
              8,
              shortLandscape ? 0 : 4,
            ),
            child: Row(
              children: [
                if (inline) ...[
                  SizedBox(width: 134, child: monthSelector),
                  const SizedBox(width: 6),
                  Expanded(child: strip(inline: true)),
                  const SizedBox(width: 6),
                ] else
                  Expanded(child: monthSelector),
                if (!isToday && wide)
                  IconButton(
                    tooltip: 'Сегодня',
                    icon: const Icon(Icons.today_rounded),
                    onPressed: () => _jumpTo(today()),
                  ),
                if (wide)
                  SizedBox(
                    width: 176,
                    child: ExpressiveSwitch<bool>(
                      segments: const [
                        ButtonSegment(
                          value: false,
                          label: Tooltip(
                            message: 'Показать день',
                            child: Text('День'),
                          ),
                        ),
                        ButtonSegment(
                          value: true,
                          label: Tooltip(
                            message: 'Показать неделю',
                            child: Text('Неделя'),
                          ),
                        ),
                      ],
                      value: week,
                      onChanged: store.setWeekView,
                    ),
                  )
                else
                  IconButton(
                    tooltip: 'Календарь',
                    padding: shortLandscape ? JournalInsets.zero : null,
                    onPressed: _pickDate,
                    icon: CookieIcon(
                      icon: Icons.calendar_month_outlined,
                      size: shortLandscape ? 36 : 44,
                      bg: cs.primaryContainer,
                      fg: cs.onPrimaryContainer,
                    ),
                  ),
                _teacherAction(label: teacherLabel, compact: shortLandscape),
                _menu(compact: shortLandscape),
              ],
            ),
          ),
        );

    final pages = NotificationListener<ScrollStartNotification>(
      onNotification: _takeOverDaySwipe,
      child: PageView.builder(
        controller: _pc,
        itemCount: _total,
        onPageChanged: (i) {
          if (_requestedPage != null || _indexOf(_selected) == i) return;
          Haptics.selection();
          _selectDate(i);
        },
        itemBuilder: (context, i) {
          final d = _dateAt(i);
          return DayView(
            key: ValueKey('${ymd(d)}|${store.settings.group}'),
            date: d,
            refresh: _refresh,
            onJump: _jumpTo,

            visible: sameDay(d, _selected),
          );
        },
      ),
    );

    return ContentFrame(
      maxWidth: wide ? 1440 : 840,
      child: LayoutBuilder(
        builder: (context, box) {
          final safe = MediaQuery.paddingOf(context);
          final chromeWidth = box.maxWidth - safe.left - safe.right;
          final inline = shortLandscape && chromeWidth >= 670;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final teacherLabel =
              chromeWidth >=
                  (inline
                      ? 760
                      : wide
                      ? 780
                      : 530) &&
              scale <= 1.15;
          return Column(
            children: [
              header(inline: inline, teacherLabel: teacherLabel),
              if (week)
                Expanded(
                  child: WeekView(
                    refresh: _refresh,
                    selected: _selected,
                    onShift: _shiftWeek,
                    onOpenDay: _openFromWeek,
                  ),
                )
              else ...[
                // The same swipeable date strip stays pinned above the list.
                if (!inline)
                  if (wide)
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 560),
                        child: strip(inline: false),
                      ),
                    )
                  else
                    strip(inline: false),
                const CalendarDateDivider(),
                Expanded(
                  child: wide
                      // A wide day has two independently scrollable columns.
                      // A horizontal Scrollable surrounding both would consume
                      // focus's ensureVisible and open the next date.
                      ? GestureDetector(
                          onHorizontalDragStart: (_) => _wideDrag = 0,
                          onHorizontalDragUpdate: (details) =>
                              _wideDrag += details.primaryDelta ?? 0,
                          onHorizontalDragEnd: (details) {
                            final velocity = details.primaryVelocity ?? 0;
                            final drag = _wideDrag.abs() >= 42
                                ? _wideDrag
                                : velocity.abs() >= 350
                                ? velocity
                                : 0;
                            if (drag == 0) return;
                            _jumpTo(addDays(_selected, drag < 0 ? 1 : -1));
                          },
                          child: DayView(
                            key: ValueKey(
                              '${ymd(_selected)}|${store.settings.group}',
                            ),
                            date: _selected,
                            refresh: _refresh,
                            onJump: _jumpTo,
                          ),
                        )
                      : pages,
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}
