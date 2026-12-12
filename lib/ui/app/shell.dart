import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../logic/widgets/snapshot.dart';
import '../../core/dates.dart';
import '../absences/absence_sheet.dart';
import '../absences/absences_page.dart';
import '../grades/grade_sheet.dart';
import '../grades/grades_page.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';
import '../kit/components/fab_scope.dart';
import '../kit/components/feedback.dart';
import '../home/home_page.dart';
import '../schedule/schedule_page.dart';
import '../schedule/marks.dart';
import '../schedule/schedule_changes_sheet.dart';
import '../schedule/teacher_schedule_page.dart';
import '../tasks/tasks_page.dart';
import 'current_lesson.dart';
import '../settings/settings_button.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import 'scope.dart';
import 'release_link.dart';

/// Оболочка: нижняя панель навигации на телефоне, боковая NavigationRail на планшете и ПК.
/// На вкладках с данными справа внизу одна кнопка добавления: любое действие занимает не больше трёх шагов.
class Shell extends StatefulWidget {
  const Shell({super.key, this.widgetAction});
  final ValueNotifier<String?>? widgetAction;
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  static const _wide = 640.0;

  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Главная'),
    (Icons.calendar_month_outlined, Icons.calendar_month_rounded, 'Расписание'),
    (Icons.star_outline_rounded, Icons.star_rounded, 'Отметки'),
    (Icons.event_busy_outlined, Icons.event_busy_rounded, 'Пропуски'),
  ];

  int _tab = 0;
  bool _appActive =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
      AppLifecycleState.resumed;
  bool _prefetched = false;
  bool _widgetActionScheduled = false;
  bool _widgetSheetOpen = false;
  late final AppLifecycleListener _lifecycle;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    widget.widgetAction?.addListener(_scheduleWidgetAction);
    _scheduleWidgetAction();
    _lifecycle = AppLifecycleListener(onResume: _checkRelease);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkRelease());
  }

  Future<void> _checkRelease() async {
    if (!mounted) return;
    final releases = StoreScope.of(context).releases;
    await releases.check();
    if (!mounted ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        !releases.shouldNotify)
      return;
    final version = releases.available!;
    final page = releases.page(version);
    showFeedbackAction(
      ScaffoldMessenger.of(context),
      Text(
        'Доступен Journal $version. Файлы обновления доступны в GitHub Releases.',
      ),
      label: 'Открыть',
      action: () => openRelease(context, page),
    );
    await releases.markShown(version);
  }

  final ScheduleController _sched = ScheduleController();
  late final List<Widget> _pages = [
    HomePage(onTab: _select, onDay: _openDay),
    SchedulePage(controller: _sched),
    const GradesPage(),
    const AbsencesPage(),
  ];

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_prefetched) {
      _prefetched = true;
      StoreScope.repoOf(context).prefetch();
    }
  }

  @override
  void dispose() {
    widget.widgetAction?.removeListener(_scheduleWidgetAction);
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _sched.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active != _appActive && mounted) setState(() => _appActive = active);
  }

  void _scheduleWidgetAction() {
    if (_widgetActionScheduled ||
        _widgetSheetOpen ||
        widget.widgetAction?.value == null)
      return;
    _widgetActionScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      _widgetActionScheduled = false;
      if (!mounted || _widgetSheetOpen) return;
      final action = widget.widgetAction?.value;
      if (action == null) return;
      widget.widgetAction!.value = null;
      _widgetSheetOpen = true;
      try {
        final now = journalNow();
        final date = dateOnly(now);
        switch (action) {
          case 'home':
            _select(0);
          case 'schedule':
            _openDay(date);
          case 'grades':
            _select(2);
          case 'absences':
            _select(3);
          case 'tasks':
            await Navigator.of(
              context,
            ).push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
          case 'teacher':
            final next = journalWidgetTeacher(StoreScope.of(context), now);
            await Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => TeacherSchedulePage(
                  initialTeacher: next?.teacher,
                  initialDate: next?.date,
                ),
              ),
            );
          case 'changes':
            _openDay(date);
            final store = StoreScope.of(context);
            final schedule = store.cachedSchedule(store.settings.group, date);
            if (schedule != null) {
              await showScheduleChanges(
                context,
                schedule: schedule,
                store: store,
              );
            }
          case 'add-grade':
            _select(2);
            await showGradeSheet(context);
          case 'add-absence':
            _select(3);
            await showAbsenceSheet(context);
          case 'add-note':
            _select(0);
            final active = currentLessonForForm(context, now);
            final lesson = active?.slot.number ?? 0;
            final store = StoreScope.of(context);
            await showMarkSheet(
              context,
              date,
              lesson: lesson,
              edit: store.markFor(date, lesson),
              customEntry: true,
            );
        }
      } finally {
        _widgetSheetOpen = false;
        if (mounted) _scheduleWidgetAction();
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  void _select(int i) {
    if (i == _tab) return;
    Haptics.selection();
    setState(() => _tab = i);
  }

  /// Открывает день в расписании: например, «Завтра» или день недели с главной.
  void _openDay(DateTime d) {
    Haptics.selection();
    _sched.jumpTo(d);
    if (_tab != 1) setState(() => _tab = 1);
  }

  Widget _fab(BuildContext context) {
    switch (_tab) {
      case 2:
        if (StoreScope.of(context).grades.isEmpty)
          return const SizedBox.shrink();
        return FloatingActionButton.extended(
          key: const ValueKey('fab-grade'),
          heroTag: null,
          onPressed: () {
            Haptics.selection();
            showGradeSheet(context);
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Отметка'),
        );
      case 3:
        if (StoreScope.of(context).absences.isEmpty)
          return const SizedBox.shrink();
        return FloatingActionButton.extended(
          key: const ValueKey('fab-absence'),
          heroTag: null,
          onPressed: () {
            Haptics.selection();
            showAbsenceSheet(context);
          },
          icon: const Icon(Icons.add_rounded),
          label: const Text('Пропуск'),
        );
      default:
        return const SizedBox.shrink(key: ValueKey('fab-none'));
    }
  }

  double _navLabelScaleCeiling(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.size.width >= 360) return double.infinity;
    final slot = (media.size.width - media.padding.horizontal) / _items.length;
    final theme = NavigationBarTheme.of(context);
    final resolve = theme.labelTextStyle;
    var longest = 0.0;
    for (final (_, _, label) in _items) {
      for (final states in [
        <WidgetState>{},
        {WidgetState.selected},
      ]) {
        final painter = TextPainter(
          text: TextSpan(
            text: label,
            style:
                resolve?.resolve(states) ??
                Theme.of(context).textTheme.labelMedium,
          ),
          textDirection: Directionality.of(context),
          maxLines: 1,
        )..layout();
        if (painter.width > longest) longest = painter.width;
        painter.dispose();
      }
    }
    final padding =
        theme.labelPadding?.resolve(Directionality.of(context)).horizontal ?? 0;
    if (longest == 0) return double.infinity;
    return ((slot - padding - 4) / longest).clamp(.65, 1.3).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final reduced = !_appActive || context.reduceMotion;
    final size = MediaQuery.sizeOf(context);
    final compactRail = isShortLandscape(size);
    final wide = compactRail || size.width >= _wide;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final body = FabScope(
      hasFab:
          !compactRail &&
          ((_tab == 2 && StoreScope.of(context).grades.isNotEmpty) ||
              (_tab == 3 && StoreScope.of(context).absences.isNotEmpty)),
      child: TabSwitcher(index: _tab, enabled: _appActive, children: _pages),
    );
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() => _tab = 0);
      },
      child: Scaffold(
        body: Row(
          children: [
            if (wide)
              ColoredBox(
                color: context.cs.surfaceContainer,
                child: SafeArea(
                  left: !rtl,
                  right: rtl,
                  child: compactRail
                      ? _ShortRail(
                          items: _items,
                          selected: _tab,
                          onSelected: _select,
                          duration: reduced ? Duration.zero : Motion.short,
                        )
                      : SizedBox(
                          width: 80,
                          height: double.infinity,
                          child: Column(
                            children: [
                              const SizedBox(height: 16),
                              Image.asset(
                                'assets/icons/preview/brand-${context.isDark ? 'dark' : 'light'}.png',
                                width: 48,
                                height: 48,
                                semanticLabel: 'Journal',
                              ),
                              const SizedBox(height: 12),
                              Expanded(
                                child: SingleChildScrollView(
                                  child: SizedBox(
                                    height: 304,
                                    child: NavigationRail(
                                      // Recreate the selection immediately when
                                      // animations are disabled.
                                      key: ValueKey(reduced ? _tab : -1),
                                      minWidth: 80,
                                      selectedIndex: _tab,
                                      onDestinationSelected: _select,
                                      labelType: NavigationRailLabelType.all,
                                      destinations: [
                                        for (var i = 0; i < _items.length; i++)
                                          NavigationRailDestination(
                                            icon: Icon(_items[i].$1),
                                            selectedIcon: Icon(_items[i].$2),
                                            label: SizedBox(
                                              width: 64,
                                              child: FittedBox(
                                                fit: BoxFit.scaleDown,
                                                child: Text(_items[i].$3),
                                              ),
                                            ),
                                          ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              const SettingsButton(),
                              const SizedBox(height: 8),
                            ],
                          ),
                        ),
                ),
              )
            else
              const SizedBox.shrink(),
            // Screen frames still handle the *opposite* notch. Without this
            // removal the rail and the page both reserve the leading notch.
            Expanded(
              key: const ValueKey('shell-page-area'),
              child: MediaQuery.removePadding(
                context: context,
                removeLeft: wide && !rtl,
                removeRight: wide && rtl,
                child: body,
              ),
            ),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : MediaQuery.withClampedTextScaling(
                // Labels share four fixed touch targets. Only the compact bar
                // gets a lower ceiling; larger text on the page is unchanged.
                maxScaleFactor: _navLabelScaleCeiling(context),
                child: NavigationBar(
                  key: ValueKey(reduced),
                  animationDuration: reduced ? Duration.zero : Motion.medium,
                  selectedIndex: _tab,
                  onDestinationSelected: _select,
                  destinations: [
                    for (final (idle, selected, label) in _items)
                      NavigationDestination(
                        icon: Icon(idle),
                        selectedIcon: Icon(selected),
                        label: label,
                      ),
                  ],
                ),
              ),
        floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
        // Постоянный внешний узел: Scaffold не добавляет свою
        // анимацию появления поверх нашей смены кнопок.
        floatingActionButton: compactRail
            ? null
            : SizedBox(
                child: reduced
                    ? _fab(context)
                    : AnimatedSwitcher(
                        duration: Motion.short,
                        switchInCurve: Motion.effects,
                        switchOutCurve: Motion.accelerate,
                        transitionBuilder: (child, animation) =>
                            FadeTransition(opacity: animation, child: child),
                        layoutBuilder: (current, previous) => Stack(
                          alignment: Alignment.bottomRight,
                          children: [
                            for (final old in previous)
                              ExcludeSemantics(
                                child: ExcludeFocus(
                                  child: IgnorePointer(child: old),
                                ),
                              ),
                            if (current != null) current,
                          ],
                        ),
                        child: _fab(context),
                      ),
              ),
      ),
    );
  }
}

/// A real phone rail: the whole 56×48 area is interactive; only the
/// selected indicator and icon are painted, not tablet branding/labels.
/// Labels remain available to assistive technology, mouse and long press.
class _ShortRail extends StatelessWidget {
  const _ShortRail({
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.duration,
  });

  final List<(IconData, IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final Duration duration;

  @override
  Widget build(BuildContext context) => SizedBox(
    key: const ValueKey('compact-phone-rail'),
    width: 56,
    height: double.infinity,
    child: Column(
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, box) => SingleChildScrollView(
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: box.maxHeight),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    for (var i = 0; i < items.length; i++)
                      _destination(context, i),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        const SettingsButton(),
        const SizedBox(height: 4),
      ],
    ),
  );

  Widget _destination(BuildContext context, int index) {
    final (idle, active, label) = items[index];
    final current = index == selected;
    final cs = context.cs;
    final tones = iconTone(cs);
    return Semantics(
      key: ValueKey('compact-phone-rail-$index'),
      button: true,
      selected: current,
      label: label,
      onTap: () => onSelected(index),
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: SizedBox(
          width: 56,
          height: JournalLayout.touchTarget,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () => onSelected(index),
              borderRadius: BorderRadius.circular(16),
              child: Center(
                child: AnimatedContainer(
                  duration: duration,
                  curve: Motion.effects,
                  alignment: Alignment.center,
                  width: 43,
                  height: 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(16),
                    color: current ? tones.bg : null,
                  ),
                  child: Icon(
                    current ? active : idle,
                    size: 23,
                    color: current ? tones.fg : cs.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
