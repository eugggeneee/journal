import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/widgets/snapshot.dart';
import '../theme/app_theme.dart';

const _widgetChannel = MethodChannel('journal/widgets');

const widgetActions = {
  'home',
  'schedule',
  'grades',
  'absences',
  'tasks',
  'teacher',
  'changes',
  'add-grade',
  'add-absence',
  'add-note',
};

bool get hasNativeWidgetBridge =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.iOS ||
        defaultTargetPlatform == TargetPlatform.android);

class JournalWidgetBridge {
  JournalWidgetBridge(this.store, this.onOpen);

  final AppStore store;
  final ValueChanged<String> onOpen;
  Timer? _debounce;
  Timer? _refresh;
  bool _disposed = false;
  bool _writing = false;
  bool _queued = false;
  bool _receivedLiveAction = false;
  String? _lastPayload;

  void start() {
    _widgetChannel.setMethodCallHandler((call) async {
      final action = call.arguments;
      if (call.method != 'open' ||
          action is! String ||
          !widgetActions.contains(action)) {
        return false;
      }
      _receivedLiveAction = true;
      onOpen(action);
      return true;
    });
    unawaited(_consumeInitialAction());
    store.addListener(queue);
    AppTheme.dynamicAvailable.addListener(queue);
    setForeground(true);
    queue();
  }

  Future<void> _consumeInitialAction() async {
    try {
      final action = await _widgetChannel.invokeMethod<String>('initialAction');
      if (!_disposed &&
          !_receivedLiveAction &&
          action != null &&
          widgetActions.contains(action)) {
        onOpen(action);
      }
    } on PlatformException {
      // A broken native handoff never blocks the app's normal startup.
    } on MissingPluginException {
      // Linux and generated previews do not register the channel.
    }
  }

  void setForeground(bool foreground) {
    _refresh?.cancel();
    _refresh = null;
    if (foreground) {
      _refresh = Timer.periodic(const Duration(minutes: 30), (_) => queue());
      queue();
    } else {
      _debounce?.cancel();
      _debounce = null;
      unawaited(_publish());
    }
  }

  void queue() {
    if (_disposed) return;
    _debounce ??= Timer(const Duration(milliseconds: 320), () {
      _debounce = null;
      unawaited(_publish());
    });
  }

  Future<void> _publish() async {
    if (_disposed) return;
    if (_writing) {
      _queued = true;
      return;
    }
    final now = journalNow();
    final bucket = DateTime(
      now.year,
      now.month,
      now.day,
      now.hour,
      (now.minute ~/ 30) * 30,
    );
    final theme = store.settings.themeColor;
    final snapshot = journalWidgetSnapshot(
      store,
      bucket,
      colors: {
        'light': _roles(AppTheme.schemeFor(theme, Brightness.light)),
        'dark': _roles(AppTheme.schemeFor(theme, Brightness.dark)),
      },
    );
    final payload = jsonEncode(snapshot);
    if (_lastPayload == payload) return;
    _writing = true;
    try {
      final stored = await _widgetChannel.invokeMethod<bool>('sync', payload);
      if (stored == true) _lastPayload = payload;
    } on PlatformException {
      // Unavailable storage (e.g. installation without App Group) is nonfatal.
    } on MissingPluginException {
      // Widget support is native only.
    } finally {
      _writing = false;
      if (_queued) {
        _queued = false;
        queue();
      }
    }
  }

  void dispose() {
    _disposed = true;
    _debounce?.cancel();
    _refresh?.cancel();
    store.removeListener(queue);
    AppTheme.dynamicAvailable.removeListener(queue);
    _widgetChannel.setMethodCallHandler(null);
  }
}

Map<String, String> _roles(ColorScheme scheme) {
  String hex(Color color) =>
      '#${(color.toARGB32() & 0x00ffffff).toRadixString(16).padLeft(6, '0')}';
  return {
    'surface': hex(scheme.surface),
    'container': hex(scheme.surfaceContainer),
    'primary': hex(scheme.primary),
    'onPrimary': hex(scheme.onPrimary),
    'primaryContainer': hex(scheme.primaryContainer),
    'onPrimaryContainer': hex(scheme.onPrimaryContainer),
    'secondaryContainer': hex(scheme.secondaryContainer),
    'onSecondaryContainer': hex(scheme.onSecondaryContainer),
    'tertiaryContainer': hex(scheme.tertiaryContainer),
    'onTertiaryContainer': hex(scheme.onTertiaryContainer),
    'onSurface': hex(scheme.onSurface),
    'onSurfaceVariant': hex(scheme.onSurfaceVariant),
    'outline': hex(scheme.outline),
  };
}
