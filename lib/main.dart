import 'dart:async';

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
import 'ui/kit/animation/physical_motion.dart';
import 'ui/kit/animation/palette_motion.dart';
import 'ui/kit/foundation/journal_theme.dart';
import 'ui/onboarding/onboarding.dart';
import 'ui/theme/app_theme.dart';
import 'ui/settings/settings_pages.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Never hold the first Flutter frame for a system-UI platform round trip.
  unawaited(
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge)
        .catchError((Object error) => debugPrint('System UI: $error')),
  );
  final initialized = Completer<void>();
  runApp(
    JournalBootstrap(
      load: () async {
        try {
          return await AppStore.load();
        } finally {
          // Native diagnostic entry points may await main; the engine does not.
          if (!initialized.isCompleted) initialized.complete();
        }
      },
    ),
  );
  await initialized.future;
}

/// The first frame always has a Journal surface while persistent state loads.
/// It is not a timed splash: the real app replaces it as soon as the store is
/// ready, including on already-cached launches.
class JournalBootstrap extends StatefulWidget {
  const JournalBootstrap({super.key, required this.load, this.repoFor});

  final Future<AppStore> Function() load;
  final ScheduleRepo Function(AppStore)? repoFor;

  @override
  State<JournalBootstrap> createState() => _JournalBootstrapState();
}

class _JournalBootstrapState extends State<JournalBootstrap> {
  late Future<AppStore> _ready = widget.load();
  JournalApp? _app;

  // A second tap or repeated key event can arrive before FutureBuilder
  // replaces the error frame. Only one attempt may own the store.
  void _retry(Future<AppStore> failed) {
    if (!identical(failed, _ready)) return;
    final next = widget.load();
    setState(() {
      _ready = next;
    });
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<AppStore>(
    future: _ready,
    builder: (context, snapshot) {
      if (snapshot.hasData) {
        final store = snapshot.requireData;
        return _app ??= JournalApp(
          store: store,
          repo: widget.repoFor?.call(store) ?? ScheduleRepo(store),
        );
      }
      final failed =
          snapshot.hasError && snapshot.connectionState == ConnectionState.done;
      final attempt = _ready;
      final brightness = MediaQuery.platformBrightnessOf(context);
      final scheme = AppTheme.schemeFor('default', brightness);
      return AnnotatedRegion<SystemUiOverlayStyle>(
        value: overlayForSurface(scheme.surface),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: ColoredBox(
            key: const ValueKey('journal-startup-surface'),
            color: scheme.surface,
            child: Center(
              child: failed
                  ? _RetryLaunch(scheme: scheme, retry: () => _retry(attempt))
                  : MotionValue(
                      initialValue: .88,
                      target: 1,
                      builder: (context, scale, mark) => Transform.scale(
                        key: const ValueKey('startup-mark'),
                        scale: scale,
                        child: mark,
                      ),
                      child: Semantics(
                        label: 'Загрузка Journal',
                        child: Image.asset(
                          'assets/icons/preview/default.png',
                          width: 64,
                          height: 64,
                          excludeFromSemantics: true,
                        ),
                      ),
                    ),
            ),
          ),
        ),
      );
    },
  );
}

/// Bootstrap precedes MaterialApp, so the retry needs its own keyboard action.
class _RetryLaunch extends StatelessWidget {
  const _RetryLaunch({required this.scheme, required this.retry});
  final ColorScheme scheme;
  final VoidCallback retry;

  @override
  Widget build(BuildContext context) => Focus(
    autofocus: true,
    onKeyEvent: (_, event) {
      if (event is! KeyDownEvent ||
          (event.logicalKey != LogicalKeyboardKey.enter &&
              event.logicalKey != LogicalKeyboardKey.space)) {
        return KeyEventResult.ignored;
      }
      retry();
      return KeyEventResult.handled;
    },
    child: Semantics(
      button: true,
      liveRegion: true,
      label: 'Не удалось открыть Journal. Повторить запуск',
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: retry,
        child: Builder(
          builder: (context) => Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: scheme.primaryContainer,
              border: Focus.of(context).hasFocus
                  ? Border.all(color: scheme.primary, width: 2)
                  : null,
            ),
            child: Icon(
              Icons.refresh_rounded,
              color: scheme.onPrimaryContainer,
              size: 40,
            ),
          ),
        ),
      ),
    ),
  );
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
  int _widgetRestore = 0;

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
    _widgets.deferPublication(true);
    store.addListener(_scheduleWidgets);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _monitor.start();
        unawaited(_restoreWidgets());
      }
    });
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    _widgets.foreground(_foreground);
    _lifecycle = AppLifecycleListener(
      onInactive: () => _widgets.schedule(store, immediate: true),
      onResume: () {
        _alerts.refresh();
        unawaited(_restoreWidgets());
      },
      onStateChange: (state) {
        if (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          store.flushData();
          store.flushScheduleCache();
        }
        final foreground = _isForeground(state);
        if (_foreground != foreground) {
          _widgets.foreground(foreground);
          _monitor.foreground(foreground);
        }
        if (_foreground != foreground) setState(() => _foreground = foreground);
      },
    );
  }

  Future<void> _restoreWidgets() async {
    final generation = ++_widgetRestore;
    _widgets.deferPublication(true);
    try {
      await _monitor.restoreForWidgets().timeout(const Duration(seconds: 8));
    } catch (_) {
      // A damaged/locked SQLite database must not block the rest of Journal.
    } finally {
      if (mounted && generation == _widgetRestore) {
        _widgets.deferPublication(false);
        _widgets.schedule(store, revalidate: true);
      }
    }
  }

  void _scheduleWidgets() => _widgets.schedule(store);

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
    store.removeListener(_scheduleWidgets);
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
                prepareTracking: () => _widgets.ensureTrackingProjection(store),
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
