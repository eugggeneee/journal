import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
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
import '../settings/settings_button.dart';
import '../kit/foundation/journal_theme.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_controller.dart';
import '../tour/tour_overlay.dart';
import '../tour/tour_steps.dart';
import 'scope.dart';
import 'release_link.dart';

/// Оболочка: нижняя панель навигации на телефоне, боковая NavigationRail на планшете и ПК.
/// На вкладках с данными справа внизу одна кнопка добавления: любое действие занимает не больше трёх шагов.
class Shell extends StatefulWidget {
  const Shell({super.key});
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
  late final AppLifecycleListener _lifecycle;
  final _anchorSurface = GlobalKey();
  final _tourAnchors = TourAnchors();
  late final TourController _tour;
  AppStore? _store;
  Timer? _tourStart;
  DateTime? _restoreScheduleDate;
  int _tourToken = 0;
  bool _tourScheduled = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _lifecycle = AppLifecycleListener(onResume: _checkRelease);
    _tour = TourController(prepare: _prepareTourTarget, onFinished: _finishTour)
      ..addListener(_tourChanged);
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
    final store = StoreScope.of(context);
    if (_store != store) {
      _store?.removeListener(_checkTourRequest);
      _store = store..addListener(_checkTourRequest);
    }
    _checkTourRequest();
    if (!_prefetched) {
      _prefetched = true;
      StoreScope.repoOf(context).prefetch();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tourStart?.cancel();
    _store?.removeListener(_checkTourRequest);
    _tour.dispose();
    _lifecycle.dispose();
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
    if (i == 3) _tour.report(TourTarget.tabs);
    Haptics.selection();
    setState(() => _tab = i);
  }

  /// Открывает день в расписании: например, «Завтра» или день недели с главной.
  void _openDay(DateTime d) {
    Haptics.selection();
    _sched.jumpTo(d);
    if (_tab != 1) setState(() => _tab = 1);
  }

  void _tourChanged() {
    if (mounted) setState(() {});
  }

  void _tourAction(TourTarget target) {
    if (target == TourTarget.dayStrip &&
        _tour.active &&
        !_tour.busy &&
        _tour.step?.target == target) {
      // Сохраняем выбранный пользователем день; оно важнее вспомогательного
      // перехода тура к ближайшей опубликованной паре.
      _restoreScheduleDate = _sched.selected;
    }
    _tour.report(target);
  }

  void _checkTourRequest() {
    if (!mounted || _store?.tourRequested != true || _tourScheduled) return;
    _tourScheduled = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _store?.consumeTourRequest();
      _tourStart = Timer(const Duration(milliseconds: 400), () {
        _tourScheduled = false;
        if (!mounted ||
            _tour.active ||
            ModalRoute.of(context)?.isCurrent != true)
          return;
        final store = _store!;
        final now = journalNow();
        final date = dateOnly(now);
        final current = store.cachedSchedule(store.settings.group, date);
        final clock = current == null
            ? null
            : dayClock(
                store.bellProfileFor(date),
                current.slots.map((s) => s.number).toList(),
                now.hour * 60 + now.minute,
              );
        if (_tab != 0) setState(() => _tab = 0);
        _restoreScheduleDate = _sched.selected;
        _tourToken++;
        unawaited(
          _tour.start(
            omit: [
              if (store.openTasks.isEmpty ||
                  store.settings.homeHidden.contains(kBlockTasks))
                TourTarget.taskOpen,
              if (clock != null &&
                  clock.phase != DayPhase.lesson &&
                  clock.phase != DayPhase.innerBreak)
                TourTarget.quickActions,
            ],
          ),
        );
      });
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<bool> _prepareTourTarget(TourTarget target) async {
    final token = _tourToken;
    bool valid() => mounted && _tour.active && token == _tourToken;
    if (!valid()) return false;
    if (_tab != target.tab) setState(() => _tab = target.tab);
    final lesson =
        target == TourTarget.lessonOpen || target == TourTarget.lessonHold;
    bool changedDate = false;
    for (var i = 0; i <= 15; i++) {
      await WidgetsBinding.instance.endOfFrame;
      if (!valid()) return false;
      final anchor = _tourAnchors.contextFor(target);
      final surface = _anchorSurface.currentContext?.findRenderObject();
      if (anchor != null &&
          anchor.mounted &&
          surface is RenderBox &&
          surface.hasSize) {
        // Не меняем положение экрана, если цель уже полностью видна.
        final render = anchor.findRenderObject()! as RenderBox;
        final scroll = Scrollable.maybeOf(anchor, axis: Axis.vertical);
        if ((target == TourTarget.settings ||
                target == TourTarget.pullRefresh) &&
            scroll != null &&
            scroll.position.pixels != scroll.position.minScrollExtent) {
          // Для настроек нужна видимая шапка, для обновления — начало
          // списка: первый жест должен сразу включать RefreshIndicator.
          scroll.position.jumpTo(scroll.position.minScrollExtent);
          await WidgetsBinding.instance.endOfFrame;
          if (!valid()) return false;
        }
        final visible = _tourAnchors.rectFor(target, surface);
        final fullyVisible =
            visible != null && visible.height >= render.size.height - 1;
        if (fullyVisible || (target == TourTarget.tabs && visible != null))
          return true;
        // Прокручиваем только вертикальное содержимое: перемещение внешнего
        // PageView поменяло бы дату при наведении на карточку пары.
        if (scroll != null) {
          await scroll.position.ensureVisible(
            render,
            duration: Duration.zero,
            alignment:
                target == TourTarget.settings ||
                    target == TourTarget.pullRefresh
                ? 0
                : .28,
          );
          await WidgetsBinding.instance.endOfFrame;
          if (!valid()) return false;
        }
        if (surface.attached && _tourAnchors.rectFor(target, surface) != null) {
          return true;
        }
      }
      if (lesson && !changedDate && i == 2) {
        final store = _store!;
        final count = target == TourTarget.lessonOpen ? 1 : 2;
        final date = today();
        final nearby = [for (var day = 0; day <= 6; day++) addDays(date, day)]
            .where(
              (d) =>
                  (store
                          .cachedSchedule(store.settings.group, d)
                          ?.slots
                          .length ??
                      0) >=
                  count,
            );
        final next = nearby.firstOrNull;
        if (next != null && !sameDay(_sched.selected, next)) {
          changedDate = true;
          _sched.jumpTo(next);
        }
      }
      if (i < 15) await Future<void>.delayed(const Duration(milliseconds: 40));
      if (!valid()) return false;
    }
    return false;
  }

  void _finishTour(bool completed) {
    _tourToken++;
    final restore = _restoreScheduleDate;
    _restoreScheduleDate = null;
    if (restore != null && !sameDay(_sched.selected, restore)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_tour.active) _sched.jumpTo(restore);
      });
    }
    _store?.setTourDone(true);
    if (completed) {
      showNote(
        ScaffoldMessenger.of(context),
        'Тур можно пройти снова в Настройки → Поведение',
      );
    }
  }

  Widget _navAnchor(int index, Widget child) => index < 2
      ? child
      : TourAnchor(
          target: index == 2 ? TourTarget.tabs : TourTarget.tabsEnd,
          child: child,
        );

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

  @override
  Widget build(BuildContext context) {
    final reduced = !_appActive || context.reduceMotion;
    final wide = MediaQuery.sizeOf(context).width >= _wide;
    final body = FabScope(
      hasFab:
          (_tab == 2 && StoreScope.of(context).grades.isNotEmpty) || _tab == 3,
      child: TabSwitcher(
        index: _tab,
        enabled: _appActive,
        animateSwitch: !_tour.busy,
        children: _pages,
      ),
    );
    final target = _tour.step?.target;
    final highlight =
        !_tour.busy &&
            !_tour.practiced &&
            (target?.tab == _tab || target == TourTarget.tabs)
        ? target
        : null;

    return PopScope(
      canPop: _tab == 0 && !_tour.active,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        if (_tour.active) {
          unawaited(_tour.back());
        } else {
          setState(() => _tab = 0);
        }
      },
      child: TourScope(
        anchors: _tourAnchors,
        active: _tour.active,
        onPractice: _tourAction,
        child: Stack(
          key: _anchorSurface,
          fit: StackFit.expand,
          children: [
            Scaffold(
              body: Row(
                children: [
                  if (wide)
                    ColoredBox(
                      color: context.cs.surfaceContainer,
                      child: SafeArea(
                        right: false,
                        child: SizedBox(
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
                                      // У Rail нет параметра длительности. При
                                      // уменьшенном движении новое выбранное
                                      // положение сразу монтируется готовым.
                                      key: ValueKey(reduced ? _tab : -1),
                                      minWidth: 80,
                                      selectedIndex: _tab,
                                      onDestinationSelected: _select,
                                      labelType: NavigationRailLabelType.all,
                                      destinations: [
                                        for (var i = 0; i < _items.length; i++)
                                          NavigationRailDestination(
                                            icon: _navAnchor(
                                              i,
                                              Icon(_items[i].$1),
                                            ),
                                            selectedIcon: _navAnchor(
                                              i,
                                              Icon(_items[i].$2),
                                            ),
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
                              const TourAnchor(
                                target: TourTarget.settings,
                                child: SettingsButton(),
                              ),
                              const SizedBox(height: 8),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  Expanded(child: body),
                ],
              ),
              bottomNavigationBar: wide && !_tour.active
                  ? null
                  : Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_tour.active)
                          SafeArea(
                            top: false,
                            bottom: wide,
                            child: TourOverlay(controller: _tour),
                          ),
                        if (!wide)
                          NavigationBar(
                            key: ValueKey(reduced),
                            animationDuration: reduced
                                ? Duration.zero
                                : Motion.medium,
                            selectedIndex: _tab,
                            onDestinationSelected: _select,
                            destinations: [
                              for (var i = 0; i < _items.length; i++)
                                _navAnchor(
                                  i,
                                  NavigationDestination(
                                    icon: Icon(_items[i].$1),
                                    selectedIcon: Icon(_items[i].$2),
                                    label: _items[i].$3,
                                  ),
                                ),
                            ],
                          ),
                      ],
                    ),
              floatingActionButtonAnimator:
                  FloatingActionButtonAnimator.noAnimation,
              // Постоянный внешний узел: Scaffold не добавляет свою
              // анимацию появления поверх нашей смены кнопок.
              floatingActionButton: SizedBox(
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
            if (_tour.active)
              TourHighlight(target: highlight, anchors: _tourAnchors),
          ],
        ),
      ),
    );
  }
}
