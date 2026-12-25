import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../logic/widget_route.dart';
import '../../logic/schedule/schedule_service.dart' show DayState, DayStatus;
import '../../logic/schedule/schedule_changes.dart';
import '../kit/sheets/select_sheet.dart';
import '../schedule/lesson_sheet.dart';
import '../absences/absence_sheet.dart';
import '../absences/absences_page.dart';
import '../grades/grade_sheet.dart';
import '../grades/grades_page.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';
import '../kit/components/fab_scope.dart';
import '../kit/components/feedback.dart';
import '../kit/components/matte_chrome.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/platform_transparency.dart';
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

part 'widget_navigation.dart';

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

  int _widgetSerial = 0;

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
  void _openDay(DateTime d, {bool week = false}) {
    Haptics.selection();
    _sched.jumpTo(d, week: week);
    if (_tab != 1) setState(() => _tab = 1);
  }

  Widget _fab(BuildContext context) {
    late final String id;
    late final String label;
    late final String action;
    late final VoidCallback open;
    switch (_tab) {
      case 2:
        if (StoreScope.of(context).grades.isEmpty)
          return const SizedBox.shrink();
        id = 'fab-grade';
        label = 'Отметка';
        action = 'Добавить отметку';
        open = () => showGradeSheet(context);
      case 3:
        if (StoreScope.of(context).absences.isEmpty)
          return const SizedBox.shrink();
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

    final width =
        MediaQuery.sizeOf(context).width -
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
    final usable = (media.size.width - media.padding.horizontal).clamp(
      0.0,
      840.0,
    );
    final slot = usable / _items.length;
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
    return ((slot - padding - 4) / longest).clamp(.50, 3.0).toDouble();
  }

  @override
  Widget build(BuildContext context) =>
      PlatformTransparency(child: Builder(builder: _buildShell));

  Widget _buildShell(BuildContext context) {
    final reduced = !_appActive || context.reduceMotion;
    final sideRail = usesLandscapeLayout(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final settings = StoreScope.of(context).settings;
    final mode =
        TransparencyMode.values[settings.transparency.clamp(0, 2).toInt()];
    final opaque =
        MediaQuery.highContrastOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        PlatformTransparency.reduceOf(context) ||
        (context.isDark && context.cs.surface == const Color(0xff000000));
    final topMode = settings.transparencyTopBars && !opaque
        ? mode
        : TransparencyMode.off;
    final bottomMode = !sideRail && settings.transparencyBottomNav && !opaque
        ? mode
        : TransparencyMode.off;
    final underlap = bottomMode != TransparencyMode.off;
    final double navHeight = NavigationBarTheme.of(context).height ?? 80;
    final bottomInset = underlap
        ? navHeight + MediaQuery.paddingOf(context).bottom + 1
        : 0.0;
    final body = CoreChromeScope(
      topMode: topMode,
      bottomMode: bottomMode,
      bottomInset: bottomInset,
      child: FabScope(
        hasFab:
            !sideRail &&
            ((_tab == 2 && StoreScope.of(context).grades.isNotEmpty) ||
                (_tab == 3 && StoreScope.of(context).absences.isNotEmpty)),
        child: TabSwitcher(index: _tab, enabled: _appActive, children: _pages),
      ),
    );
    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        setState(() => _tab = 0);
      },
      child: Scaffold(
        extendBody: underlap,
        body: Row(
          children: [
            if (sideRail)
              ColoredBox(
                color:
                    NavigationRailTheme.of(context).backgroundColor ??
                    context.cs.surfaceContainerLow,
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
            : MatteChrome(
                mode: bottomMode,
                color:
                    NavigationBarTheme.of(context).backgroundColor ??
                    context.cs.surfaceContainerLow,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Divider(
                      height: 1,
                      thickness: 1,
                      color: context.cs.outlineVariant.withValues(alpha: .6),
                    ),
                    Align(
                      heightFactor: 1,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 840),
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: _navLabelScaleCeiling(context),
                          child: NavigationBar(
                            key: ValueKey(reduced),
                            backgroundColor: const Color(0x00000000),
                            surfaceTintColor: const Color(0x00000000),
                            indicatorColor: const Color(0x00000000),
                            animationDuration: reduced
                                ? Duration.zero
                                : Motion.medium,
                            selectedIndex: _tab,
                            onDestinationSelected: _select,
                            destinations: [
                              for (final (index, item) in _items.indexed)
                                NavigationDestination(
                                  icon: _NavSpringIcon(
                                    key: ValueKey('nav-spring-$index'),
                                    idle: item.$1,
                                    active: item.$2,
                                    selected: index == _tab,
                                    reduced: reduced,
                                  ),
                                  label: item.$3,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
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

/// Keep Material's real destinations, semantics and tap areas, while the
/// soft capsule performs a bounded physical selection morph behind the icon.
class _NavSpringIcon extends StatelessWidget {
  const _NavSpringIcon({
    super.key,
    required this.idle,
    required this.active,
    required this.selected,
    required this.reduced,
  });
  final IconData idle, active;
  final bool selected, reduced;
  @override
  Widget build(BuildContext context) {
    final tone = navigationTone(context.cs);
    Widget paint(double spatial, double effect) => SizedBox(
      width: 60,
      height: 32,
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: Transform.scale(
              key: const ValueKey('selection-spring-paint'),
              scale: spatial.clamp(0.0, 1.08),
              transformHitTests: false,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  color: tone.bg.withValues(alpha: effect),
                ),
              ),
            ),
          ),
          Icon(
            selected ? active : idle,
            color: selected ? tone.fg : context.cs.onSurfaceVariant,
            size: 24,
          ),
        ],
      ),
    );
    return reduced
        ? paint(selected ? 1 : 0, selected ? 1 : 0)
        : SpringSelection(
            selected: selected,
            builder: (_, spatial, effects) => paint(spatial, effects),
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
    final tones = navigationTone(cs);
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
              borderRadius: BorderRadius.circular(24),
              child: Center(
                child: SpringSelection(
                  selected: current,
                  builder: (_, spatial, effect) => SizedBox(
                    width: wide ? 152 : 44,
                    height: wide ? 40 : 32,
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        Positioned.fill(
                          child: Transform.scale(
                            scale: spatial.clamp(0.0, 1.08),
                            transformHitTests: false,
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(
                                  wide ? 20 : 16,
                                ),
                                color: tones.bg.withValues(alpha: effect),
                              ),
                            ),
                          ),
                        ),
                        if (wide)
                          Padding(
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
                                      fontWeight: current
                                          ? FontWeight.w600
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          glyph,
                      ],
                    ),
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
