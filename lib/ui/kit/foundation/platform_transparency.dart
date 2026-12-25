import 'dart:async';

import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

/// The native Reduce Transparency preference is independent of Reduce Motion.
/// Own this scope once in the foreground app shell; it never alters saved
/// appearance preferences or the widget projection.
class PlatformTransparency extends StatefulWidget {
  const PlatformTransparency({super.key, required this.child});

  final Widget child;

  static const channel = MethodChannel('eugggeneee.journal/transparency');

  static bool get _hasNativePreference =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;

  /// iOS starts conservatively opaque until UIKit confirms transparency is
  /// allowed. Platforms without a native equivalent use the app setting and
  /// other accessibility features (e.g. MediaQuery.highContrast).
  static bool reduceOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_TransparencyScope>()
          ?.reduced ??
      _hasNativePreference;

  @override
  State<PlatformTransparency> createState() => _PlatformTransparencyState();
}

class _PlatformTransparencyState extends State<PlatformTransparency>
    with WidgetsBindingObserver {
  late final bool _native = PlatformTransparency._hasNativePreference;
  late bool _reduced = _native;
  int _revision = 0;

  @override
  void initState() {
    super.initState();
    if (!_native) return;
    WidgetsBinding.instance.addObserver(this);
    PlatformTransparency.channel.setMethodCallHandler(_handleNative);
    unawaited(_read());
  }

  Future<void> _read() async {
    final revision = ++_revision;
    var reduced = true;
    try {
      final result = await PlatformTransparency.channel.invokeMethod<bool>(
        'get',
      );
      reduced = result ?? true;
    } on MissingPluginException {
      // No UIKit bridge: never assume blur is safe.
    } on PlatformException {
      // Bridge failure is an opaque fallback, not an app failure.
    } on TypeError {
      // Unexpected or incompatible native reply.
    }
    if (mounted && revision == _revision) _update(reduced);
  }

  Future<void> _handleNative(MethodCall call) async {
    if (call.method != 'changed') {
      throw MissingPluginException('Unknown transparency signal');
    }
    // A delayed get reply must never undo a newer system event.
    _revision++;
    if (mounted) _update(call.arguments != false);
  }

  void _update(bool reduced) {
    if (_reduced != reduced) setState(() => _reduced = reduced);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_read());
    } else if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      // A settings change may take place while the Flutter engine is paused.
      _revision++;
      _update(true);
    }
  }

  @override
  void dispose() {
    if (_native) {
      _revision++;
      WidgetsBinding.instance.removeObserver(this);
      PlatformTransparency.channel.setMethodCallHandler(null);
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _TransparencyScope(reduced: _reduced, child: widget.child);
}

class _TransparencyScope extends InheritedWidget {
  const _TransparencyScope({required this.reduced, required super.child});

  final bool reduced;

  @override
  bool updateShouldNotify(_TransparencyScope oldWidget) =>
      reduced != oldWidget.reduced;
}
