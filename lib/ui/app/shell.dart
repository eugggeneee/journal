import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../absences/absence_sheet.dart';
import '../absences/absences_page.dart';
import '../grades/grade_sheet.dart';
import '../grades/grades_page.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';
import '../kit/components/fab_scope.dart';
import '../home/home_page.dart';
import '../schedule/schedule_page.dart';
import '../settings/settings_button.dart';
import '../kit/foundation/journal_theme.dart';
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
  bool _appActive = true;
  bool _prefetched = false;
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Доступен Journal $version. Файлы обновления доступны в GitHub Releases.',
        ),
        persist: false,
        action: SnackBarAction(
          label: 'Открыть',
          onPressed: () => openRelease(context, page),
        ),
      ),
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
    final wide = MediaQuery.sizeOf(context).width >= _wide;
    final body = FabScope(
      hasFab:
          (_tab == 2 && StoreScope.of(context).grades.isNotEmpty) || _tab == 3,
      child: TickerMode(
        enabled: _appActive,
        child: TabSwitcher(index: _tab, children: _pages),
      ),
    );

    return PopScope(
      canPop: _tab == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) setState(() => _tab = 0);
      },
      child: Scaffold(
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
                                minWidth: 80,
                                selectedIndex: _tab,
                                onDestinationSelected: _select,
                                labelType: NavigationRailLabelType.all,
                                destinations: [
                                  for (final it in _items)
                                    NavigationRailDestination(
                                      icon: Icon(it.$1),
                                      selectedIcon: Icon(it.$2),
                                      label: SizedBox(
                                        width: 64,
                                        child: FittedBox(
                                          fit: BoxFit.scaleDown,
                                          child: Text(it.$3),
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
            Expanded(child: body),
          ],
        ),
        bottomNavigationBar: wide
            ? null
            : NavigationBar(
                animationDuration: context.motion(Motion.medium),
                selectedIndex: _tab,
                onDestinationSelected: _select,
                destinations: [
                  for (final it in _items)
                    NavigationDestination(
                      icon: Icon(it.$1),
                      selectedIcon: Icon(it.$2),
                      label: it.$3,
                    ),
                ],
              ),
        floatingActionButton: AnimatedSwitcher(
          duration: context.motion(Motion.short),
          switchInCurve: Motion.spring,
          switchOutCurve: Curves.easeIn,
          transitionBuilder: (child, anim) => ScaleTransition(
            scale: anim,
            child: FadeTransition(opacity: anim.clamped, child: child),
          ),
          child: _fab(context),
        ),
      ),
    );
  }
}
