import 'dart:async';

import 'package:flutter/semantics.dart' show OrdinalSortKey;
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../app/record_day.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/components/matte_chrome.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/calendar_picker.dart' show showDayPicker;
import '../settings/bells_sheet.dart';
import '../settings/group_picker.dart';
import '../../data/models.dart';
import '../absences/absence_actions.dart';
import '../grades/grade_sheet.dart';
import 'calendar_grid.dart';
import 'day_actions.dart';
import 'marks.dart';
import 'day_view.dart';
import 'schedule_action_deck.dart';
import 'schedule_date_heading.dart';
import 'week_view.dart';
import 'week_swipe.dart';
import 'teacher_schedule_page.dart';

/// Открывает выбранную дату из других вкладок.
class ScheduleController extends ChangeNotifier {
  DateTime selected = studyDay();
  void Function(DateTime)? _jump;

  /// День, который попросили открыть до того, как страница расписания построилась.
  DateTime? _pending;
  int _jumpRequest = 0;
  bool _linkedWeek = false;
  RecordDay? _record;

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

  void jumpTo(DateTime d, {bool week = false, RecordDay? record}) {
    _record = record;
    _linkedWeek = week;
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

/// PageView can be mounted anew after week mode or a layout change. Its first
/// position must be the current selected date, not the app-launch date.
class _SelectedPageController extends PageController {
  _SelectedPageController(this._readInitial) : super(keepPage: false);

  final int Function() _readInitial;

  @override
  int get initialPage => _readInitial();
}

class _SchedulePageState extends State<SchedulePage>
    with WidgetsBindingObserver {
  // Match parseYmd for restored records. Both pagers build lazily, with a
  // stable origin even when a new link jumps to a different century.
  int get _total => dayDiff(lastJournalDay, firstJournalDay) + 1;
  int _refresh = 0;
  Timer? _midnight;
  bool _wasWeek = false;
  int _pageTrip = 0;
  int? _requestedPage;
  final _underlappingDay = ValueNotifier<(DateTime, String)?>(null);
  int _weekIndex(int dayIndex) => (dayIndex + firstJournalDay.weekday - 1) ~/ 7;

  late DateTime _base = studyDay();
  late final PageController _pc = _SelectedPageController(
    () => _indexOf(_selected),
  );
  final _stripKey = GlobalKey(debugLabel: 'schedule-week-strip');
  late final _strip = _SelectedPageController(
    () => _weekIndex(_indexOf(_selected)),
  );
  late DateTime _selected = _base;

  DateTime _dateAt(int i) => addDays(firstJournalDay, i);
  int _indexOf(DateTime d) =>
      dayDiff(d, firstJournalDay).clamp(0, _total - 1).toInt();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _selected = widget.controller._pending ?? _base;
    widget.controller.attach(_openLinkedDay);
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
    _underlappingDay.dispose();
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
    _midnight = Timer(untilStudyMidnight(now), () {
      _updateDate();
      _scheduleMidnight();
    });
  }

  void _updateDate() {
    final current = studyDay();
    if (sameDay(_base, current)) return;
    final followedToday =
        widget.controller._record == null && sameDay(_selected, _base);
    setState(() => _base = current);
    if (followedToday) _jumpTo(current);
  }

  /// После возврата к одному дню страница и лента дат снова ставятся на выбранный день.
  void _restoreDayPage() {
    _requestedPage = null;
    final trip = ++_pageTrip;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || trip != _pageTrip || _wasWeek) return;
      final i = _indexOf(_selected);
      // The new controller position already starts at the selected date.
      // Keep this fallback for a retained scroll position, but never cancel
      // a more recent date tap or finger gesture.
      if (_pc.hasClients && _pc.page?.round() != i) _pc.jumpToPage(i);
      _centerStrip(i);
    });
  }

  void _shiftWeek(int weeks) {
    Haptics.selection();
    widget.controller._record = null;
    setState(
      () => _selected = _dateAt(_indexOf(addDays(_selected, 7 * weeks))),
    );
    widget.controller.setSelected(_selected);
  }

  void _openFromWeek(DateTime d) {
    widget.controller._record = null;
    setState(() => _selected = dateOnly(d));
    widget.controller.setSelected(_selected);
    StoreScope.of(context).setWeekView(false);
  }

  void _openLinkedDay(DateTime d) {
    if (!mounted) return;
    final store = StoreScope.of(context);
    if (store.settings.weekView != widget.controller._linkedWeek) {
      store.setWeekView(widget.controller._linkedWeek);
    }
    final record = widget.controller._record;
    if (record != null) {
      ++_pageTrip;
      _requestedPage = null;
      setState(() => _selected = d);
      widget.controller.setSelected(d);
      if (_pc.hasClients) _pc.jumpToPage(_indexOf(d));
      _centerStrip(_indexOf(d));
      return;
    }
    _jumpTo(d);
  }

  void _jumpTo(DateTime d) {
    if (!mounted) return;
    final idx = _indexOf(d);
    if (_indexOf(_selected) != idx) Haptics.selection();
    _selectDate(idx);
    if (StoreScope.of(context).settings.weekView) return;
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
          duration: Motion.dayPage * (0.5 + (target - current).abs() * 0.5),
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
      widget.controller._record = null;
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

  bool _actionDeckOpen = false;

  Future<void> _openActionDeck(BuildContext source) async {
    if (_actionDeckOpen) return;
    final store = StoreScope.of(context);
    final date = _selected;
    final group = store.settings.group;
    final slots =
        store.cachedSchedule(group, date)?.slots ?? const <LessonSlot>[];
    final mark = store.markFor(date, 0);
    final allAbsent =
        slots.isNotEmpty &&
        slots.every((s) => store.absenceFor(date, s.number) != null);
    final options = <ScheduleDeckOption>[
      if (!sameDay(date, studyDay()))
        ('Сегодня', Icons.today_rounded, 'Переход', () => _jumpTo(studyDay())),
      (
        'Добавить отметку',
        Icons.star_outline_rounded,
        'Записи дня',
        () => showGradeSheet(context, date: date),
      ),
      (
        'Пометка на день',
        Icons.bookmark_add_outlined,
        'Записи дня',
        () => showMarkSheet(context, date, edit: mark),
      ),
      if (slots.isNotEmpty)
        (
          allAbsent ? 'Снять пропуски за день' : 'Отметить пропуск всего дня',
          Icons.event_busy_outlined,
          'Записи дня',
          () => toggleWholeDay(context, store, date, slots),
        ),
      (
        mark?.label == kShortDayMark
            ? 'Вернуть обычные звонки'
            : 'Сокращённый день',
        Icons.timelapse_rounded,
        'Записи дня',
        () => toggleShortDay(context, store, date),
      ),
      (
        'Звонки на этот день',
        Icons.notifications_none_rounded,
        'Записи дня',
        () => showBellsSheet(context, date),
      ),
      (
        store.settings.weekView ? 'Показать день' : 'Показать неделю',
        Icons.view_week_outlined,
        'Вид и данные',
        () => store.setWeekView(!store.settings.weekView),
      ),
      (
        'Обновить расписание',
        Icons.refresh_rounded,
        'Вид и данные',
        () => setState(() => _refresh++),
      ),
      (
        'Сменить группу',
        Icons.groups_outlined,
        'Вид и данные',
        () => openGroupPicker(context),
      ),
    ];
    final navigator = Navigator.of(source, rootNavigator: true);
    final route = scheduleActionDeckRoute(source, options, date: date);
    _actionDeckOpen = true;
    var pushed = false;
    try {
      final result = navigator.push(route);
      pushed = true;
      final selected = await result;
      // Dispatch as soon as the route pops, not after its exit animation.
      // A linked date change or external group switch invalidates the snapshot.
      if (mounted &&
          selected != null &&
          identical(store, StoreScope.of(context)) &&
          store.settings.group == group &&
          sameDay(_selected, date)) {
        options[selected].$4();
      }
    } finally {
      if (pushed) await route.completed;
      _actionDeckOpen = false;
    }
  }

  Widget _menu({required bool compact}) => Builder(
    builder: (source) => IconButton(
      tooltip: 'Ещё',
      padding: compact ? JournalInsets.zero : const JournalInsets.all(8),
      icon: CookieIcon(icon: Icons.more_vert_rounded, size: compact ? 36 : 44),
      onPressed: () => _openActionDeck(source),
    ),
  );

  Widget _teacherAction({required bool label, required bool compact}) {
    const key = ValueKey('open-teacher-schedule');
    final cs = context.cs;
    void open() {
      if (ModalRoute.of(context)?.isCurrent == false) return;
      Navigator.of(context)
          .push(MaterialPageRoute(builder: (_) => const TeacherSchedulePage()));
    }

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
    final sunday = _dateAt(_indexOf(addDays(monday, 6)));
    return monday.month == sunday.month
        ? 'Неделя ${monday.day}–${shortDate(sunday)}'
        : 'Неделя ${shortDate(monday)} – ${shortDate(sunday)}';
  }

  Future<void> _pickDate() async {
    final d = await showDayPicker(
      context,
      _selected,
      first: firstJournalDay,
      last: lastJournalDay,
      currentDay: studyDay,
    );
    if (mounted && d != null) _jumpTo(dateOnly(d));
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final marked = <String>{for (final a in store.absences) ymd(a.date)};
    final noted = <String>{for (final m in store.marks) ymd(m.date)};
    final week = store.settings.weekView;
    if (_wasWeek && !week) _restoreDayPage();
    _wasWeek = week;
    final target = _requestedPage;
    if (!week && context.reduceMotion && target != null) {
      final trip = _pageTrip;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && trip == _pageTrip && _requestedPage == target) {
          unawaited(_moveDay(trip, target));
        }
      });
    }
    final cs = context.cs;
    final topMode = CoreChromeScope.topModeOf(context);
    final compact = ScheduleDateHeading.compactOf(context);
    final landscapeChrome = ScheduleDateHeading.landscapeChromeOf(context);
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

    final expressiveStrip =
        !context.reduceMotion && MotionPolicy.levelOf(context) == 0;
    Widget strip({required bool inline}) => SizedBox(
      key: const ValueKey('schedule-week-strip'),
      height: landscapeChrome ? 48 : (compact ? 60 : 76),
      child: PageView.builder(
        key: _stripKey,
        pageSnapping: !expressiveStrip,
        physics: expressiveStrip
            ? WeekStripPhysics(
                parent: ScrollConfiguration.of(context)
                    .getScrollPhysics(context),
              )
            : null,
        controller: _strip,
        itemCount: _weekIndex(_total - 1) + 1,
        onPageChanged: (w) {
          if (w == _weekIndex(_indexOf(_selected))) return;
          final index =
              w * 7 - (firstJournalDay.weekday - 1) + _selected.weekday - 1;
          _jumpTo(_dateAt(index.clamp(0, _total - 1)));
        },
        itemBuilder: (context, w) => Padding(
          padding: JournalInsets.symmetric(horizontal: inline ? 0 : 16),
          child: WeekStripCells(
            controller: _strip,
            week: w,
            compact: landscapeChrome,
            cells: [
              for (var i = 0; i < 7; i++)
                Builder(
                  builder: (context) {
                    final index = w * 7 + i - (firstJournalDay.weekday - 1);
                    if (index < 0 || index >= _total)
                      return const SizedBox.shrink();
                    final d = _dateAt(index);
                    return CalendarDate(
                      date: d,
                      compact: landscapeChrome,
                      selected: sameDay(d, _selected),
                      marked: marked.contains(ymd(d)) || noted.contains(ymd(d)),
                      onTap: () => _jumpTo(d),
                    );
                  },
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
              landscapeChrome ? 0 : 8,
              8,
              landscapeChrome ? 0 : 4,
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
                IconButton(
                  tooltip: 'Календарь',
                  padding: landscapeChrome ? JournalInsets.zero : null,
                  onPressed: _pickDate,
                  icon: CookieIcon(
                    icon: Icons.calendar_month_outlined,
                    size: landscapeChrome ? 36 : 44,
                    bg: cs.primaryContainer,
                    fg: cs.onPrimaryContainer,
                  ),
                ),
                _teacherAction(label: teacherLabel, compact: landscapeChrome),
                _menu(compact: landscapeChrome),
              ],
            ),
          ),
        );

    Widget pages(double topInset) =>
        NotificationListener<ScrollStartNotification>(
          onNotification: _takeOverDaySwipe,
          child: PageView.builder(
            key: const ValueKey('schedule-day-pages'),
            controller: _pc,
            itemCount: _total,
            onPageChanged: (i) {
              if (_requestedPage != null || _indexOf(_selected) == i) return;
              Haptics.selection();
              _selectDate(i);
            },
            itemBuilder: (context, i) {
              final d = _dateAt(i);
              final group = store.settings.group;
              final link = widget.controller._record;
              final page = DayView(
                key: ValueKey('${ymd(d)}|$group'),
                record:
                    link != null &&
                        sameDay(link.date, d) &&
                        (link.group == null || link.group == group)
                    ? link
                    : null,
                date: d,
                refresh: _refresh,
                onJump: _jumpTo,
                visible: sameDay(d, _selected),
                topChromeInset: topInset,
                onUnderlapChanged: topInset == 0
                    ? null
                    : (underlap) {
                        if (!mounted ||
                            !sameDay(d, _selected) ||
                            store.settings.group != group) {
                          return;
                        }
                        _underlappingDay.value = underlap ? (d, group) : null;
                      },
              );
              final lift =
                  !context.reduceMotion &&
                  MotionPolicy.levelOf(context) == 0 &&
                  TickerMode.valuesOf(context).enabled;
              final sign = Directionality.of(context) == TextDirection.ltr
                  ? 1
                  : -1;
              return AnimatedBuilder(
                animation: lift ? _pc : kAlwaysCompleteAnimation,
                child: page,
                builder: (context, child) {
                  final position =
                      lift &&
                          _pc.positions.length == 1 &&
                          _pc.position.hasContentDimensions
                      ? _pc.page
                      : null;
                  final distance = position == null
                      ? 0.0
                      : (i - position).clamp(-1.0, 1.0);
                  final u = distance.abs();
                  final arch = 4 * u * (1 - u);
                  return SchedulePageEdge(
                    radius: sign * distance.sign * 16 * arch * arch,
                    child: child!,
                  );
                },
              );
            },
          ),
        );

    return ContentFrame(
      child: LayoutBuilder(
        builder: (context, box) {
          final safe = MediaQuery.paddingOf(context);
          final chromeWidth = box.maxWidth - safe.left - safe.right;
          final inline = !week && landscapeChrome && chromeWidth >= 670;
          final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
          final teacherLabel =
              chromeWidth >= (inline ? 760 : 530) && scale <= 1.15;
          // Замер шапки происходит в том же layout-проходе. Лента рисуется
          // перед шапкой и может проходить под ней; её область нажатий
          // по-прежнему начинается под закреплёнными действиями.
          final allowUnderlap =
              !week &&
              topMode != TransparencyMode.off &&
              box.hasBoundedHeight &&
              !MediaQuery.highContrastOf(context) &&
              !MediaQuery.accessibleNavigationOf(context);
          final chrome = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              header(inline: inline, teacherLabel: teacherLabel),
              if (!week) ...[
                if (!inline) strip(inline: false),
                const CalendarDateDivider(),
              ],
            ],
          );
          return Column(
            verticalDirection: VerticalDirection.up,
            children: [
              Expanded(
                child: Semantics(
                  container: true,
                  sortKey: const OrdinalSortKey(1),
                  child: LayoutBuilder(
                    builder: (context, bodyBox) {
                      final height = allowUnderlap
                          ? box.maxHeight
                          : bodyBox.maxHeight;
                      final topInset = (height - bodyBox.maxHeight)
                          .clamp(0.0, height)
                          .toDouble();
                      return OverflowBox(
                        alignment: Alignment.bottomCenter,
                        minHeight: height,
                        maxHeight: height,
                        child: week
                            ? WeekView(
                                refresh: _refresh,
                                selected: _selected,
                                onShift: _shiftWeek,
                                onOpenDay: _openFromWeek,
                              )
                            : pages(topInset),
                      );
                    },
                  ),
                ),
              ),
              Semantics(
                container: true,
                sortKey: const OrdinalSortKey(0),
                child: ValueListenableBuilder<(DateTime, String)?>(
                  valueListenable: _underlappingDay,
                  child: chrome,
                  builder: (context, day, child) => MatteChrome(
                    mode:
                        allowUnderlap &&
                            day != null &&
                            sameDay(day.$1, _selected) &&
                            day.$2 == store.settings.group
                        ? topMode
                        : TransparencyMode.off,
                    color: cs.surface,
                    child: child!,
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
