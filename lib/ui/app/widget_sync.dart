import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/widget_timeline.dart';
import '../theme/app_theme.dart';

class WidgetSync {
  static const channel = MethodChannel('eugggeneee.journal/widgets');
  static final available = ValueNotifier<bool?>(null);
  String? _last;
  Timer? _timer;

  void dispose() => _timer?.cancel();

  void schedule(AppStore store, {bool immediate = false}) {
    _timer?.cancel();
    Future<void> sync() async {
      final theme = store.widgetTheme.isEmpty
          ? store.settings.themeColor
          : store.widgetTheme;
      List<int> palette(Brightness brightness) {
        final s = AppTheme.schemeFor(theme, brightness);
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

      final data = jsonEncode({
        'frames': store.hasGroup ? widgetTimeline(store, journalNow()) : [],
        'light': palette(Brightness.light),
        'dark': palette(Brightness.dark),
        'mode': store.settings.themeMode,
        // Даже при прежних цветах старым лаунчерам нужен новый растр.
        if (defaultTargetPlatform == TargetPlatform.android &&
            store.settings.themeMode == 0)
          'systemDark':
              WidgetsBinding.instance.platformDispatcher.platformBrightness ==
              Brightness.dark,
        'art': store.widgetArt,
      });
      if (data == _last) return;
      try {
        _last = data;
        final ok = await channel.invokeMethod<bool>('sync', data);
        if (_last == data) available.value = ok == true;
      } on MissingPluginException {
        if (_last == data) available.value = false;
      } on PlatformException {
        if (_last == data) available.value = false;
      } finally {
        if (_last == data && available.value != true) _last = null;
      }
    }

    if (immediate) {
      unawaited(sync());
    } else {
      _timer = Timer(const Duration(milliseconds: 150), sync);
    }
  }
}
