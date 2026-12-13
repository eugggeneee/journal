import 'dart:async';
import 'dart:convert';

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

  void schedule(AppStore store) {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 150), () async {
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
        'art': store.widgetArt,
      });
      if (data == _last) return;
      try {
        available.value = await channel.invokeMethod<bool>('sync', data);
        if (available.value == true) _last = data;
      } on MissingPluginException {
        available.value = false;
      } on PlatformException {
        available.value = false;
      }
    });
  }
}
