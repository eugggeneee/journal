import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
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
    final now = journalNow();
    final data = _data(store, now);
    if (defaultTargetPlatform == TargetPlatform.android) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('backgroundWidgets', data);
    } else {
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        await channel.invokeMethod<bool>(
          'refreshConfig',
          jsonEncode(iosWidgetRefreshConfig(store, now)),
        );
      }
      await channel.invokeMethod<bool>('sync', data);
    }
  }

  static String _data(AppStore store, DateTime now) {
    final theme = store.widgetTheme.isEmpty
        ? store.settings.themeColor
        : store.widgetTheme;
    List<int> palette(Brightness brightness) {
      final s = AppTheme.schemeFor(theme, brightness, oled: store.settings.oled);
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
        'personal': store.widgetPrivate,
        'rooms': store.widgetRooms,
      },
    });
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
        if (config != null) {
          if (await channel.invokeMethod<bool>('refreshConfig', config) !=
              true) {
            issue = 'refreshConfig';
          }
          if (_revision != revision) return;
        }
        if (await channel.invokeMethod<bool>('sync', data) != true) {
          issue = 'sync';
        }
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
