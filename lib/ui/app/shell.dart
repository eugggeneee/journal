import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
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
import '../schedule/schedule_changes_sheet.dart';
import '../schedule/marks.dart';
import '../settings/settings_button.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import 'scope.dart';
import 'widget_sync.dart';
import 'notification_sync.dart';
import '../../core/dates.dart';
import '../tasks/tasks_page.dart';
import '../tasks/task_sheet.dart';

import 'package:flutter/services.dart'
    show MissingPluginException, PlatformException;

import 'release_link.dart';

/// Единая навигация: нижняя панель или компактная панель в низком альбомном окне.
/// На вкладках с данными справа внизу одна кнопка добавления: любое действие занимает не больше трёх шагов.
class Shell extends StatefulWidget {
  const Shell({super.key});
  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  static const _items = [
    (Icons.home_outlined, Icons.home_rounded, 'Главная'),
    (Icons.calendar_month_outlined, Icons.calendar_month_rounded, 'Расписание'),
    (Icons.star_outline_rounded, Icons.star_rounded, 'Отметки'),
    (Icons.event_busy_outlined, Icons.event_busy_rounded, 'Пропуски'),
  ];

  int _tab = 0;
  NotificationSync? _alerts;

  void _openAlert() {
    final target = _alerts?.takeRoute();
    if (target == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final nav = Navigator.of(context);
      final store = StoreScope.of(context);
      if (target.startsWith('task/')) {
        final t = store.tasks
            .where((t) => t.id == target.substring(5))
            .firstOrNull;
        if (t != null) showTaskSheet(context, edit: t);
      } else if (target.startsWith('mark/')) {
        final m = store.marks
            .where((m) => m.id == target.substring(5))
            .firstOrNull;
        if (m != null) showMarkSheet(context, m.date, edit: m);
      } else if (target == 'tasks') {
        nav.push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
      } else if (parseYmd(target.replaceFirst(RegExp(r'^diff/'), ''))
          case final day?) {
        if (ModalRoute.of(context)?.isCurrent == true) {
          _openDay(day);
          if (target.startsWith('diff/')) _showDiff(day);
        } else {
          // Не закрываем форму с несохранёнными данными.
          final controller = ScheduleController()..jumpTo(day);
          final page = MaterialPageRoute<void>(
            builder: (_) => Scaffold(
              appBar: AppBar(),
              body: SchedulePage(controller: controller),
            ),
          );
          nav.push(page);
          if (target.startsWith('diff/')) _showDiff(day);
          page.completed.whenComplete(controller.dispose);
        }
      }
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _showDiff(DateTime day) async {
    try {
      await _alerts?.checks.restore();
    } catch (_) {}
    if (!mounted) return;
    final store = StoreScope.of(context);
    final schedule = store.cachedSchedule(store.settings.group, day);
    if (schedule != null) showScheduleChanges(context, schedule, store);
  }

  bool _readingWidget = false;
  bool _checkWidgetAgain = false;

  void _widgetRouteAvailable() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readWidgetRoutes());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _readWidgetRoutes() async {
    _checkWidgetAgain = true;
    if (_readingWidget) return;
    _readingWidget = true;
    try {
      while (mounted && _checkWidgetAgain) {
        _checkWidgetAgain = false;
        await _openWidget();
      }
    } finally {
      _readingWidget = false;
    }
  }

  Future<void> _openWidget() async {
    String? key;
    try {
      key = await WidgetSync.channel.invokeMethod<String>('open');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (!mounted || key == null) return;
    final current = ModalRoute.of(context)?.isCurrent == true;
    if (!current && key != 'checkToday' && key != 'checkTomorrow') return;
    switch (key) {
      case 'grades' || 'goal' || 'recent':
        _select(2);
      case 'limits' || 'calendar':
        _select(3);
      case 'tasks' || 'deadline' || 'overdue' || 'dueTomorrow':
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
      case 'add':
        showTaskSheet(context);
      case 'addGrade':
        showGradeSheet(context);
      case 'checkToday' || 'checkTomorrow':
        final d = addDays(studyDay(), key == 'checkTomorrow' ? 1 : 0);
        if (current) {
          _openDay(d);
        } else {
          _alerts?.open(ymd(d));
        }
        final repo = StoreScope.repoOf(context);
        final messenger = ScaffoldMessenger.of(context);
        showNote(messenger, 'Проверяем расписание…');
        try {
          final result = await repo.load(d, force: true);
          final records = await _alerts?.checks.records();
          if (mounted)
            showNote(
              messenger,
              records?.where((r) => sameDay(r.day, d)).firstOrNull?.status ??
                  result.note ??
                  'Проверено',
            );
        } catch (_) {
          if (mounted)
            showProblem(messenger, 'Не удалось проверить расписание');
        }
      case 'tomorrow':
        _openDay(addDays(studyDay(), 1));
      case 'day' ||
          'now' ||
          'next' ||
          'note' ||
          'first' ||
          'remaining' ||
          'finish':
        _openDay(studyDay());
      default:
        _select(0);
    }
  }

  bool _appActive =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
      AppLifecycleState.resumed;
  bool _prefetched = false;
  late final AppLifecycleListener _lifecycle;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetSync.routeAvailable.addListener(_widgetRouteAvailable);
    WidgetSync.listenForRoutes();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_readWidgetRoutes());
        _checkRelease();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readWidgetRoutes());
    });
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
      _alerts = StoreScope.alertsOf(context);
      _alerts?.addListener(_openAlert);
      _openAlert();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(StoreScope.repoOf(context).prefetch());
      });
    }
  }

  @override
  void dispose() {
    WidgetSync.routeAvailable.removeListener(_widgetRouteAvailable);
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _alerts?.removeListener(_openAlert);
    _sched.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active != _appActive && mounted) setState(() => _appActive = active);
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
    late final String id;
    late final String label;
    late final String action;
    late final VoidCallback open;
    switch (_tab) {
      case 2:
        if (StoreScope.of(context).grades.isEmpty) return const SizedBox.shrink();
        id = 'fab-grade';
        label = 'Отметка';
        action = 'Добавить отметку';
        open = () => showGradeSheet(context);
      case 3:
        if (StoreScope.of(context).absences.isEmpty) return const SizedBox.shrink();
        id = 'fab-absence';
        label = 'Пропуск';
        action = 'Добавить пропуск';
        open = () => showAbsenceSheet(context);
      default:
        return const SizedBox.shrink(key: ValueKey('fab-none'));
    }
    void add() {
      Haptics.selection();
      open();
    }

    final width = MediaQuery.sizeOf(context).width -
        MediaQuery.paddingOf(context).horizontal;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    const icon = Icon(Icons.add_rounded);
    if (scale >= 1.6 && width / scale < 230) {
      // Не перекрываем фильтры длинной плавающей плашкой; назначение
      // остаётся в подсказке и доступно экранному диктору.
      return FloatingActionButton(
        key: ValueKey(id),
        heroTag: null,
        tooltip: action,
        onPressed: add,
        child: icon,
      );
    }
    return FloatingActionButton.extended(
      key: ValueKey(id),
      heroTag: null,
      onPressed: add,
      icon: icon,
      label: Text(label),
    );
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
    final sideRail = usesLandscapeLayout(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final body = FabScope(
      hasFab:
          !sideRail &&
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
            if (sideRail)
              ColoredBox(
                color: context.cs.surfaceContainer,
                child: SafeArea(
                  left: !rtl,
                  right: rtl,
                  child: _LandscapeRail(
                    items: _items,
                    selected: _tab,
                    onSelected: _select,
                    duration: reduced ? Duration.zero : Motion.short,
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
                removeLeft: sideRail && !rtl,
                removeRight: sideRail && rtl,
                child: body,
              ),
            ),
          ],
        ),
        bottomNavigationBar: sideRail
            ? null
            : ColoredBox(
                color:
                    NavigationBarTheme.of(context).backgroundColor ??
                    context.cs.surfaceContainer,
                child: Align(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 840),
                    child: MediaQuery.withClampedTextScaling(
                      // Labels share four fixed touch targets. Keep the text
                      // ceiling local to the bar, not the page content.
                      maxScaleFactor: _navLabelScaleCeiling(context),
                      child: NavigationBar(
                        key: ValueKey(reduced),
                        animationDuration: reduced
                            ? Duration.zero
                            : Motion.medium,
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
                  ),
                ),
              ),
        floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
        // Постоянный внешний узел: Scaffold не добавляет свою
        // анимацию появления поверх нашей смены кнопок.
        floatingActionButton: sideRail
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

/// В широком окне названия разделов видны рядом со значками.
class _LandscapeRail extends StatelessWidget {
  const _LandscapeRail({
    required this.items,
    required this.selected,
    required this.onSelected,
    required this.duration,
  });

  final List<(IconData, IconData, String)> items;
  final int selected;
  final ValueChanged<int> onSelected;
  final Duration duration;

  bool _wide(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    return size.width >= 1120 &&
        size.height >= 600 &&
        MediaQuery.textScalerOf(context).scale(14) / 14 <= 1.3;
  }

  @override
  Widget build(BuildContext context) {
    final wide = _wide(context);
    return SizedBox(
      key: const ValueKey('compact-phone-rail'),
      width: wide ? 168 : 56,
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
                        _destination(context, i, wide),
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
  }

  Widget _destination(BuildContext context, int index, bool wide) {
    final (idle, active, label) = items[index];
    final current = index == selected;
    final cs = context.cs;
    final tones = iconTone(cs);
    final ink = current ? tones.fg : cs.onSurfaceVariant;
    final glyph = Icon(current ? active : idle, size: 24, color: ink);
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
          width: wide ? 168 : 56,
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
                  width: wide ? 152 : 44,
                  height: wide ? 40 : 32,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(wide ? 20 : 16),
                    color: current ? tones.bg : null,
                  ),
                  // Единая направляющая: метки не сдвигают значок
                  // при смене вкладки или разной длине названий.
                  child: wide
                      ? Padding(
                          padding: const JournalInsets.symmetric(
                            horizontal: 12,
                          ),
                          child: Row(
                            children: [
                              glyph,
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  label,
                                  maxLines: 1,
                                  style: context.tt.labelMedium?.copyWith(
                                    color: ink,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        )
                      : glyph,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
