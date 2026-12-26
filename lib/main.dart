import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/haptics.dart';
import 'core/palette.dart';
import 'ui/app/icon_sync.dart';
import 'ui/app/notification_sync.dart';
import 'ui/app/schedule_monitor.dart';
import 'ui/app/widget_sync.dart';
import 'data/store.dart';
import 'logic/schedule/schedule_service.dart';
import 'ui/app/scope.dart';
import 'ui/app/shell.dart';
import 'ui/kit/animation/motion.dart';
import 'ui/kit/animation/palette_motion.dart';
import 'ui/kit/foundation/journal_theme.dart';
import 'ui/onboarding/onboarding.dart';
import 'ui/theme/app_theme.dart';
import 'ui/settings/settings_pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final (store, _) = await (
    AppStore.load(),
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge),
  ).wait;
  runApp(JournalApp(store: store, repo: ScheduleRepo(store)));
}

class JournalApp extends StatefulWidget {
  const JournalApp({super.key, required this.store, required this.repo});
  final AppStore store;
  final ScheduleRepo repo;

  @override
  State<JournalApp> createState() => _JournalAppState();
}

class _JournalAppState extends State<JournalApp> with WidgetsBindingObserver {
  AppStore get store => widget.store;
  late final AppLifecycleListener _lifecycle;
  late bool _foreground;
  late final NotificationSync _alerts;
  late final ScheduleMonitor _monitor;
  final _widgets = WidgetSync();

  static bool _isForeground(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    widget.repo.onObservedDay = (group, epoch, day, result) =>
        _widgets.observe(store, group, epoch, day, result);
    _alerts = NotificationSync(store)..start();
    _monitor = ScheduleMonitor(store, widget.repo, _alerts);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _monitor.start();
    });
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    _lifecycle = AppLifecycleListener(
      onInactive: () => _widgets.schedule(store, immediate: true),
      onResume: () {
        _alerts.refresh();
        _widgets.schedule(store);
      },
      onStateChange: (state) {
        if (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          store.flushData();
          store.flushScheduleCache();
        }
        final foreground = _isForeground(state);
        if (_foreground != foreground) _monitor.foreground(foreground);
        if (_foreground != foreground) setState(() => _foreground = foreground);
      },
    );
  }

  @override
  void didChangePlatformBrightness() => _widgets.schedule(store);

  @override
  void didChangeAccessibilityFeatures() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _monitor.dispose();
    _alerts.dispose();
    widget.repo.onObservedDay = null;
    _widgets.dispose();
    super.dispose();
  }

  static const _modes = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];

  Widget _scope(BuildContext context, Widget? child) => PaletteMotion(
    target: Theme.of(context),
    duration: _foreground ? context.motion(Motion.long) : Duration.zero,
    // The local native button theme, chrome and existing navigator must all
    // see the sampled palette, not MaterialApp's destination theme.
    child: Builder(builder: (sampled) => _sampledScope(sampled, child)),
  );

  Widget _sampledScope(BuildContext context, Widget? child) {
    final media = MediaQuery.of(context);
    return MotionPolicy(
      level: Motion.level,
      child: AppTheme.nativeButtonMotion(
        context,
        // Native ButtonStyleButton contains another AnimatedTheme for icon
        // style. It must paint the active palette sample, not add a late hue
        // transition. The app's independent spatial/press motions stay live.
        level:
            context.reduceMotion ||
                !_foreground ||
                PalettePaintScope.directOf(context)
            ? 2
            : Motion.level,
        child: MediaQuery(
          data: media.copyWith(
            disableAnimations:
                media.disableAnimations || Motion.off || !_foreground,
          ),
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: overlayForSurface(context.cs.surface),
            child: IconSync(
              desired: store.settings.followThemeIcon
                  ? AppPalette.launcherFor(
                      store.settings.themeColor,
                      AppTheme.dynamicFor(Brightness.light)?.primary,
                    )
                  : null,
              child: StoreScope(
                store: store,
                repo: widget.repo,
                alerts: _alerts,
                retryWidgets: () => _widgets.retry(store),
                child: Column(
                  children: [
                    Expanded(child: child ?? const SizedBox.shrink()),
                    if (store.saveFailed)
                      Material(
                        color: context.cs.errorContainer,
                        child: SafeArea(
                          top: false,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 16),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Semantics(
                                    liveRegion: true,
                                    child: Text(
                                      'Изменения не сохранены. Повторите запись.',
                                      style: TextStyle(
                                        color: context.cs.onErrorContainer,
                                      ),
                                    ),
                                  ),
                                ),
                                TextButton(
                                  onPressed: store.flushData,
                                  child: const Text('Повторить'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Приветствие, пока оно не пройдено или не выбрана группа; затем — оболочка с вкладками.
  Widget _home() => ListenableBuilder(
    listenable: store,
    builder: (context, _) => store.recoveryRequired
        ? const DataSettingsPage()
        : store.onboarded && store.hasGroup
        ? const Shell()
        : const OnboardingFlow(),
  );

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        // Цвета обоев (Android 12+): их можно выбрать в настройках темы, а по умолчанию они и используются.
        AppTheme.setDynamic(
          lightDynamic?.harmonized(),
          darkDynamic?.harmonized(),
        );
        // Новый набор динамических цветов создаёт новую область кэша.
        Object? lastAppearance;
        MaterialApp? app;
        return ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            // This remains mounted when a reset removes the group. Publish
            // an empty snapshot then, including while onboarding is visible.
            _widgets.schedule(store);
            Haptics.enabled = store.settings.haptics;
            Motion.level = store.settings.motion;
            final color = store.settings.themeColor;
            final appearance = (
              color,
              store.settings.themeMode,
              store.settings.oled,
              store.settings.followThemeIcon,
              store.settings.motion,
              store.saveFailed,
              store.settings.transparency,
              store.settings.transparencyBottomNav,
              store.settings.transparencyTopBars,
              _foreground,
              context.reduceMotion,
            );
            if (lastAppearance == appearance && app != null) return app!;
            lastAppearance = appearance;
            return app = MaterialApp(
              title: 'Journal',
              debugShowCheckedModeBanner: false,
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              themeMode: _modes[store.settings.themeMode],
              theme: AppTheme.themeFor(color, Brightness.light),
              darkTheme: AppTheme.themeFor(
                color,
                Brightness.dark,
                oled: store.settings.oled,
              ),
              // PaletteMotion owns the single stable, interruptible palette
              // flight below this fixed Theme wrapper; never swap wrapper
              // types or start MaterialApp's implicit controller too.
              themeAnimationStyle: AnimationStyle.noAnimation,
              builder: _scope,
              home: _home(),
            );
          },
        );
      },
    );
  }
}
