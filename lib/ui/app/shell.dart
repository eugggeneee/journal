import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../logic/schedule/confirmed_lesson.dart';
import '../../logic/schedule/schedule_service.dart' show DayState, DayStatus;
import '../schedule/lesson_sheet.dart';
import '../absences/absence_sheet.dart';
import '../absences/absences_page.dart';
import '../grades/grade_sheet.dart';
import '../grades/grades_page.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/navigation_ink.dart';
import '../kit/animation/tab_switcher.dart';
import '../kit/animation/tab_journey.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/components/fab_scope.dart';
import '../kit/components/matte_chrome.dart';
import '../kit/foundation/platform_transparency.dart';
import '../kit/components/feedback.dart';
import '../home/home_page.dart';
import '../schedule/schedule_page.dart';
import '../schedule/schedule_changes_sheet.dart';
import '../schedule/marks.dart';
import '../settings/settings_button.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import 'scope.dart';
import 'record_day.dart';
import 'lesson_tracking_bridge.dart';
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

  bool _readingRoute = false;
  bool _checkRouteAgain = false;

  void _trackingRouteAvailable() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readTrackingRoute());
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _readTrackingRoute() async {
    _checkRouteAgain = true;
    if (_readingRoute) return;
    _readingRoute = true;
    try {
      while (mounted && _checkRouteAgain) {
        _checkRouteAgain = false;
        await _openTrackingNotification();
      }
    } finally {
      _readingRoute = false;
    }
  }

  int _navigationSerial = 0;

  Future<void> _openTrackingNotification() async {
    final serial = _navigationSerial;
    try {
      final target = await LessonTrackingBridge.channel.invokeMethod<String>(
        'open',
      );
      if (!mounted ||
          target != 'now' ||
          serial != _navigationSerial ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      final store = StoreScope.of(context);
      if (!store.onboarded || !store.hasGroup || store.recoveryRequired) return;
      final repo = StoreScope.repoOf(context), group = store.settings.group;
      final day = studyDay(repo.clock());
      DayState? state;
      try {
        state = await repo.load(day);
      } catch (_) {}
      if (!mounted ||
          serial != _navigationSerial ||
          group != store.settings.group ||
          ModalRoute.of(context)?.isCurrent != true)
        return;
      final now = repo.clock();
      final slot =
          state?.status == DayStatus.ok &&
              state?.note == null &&
              sameDay(day, studyDay(now))
          ? confirmedLesson(
              instant: now,
              group: group,
              schedule: state?.schedule,
              bells: store.bellProfileFor(day),
            )
          : null;
      if (slot != null) {
        showLessonSheet(context, day, slot);
      } else {
        _openDay(studyDay(now));
      }
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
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
    LessonTrackingBridge.routeAvailable.addListener(_trackingRouteAvailable);
    LessonTrackingBridge.listenForRoutes();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        unawaited(_readTrackingRoute());
        _checkRelease();
      },
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_readTrackingRoute());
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
    LessonTrackingBridge.routeAvailable.removeListener(_trackingRouteAvailable);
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

  (int, VoidCallback?)? _recordReturn;

  void _openRecord(RecordDay day, {VoidCallback? restore}) {
    if (!mounted) return;
    final origin = _recordReturn ?? (_tab, restore);
    _navigationSerial++;
    _sched.jumpTo(day.date, record: day);
    Haptics.selection();
    setState(() {
      _recordReturn = origin;
      _tab = 1;
    });
  }

  void _select(int i, {bool haptic = true}) {
    if (i == _tab) return;
    _recordReturn = null;
    // Returning to this tab must not revive an earlier notification tap.
    _navigationSerial++;
    if (haptic) Haptics.selection();
    setState(() => _tab = i);
  }

  /// Открывает день в расписании: например, «Завтра» или день недели с главной.
  void _openDay(DateTime d, {bool week = false}) {
    Haptics.selection();
    _navigationSerial++;
    _recordReturn = null;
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
          return const SizedBox.shrink(key: ValueKey('fab-none'));
        id = 'fab-grade';
        label = 'Отметка';
        action = 'Добавить отметку';
        open = () => showGradeSheet(context);
      case 3:
        if (StoreScope.of(context).absences.isEmpty)
          return const SizedBox.shrink(key: ValueKey('fab-none'));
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
    final reduced =
        !_appActive ||
        context.reduceMotion ||
        MediaQuery.accessibleNavigationOf(context);
    final sideRail = usesLandscapeLayout(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final settings = StoreScope.of(context).settings;
    final mode =
        TransparencyMode.values[settings.transparency.clamp(0, 2).toInt()];
    final opaque =
        MediaQuery.highContrastOf(context) ||
        MediaQuery.accessibleNavigationOf(context) ||
        MediaQuery.viewInsetsOf(context).bottom > 0 ||
        PlatformTransparency.reduceOf(context);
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
    final store = StoreScope.of(context);
    final page = TabSwitcher(
      index: _tab,
      enabled: _appActive,
      children: [
        for (var i = 0; i < _pages.length; i++)
          FabScope(
            hasFab:
                !sideRail &&
                ((i == 2 && store.grades.isNotEmpty) ||
                    (i == 3 && store.absences.isNotEmpty)),
            child: _pages[i],
          ),
      ],
    );
    final body = CoreChromeScope(
      topMode: topMode,
      bottomMode: bottomMode,
      bottomInset: bottomInset,
      child: RecordDayScope(open: _openRecord, child: page),
    );
    return TabJourney(
      index: _tab,
      enabled: !reduced,
      child: PopScope(
        canPop: _tab == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          final back = _recordReturn;
          _select(back?.$1 ?? 0, haptic: false);
          back?.$2?.call();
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
                            child: NavigationInk(
                              index: _tab,
                              count: _items.length,
                              enabled: !reduced,
                              bar: (start, end, customInk) => NavigationBar(
                                indicatorColor: customInk
                                    ? const Color(0x00000000)
                                    : null,
                                backgroundColor: const Color(0x00000000),
                                surfaceTintColor: const Color(0x00000000),
                                // The custom ink and glyphs already carry the
                                // transition. Keep native focus nodes mounted
                                // through changes to the accessibility policy.
                                animationDuration: Duration.zero,
                                selectedIndex: _tab,
                                onDestinationSelected: _select,
                                destinations: [
                                  for (var i = 0; i < _items.length; i++)
                                    _TabLabel(
                                      index: i,
                                      child: NavigationDestination(
                                        icon: KeyedSubtree(
                                          key: i == 0
                                              ? start
                                              : i == _items.length - 1
                                              ? end
                                              : null,
                                          child: _DestinationGlyph(
                                            index: i,
                                            selected: i == _tab,
                                            idle: _items[i].$1,
                                            active: _items[i].$2,
                                            quiet: reduced,
                                          ),
                                        ),
                                        label: _items[i].$3,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
          floatingActionButtonAnimator:
              FloatingActionButtonAnimator.noAnimation,
          // Постоянный внешний узел: Scaffold не добавляет свою
          // анимацию появления поверх нашей смены кнопок.
          floatingActionButton: sideRail
              ? null
              : SizedBox(
                  child: reduced
                      ? _fab(context)
                      : AnimatedSwitcher(
                          // Give the destination time to read as the owner of the
                          // action. The button must not first appear on Home.
                          duration: Motion.actionIn,
                          reverseDuration: Motion.actionOut,
                          switchInCurve: const Interval(
                            .4,
                            1,
                            curve: Motion.effects,
                          ),
                          switchOutCurve: Motion.accelerate,
                          transitionBuilder: (child, animation) {
                            final scale = Tween<double>(
                              begin: .965,
                              end: 1,
                            ).animate(animation);
                            return AnimatedBuilder(
                              animation: animation,
                              child: FadeTransition(
                                opacity: animation,
                                child: ScaleTransition(
                                  alignment: AlignmentDirectional.bottomEnd
                                      .resolve(Directionality.of(context)),
                                  scale: scale,
                                  child: child,
                                ),
                              ),
                              builder: (context, painted) {
                                final hidden = animation.value < .1;
                                return ExcludeFocus(
                                  excluding: hidden,
                                  child: ExcludeSemantics(
                                    excluding: hidden,
                                    child: IgnorePointer(
                                      ignoring: hidden,
                                      child: painted,
                                    ),
                                  ),
                                );
                              },
                            );
                          },
                          layoutBuilder: (current, previous) => Stack(
                            alignment: AlignmentDirectional.bottomEnd,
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
    final tones = navigationTone(cs);
    final ink = current ? tones.fg : cs.onSurfaceVariant;
    final glyph = _DestinationGlyph(
      index: index,
      selected: current,
      idle: idle,
      active: active,
      size: 24,
      quiet: duration == Duration.zero,
    );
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
                // Only selection has its own clock. Every color sample comes
                // directly from the current palette, so a theme transition can
                // never restart or trail the indicator's local movement.
                child: MotionValue(
                  target: current ? 1 : 0,
                  enabled: duration != Duration.zero,
                  speed: MotionSpeed.fast,
                  domain: MotionDomain.effects,
                  builder: (context, amount, child) => Container(
                    alignment: Alignment.center,
                    width: wide ? 152 : 44,
                    height: wide ? 40 : 32,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(wide ? 20 : 16),
                      color: tones.bg.withValues(
                        alpha: amount.clamp(0.0, 1.0).toDouble(),
                      ),
                    ),
                    child: child,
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
                                    fontWeight: current
                                        ? FontWeight.w600
                                        : FontWeight.w500,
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

class _TabLabel extends StatelessWidget {
  const _TabLabel({required this.index, required this.child});
  final int index;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final drive = TabJourney.maybeOf(context)!;
    final theme = NavigationBarTheme.of(context);
    final normal = theme.labelTextStyle?.resolve({});
    final selected = theme.labelTextStyle?.resolve({WidgetState.selected});
    return AnimatedBuilder(
      animation: drive.channel(index),
      child: child,
      builder: (context, destination) {
        final style = TextStyle.lerp(normal, selected, drive.selection(index));
        return NavigationBarTheme(
          data: theme.copyWith(labelTextStyle: WidgetStatePropertyAll(style)),
          child: destination!,
        );
      },
    );
  }
}

class _DestinationGlyph extends StatelessWidget {
  const _DestinationGlyph({
    required this.index,
    required this.selected,
    required this.idle,
    required this.active,
    required this.quiet,
    this.size,
  });

  final int index;
  final bool selected;
  final IconData idle;
  final IconData active;
  final bool quiet;
  final double? size;

  @override
  Widget build(BuildContext context) {
    final tones = navigationTone(context.cs);
    final from = context.cs.onSurfaceVariant;
    final to = tones.fg;
    Widget glyph(IconData data, Color color) =>
        Icon(data, size: size, color: color);
    if (quiet) return glyph(selected ? active : idle, selected ? to : from);
    final drive = TabJourney.maybeOf(context)!;
    return AnimatedBuilder(
      animation: drive.channel(index),
      builder: (context, _) {
        final t = drive.selection(index);
        final color = Color.lerp(from, to, t)!;

        final image = t == 0 || t == 1
            ? glyph(t == 1 ? active : idle, color)
            : Stack(
                alignment: Alignment.center,
                children: [
                  // Two complementary hard clips keep the common strokes at
                  // full contrast; a pair of opacity layers would dip at 50%.
                  ClipRect(
                    clipper: _GlyphCut(t, false),
                    child: glyph(idle, color),
                  ),
                  ClipRect(
                    clipper: _GlyphCut(t, true),
                    child: glyph(active, color),
                  ),
                ],
              );
        return image;
      },
    );
  }
}

class _GlyphCut extends CustomClipper<Rect> {
  const _GlyphCut(this.progress, this.filled);
  final double progress;
  final bool filled;

  @override
  Rect getClip(Size size) {
    final edge = size.height * (1 - progress);
    return filled
        ? Rect.fromLTRB(0, edge, size.width, size.height)
        : Rect.fromLTRB(0, 0, size.width, edge);
  }

  @override
  bool shouldReclip(_GlyphCut old) =>
      old.progress != progress || old.filled != filled;
}
