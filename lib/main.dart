import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/haptics.dart';
import 'core/palette.dart';
import 'ui/app/icon_sync.dart';
import 'ui/app/widget_bridge.dart';
import 'data/store.dart';
import 'logic/schedule/schedule_service.dart';
import 'ui/app/scope.dart';
import 'ui/app/shell.dart';
import 'ui/kit/animation/motion.dart';
import 'ui/kit/foundation/journal_theme.dart';
import 'ui/onboarding/onboarding.dart';
import 'ui/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  final store = await AppStore.load();
  runApp(
    JournalApp(
      store: store,
      repo: ScheduleRepo(store),
      enableWidgetBridge: hasNativeWidgetBridge,
    ),
  );
}

class JournalApp extends StatefulWidget {
  const JournalApp({
    super.key,
    required this.store,
    required this.repo,
    this.enableWidgetBridge = false,
  });
  final AppStore store;
  final ScheduleRepo repo;
  final bool enableWidgetBridge;

  @override
  State<JournalApp> createState() => _JournalAppState();
}

class _JournalAppState extends State<JournalApp> with WidgetsBindingObserver {
  AppStore get store => widget.store;
  late final AppLifecycleListener _lifecycle;
  late bool _foreground;
  final _widgetAction = ValueNotifier<String?>(null);
  JournalWidgetBridge? _widgetBridge;

  static bool _isForeground(AppLifecycleState? state) =>
      state == null ||
      state == AppLifecycleState.resumed ||
      state == AppLifecycleState.inactive;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _foreground = _isForeground(WidgetsBinding.instance.lifecycleState);
    if (widget.enableWidgetBridge) {
      _widgetBridge = JournalWidgetBridge(store, (action) {
        if (mounted && store.onboarded && store.hasGroup) {
          _widgetAction.value = action;
        }
      })..start();
    }
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        if (state == AppLifecycleState.hidden ||
            state == AppLifecycleState.paused ||
            state == AppLifecycleState.detached) {
          store.flushScheduleCache();
        }
        final foreground = _isForeground(state);
        if (_foreground != foreground) {
          _widgetBridge?.setForeground(foreground);
          setState(() => _foreground = foreground);
        }
      },
    );
  }

  @override
  void didChangeAccessibilityFeatures() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _lifecycle.dispose();
    _widgetBridge?.dispose();
    _widgetAction.dispose();
    super.dispose();
  }

  static const _modes = [ThemeMode.system, ThemeMode.light, ThemeMode.dark];

  Widget _scope(BuildContext context, Widget? child) {
    final media = MediaQuery.of(context);
    return MediaQuery(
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
            child: child ?? const SizedBox.shrink(),
          ),
        ),
      ),
    );
  }

  /// Приветствие, пока оно не пройдено или не выбрана группа; затем — оболочка с вкладками.
  Widget _home() => ListenableBuilder(
    listenable: store,
    builder: (context, _) => store.onboarded && store.hasGroup
        ? Shell(widgetAction: widget.enableWidgetBridge ? _widgetAction : null)
        : const OnboardingFlow(),
  );

  @override
  Widget build(BuildContext context) {
    return DynamicColorBuilder(
      builder: (ColorScheme? lightDynamic, ColorScheme? darkDynamic) {
        final light = lightDynamic?.harmonized();
        final dark = darkDynamic?.harmonized();
        final changed =
            AppTheme.dynamicFor(Brightness.light) != light ||
            AppTheme.dynamicFor(Brightness.dark) != dark;
        // Цвета обоев (Android 12+): их можно выбрать в настройках темы, а если их нет — используется стандартная тема.
        AppTheme.setDynamic(light, dark);
        if (changed) _widgetBridge?.queue();
        return ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            Haptics.enabled = store.settings.haptics;
            Motion.level = store.settings.motion;
            final color = store.settings.themeColor;
            return MaterialApp(
              title: 'Journal',
              debugShowCheckedModeBanner: false,
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru'), Locale('en')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              themeMode: _modes[store.settings.themeMode],
              theme: AppTheme.themeFor(color, Brightness.light),
              darkTheme: AppTheme.themeFor(color, Brightness.dark),
              // Смена темы — плавное перетекание всех цветов, а не мгновенная перекраска.
              themeAnimationDuration: _foreground
                  ? context.motion(Motion.long)
                  : Duration.zero,
              themeAnimationCurve: Motion.standard,
              builder: _scope,
              home: _home(),
            );
          },
        );
      },
    );
  }
}
