import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:journal/core/app_icons.dart';
import 'package:journal/data/store.dart';
import 'package:journal/main.dart' as journal;
import 'package:journal/ui/app/scope.dart';

void record(String message) {
  debugPrint(message);
  if (Platform.isIOS) {
    File('${Directory.systemTemp.path}/journal-launcher-probe.txt')
        .writeAsStringSync('$message\n', mode: FileMode.append);
  }
}

/// The mounted production store owns the theme; a direct native icon request
/// without it conflicts with IconSync on relaunch.
AppStore? mountedStore(Element? root) {
  if (root == null) return null;
  AppStore? result;
  void visit(Element element) {
    final widget = element.widget;
    if (widget is StoreScope) {
      result = widget.notifier;
    } else if (result == null) {
      element.visitChildElements(visit);
    }
  }

  visit(root);
  return result;
}

bool hasTealSettings(AppStore store) =>
    store.settings.followThemeIcon && store.settings.themeColor == 'teal';

/// Exactly the same production setters as the appearance settings UI. Flush
/// must succeed before the device can be terminated for the restart test.
Future<bool> persistTealSettings(AppStore store) async {
  store.setFollowThemeIcon(true);
  store.setThemeColor('teal');
  return hasTealSettings(store) && await store.flushData();
}

bool verifiedRestart(String? before, AppStore restored, String? after) =>
    before == 'teal' && hasTealSettings(restored) && after == 'teal';

Future<AppStore?> waitForMountedStore() async {
  for (var i = 0; i < 30; i++) {
    final store = mountedStore(WidgetsBinding.instance.rootElement);
    if (store != null) return store;
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  return null;
}

Future<String?> readNativeBeforeStartup() async {
  for (var i = 0; i < 20; i++) {
    final icon = await AppIcons.current();
    if (icon != null) return icon;
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return null;
}

Future<void> startJournal() async {
  record('Starting Journal');
  await journal.main();
  await WidgetsBinding.instance.endOfFrame;
  for (
    var i = 0;
    i < 90 &&
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed;
    i++
  ) {
    await Future<void>.delayed(const Duration(seconds: 1));
  }
  record('Lifecycle: ${WidgetsBinding.instance.lifecycleState}');
}

Future<void> iosProbe(File log) async {
  final prior = log.existsSync() ? log.readAsStringSync() : '';
  final restart =
      prior.contains('Persisted theme: teal followThemeIcon=true\n') &&
      prior.contains('JOURNAL_PROBE_ACTIVE_TEAL\n');
  if (prior.isNotEmpty && (!restart || prior.contains('JOURNAL_LAUNCHER_'))) {
    record(
      'JOURNAL_LAUNCHER_FAILED incomplete or already terminal first launch',
    );
    return;
  }

  // Check the installed icon before Journal's startup reconciliation can
  // issue any new change. Reapplying teal on startup is not persistence proof.
  final before = await readNativeBeforeStartup();
  record(
    restart ? 'Pre-relaunch native icon: $before' : 'Pre-start icon: $before',
  );
  await startJournal();
  final store = await waitForMountedStore();
  if (store == null || store.recoveryRequired) {
    record('JOURNAL_LAUNCHER_FAILED production store unavailable');
    return;
  }
  final current = await AppIcons.current();
  if (restart) {
    record(
      'Restored theme: ${store.settings.themeColor} followThemeIcon=${store.settings.followThemeIcon}',
    );
    record('Relaunch native icon: $current');
    record(
      verifiedRestart(before, store, current)
          ? 'JOURNAL_LAUNCHER_VERIFIED'
          : 'JOURNAL_LAUNCHER_FAILED restart did not preserve teal',
    );
    return;
  }

  record('Initial icon: $current');
  record(
    'Initial theme: ${store.settings.themeColor} followThemeIcon=${store.settings.followThemeIcon}',
  );
  if (before != 'default' ||
      current != 'default' ||
      store.settings.themeColor != 'auto' ||
      !store.settings.followThemeIcon) {
    record('JOURNAL_LAUNCHER_FAILED expected a fresh default icon and theme');
    return;
  }
  if (!await persistTealSettings(store)) {
    record('JOURNAL_LAUNCHER_FAILED theme persistence was not confirmed');
    return;
  }
  record('Persisted theme: teal followThemeIcon=true');

  // IconSync handles the normal settings change. UIKit can present its
  // confirmation while the native set callback remains pending. Observe the
  // actual native value; the shell then terminates and relaunches the process.
  for (var i = 0; i < 45; i++) {
    if (await AppIcons.current() == 'teal') {
      record('First-launch native icon: teal');
      record('JOURNAL_PROBE_ACTIVE_TEAL');
      return;
    }
    await Future<void>.delayed(const Duration(seconds: 2));
  }
  record('JOURNAL_LAUNCHER_FAILED current=${await AppIcons.current()}');
}

/// Точка входа только для проверки установки в симуляторе и эмуляторе.
Future<void> main() async {
  if (Platform.isIOS) {
    WidgetsFlutterBinding.ensureInitialized();
    final console = debugPrint;
    debugPrint = (message, {wrapWidth}) {
      if (message != null && message.startsWith('App icon:')) {
        File('${Directory.systemTemp.path}/journal-launcher-probe.txt')
            .writeAsStringSync('$message\n', mode: FileMode.append);
      }
      console(message, wrapWidth: wrapWidth);
    };
    await iosProbe(
      File('${Directory.systemTemp.path}/journal-launcher-probe.txt'),
    );
    return;
  }

  // Keep the existing Android launcher-alias check unchanged.
  await startJournal();
  final previous = await AppIcons.current();
  record('Initial icon: $previous');
  if (previous == 'default') {
    for (var attempt = 0; attempt < 3; attempt++) {
      await Future<void>.delayed(const Duration(seconds: 3));
      final changed = await AppIcons.set('teal');
      record('Requested teal: $changed');
      for (var i = 0; i < 6; i++) {
        if (await AppIcons.current() == 'teal') {
          record(
            changed
                ? 'JOURNAL_LAUNCHER_VERIFIED'
                : 'JOURNAL_LAUNCHER_FAILED applied without confirmation',
          );
          return;
        }
        await Future<void>.delayed(const Duration(seconds: 1));
      }
    }
  }
  record('JOURNAL_LAUNCHER_FAILED current=${await AppIcons.current()}');
}
