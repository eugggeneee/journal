import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, visibleForTesting, listEquals;
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/widget_refresh.dart';
import '../../logic/widget_timeline.dart';
import '../theme/app_theme.dart';

class WidgetSync {
  static const channel = MethodChannel('eugggeneee.journal/widgets');
  // A warm app may receive a widget URL/Intent without a second resume.
  // The message is only a wakeup; the route stays in the existing native inbox
  // until the Shell consumes it with the 'open' method.
  static final routeAvailable = ValueNotifier<int>(0);
  static void listenForRoutes() {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'routeAvailable') {
        throw MissingPluginException('Неизвестный метод виджета');
      }
      routeAvailable.value++;
    });
  }

  static Future<String?> deviceZone() async {
    try {
      return await channel.invokeMethod<String>('deviceZone');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static final available = ValueNotifier<bool?>(null);
  static String? failure;
  String? _last;
  @visibleForTesting
  int encodedSnapshots = 0;
  int _revision = 0;
  Timer? _timer;
  Timer? _rollover;

  void dispose() {
    _timer?.cancel();
    _rollover?.cancel();
    _revision++;
  }

  void retry(AppStore store) {
    _last = null;
    available.value = null;
    schedule(store, immediate: true);
  }

  static Future<void> writeBackground(AppStore store) async {
    if (!store.currentWidgetEpoch) return;
    final now = journalNow();
    final data = _data(store, now);
    if (defaultTargetPlatform == TargetPlatform.android) {
      final prefs = await SharedPreferences.getInstance();
      if (store.currentWidgetEpoch) await prefs.setString('backgroundWidgets', data);
    } else {
      final config = defaultTargetPlatform == TargetPlatform.iOS
          ? jsonEncode(iosWidgetRefreshConfig(store, now))
          : null;
      if (!await _publish(data, config)) throw PlatformException(code: 'sync');
    }
  }

  static Future<bool> _publish(String data, String? config) async {
    final Object payload = config == null
        ? data
        : {'snapshot': data, 'config': config};
    return await channel.invokeMethod<bool>('sync', payload) == true;
  }

  static String _data(AppStore store, DateTime now) {
    final theme = store.widgetTheme.isEmpty
        ? store.settings.themeColor
        : store.widgetTheme;
    List<int> palette(Brightness brightness) {
      final s = AppTheme.schemeFor(
        theme,
        brightness,
        oled: store.settings.oled,
      );
      return [
        s.primaryContainer,
        s.onPrimaryContainer,
        s.primary,
        s.onPrimary,
        s.tertiaryContainer,
        s.onTertiaryContainer,
        s.surface,
        s.onSurface,
      ].map((c) => c.toARGB32()).toList();
    }

    return jsonEncode({
      'epoch': store.widgetEpoch,
      'frames': store.hasGroup ? widgetTimeline(store, now) : [],
      'light': palette(Brightness.light),
      'dark': palette(Brightness.dark),
      'mode': store.settings.themeMode,
      // Даже при прежних цветах старым лаунчерам нужен новый растр.
      if (defaultTargetPlatform == TargetPlatform.android &&
          store.settings.themeMode == 0)
        'systemDark':
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
            Brightness.dark,
      'art': store.widgetArt && !store.widgetMore,
      'more': store.widgetMore,
      'digitsOnly': store.widgetDigitsOnly,
      if (defaultTargetPlatform == TargetPlatform.android) ...{
        'wallpaper': theme == 'auto' && !store.settings.oled,
        'personal': store.widgetPrivate,
        'rooms': store.widgetRooms,
      },
    });
  }

  // Не удерживаем тексты скрытых записей. Сравнение по значениям, без
  // хешей, от которых могла бы зависеть публикация изменения приватности.
  List<Object?>? _inputs;
  List<Object?> _snapshotInputs(AppStore store, DateTime now) {
    final day = studyDay(now);
    final settings = store.settings;
    final days = [for (var index = 0; index < 5; index++) addDays(day, index)];
    return [
      day,
      now.timeZoneOffset,
      dateOnly(now),
      defaultTargetPlatform,
      WidgetsBinding.instance.platformDispatcher.platformBrightness,
      settings.group,
      store.widgetEpoch,
      store.onboarded,
      settings.themeMode,
      settings.themeColor,
      settings.oled,
      AppTheme.dynamicFor(Brightness.light),
      AppTheme.dynamicFor(Brightness.dark),
      store.widgetTheme,
      store.widgetMore,
      store.widgetArt,
      store.widgetDigitsOnly,
      store.widgetPrivate,
      store.widgetRooms,
      store.widgetTimes,
      store.widgetHighlight,
      if (store.hasGroup) ...[
        for (final date in days) ...[
          store.cachedSchedule(settings.group, date),
          store.missingPublication(settings.group, date),
          store.bellProfileFor(date),
        ],
        store.tasks.isEmpty,
        for (final task in store.tasks)
          if (!task.done)
            (task.id, task.due, store.widgetPrivate ? task.text : null),
        if (store.widgetPrivate) ...[
          ...store.grades,
          ...store.absences,
          for (final mark in store.marks)
            if (dayDiff(mark.date, day) >= 0 && dayDiff(mark.date, day) < 4)
              mark,
          for (final goal in settings.goals.entries) (goal.key, goal.value),
          for (final split in settings.semesterSplits.entries)
            (split.key, split.value),
        ],
      ],
    ];
  }

  void schedule(AppStore store, {bool immediate = false}) {
    _timer?.cancel();
    Future<void> sync() async {
      final now = journalNow();
      _rollover?.cancel();
      if (store.hasGroup &&
          const String.fromEnvironment('JOURNAL_CLOCK').isEmpty) {
        _rollover = Timer(
          untilStudyMidnight(now),
          () => schedule(store, immediate: true),
        );
      }
      final inputs = _snapshotInputs(store, now);
      if (_last != null && listEquals(_inputs, inputs)) return;
      _inputs = inputs;
      encodedSnapshots++;
      final data = _data(store, now);
      final config = defaultTargetPlatform == TargetPlatform.iOS
          ? jsonEncode(iosWidgetRefreshConfig(store, now))
          : null;
      final signature = config == null ? data : '$config\n$data';
      if (signature == _last) return;
      final revision = ++_revision;
      _last = signature;
      String? issue;
      try {
        if (!await _publish(data, config)) issue = 'sync';
      } on MissingPluginException {
        issue = 'plugin';
      } on PlatformException catch (error) {
        issue = error.code;
      }
      if (_revision != revision) return;
      if (issue != null) _last = null;
      failure = issue;
      available.value = issue == null;
    }

    if (immediate) {
      unawaited(sync());
    } else {
      _timer = Timer(const Duration(milliseconds: 150), sync);
    }
  }
}
