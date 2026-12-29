import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/app_icons.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../scripts/icons/launcher_probe.dart' as probe;

class _Repo extends ScheduleRepo {
  _Repo(super.store);

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async =>
      const DayState(DayStatus.dayOff);

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

void main() {
  testWidgets(
    'native-icon fixture uses live production store and survives restart',
    (tester) async {
      const channel = MethodChannel('eugggeneee.journal/app_icon');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      var native = 'default';
      final requests = <String>[];
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'get') return native;
        if (call.method == 'set') {
          final id = call.arguments['id'] as String;
          requests.add(id);
          native = id;
          return true;
        }
        return null;
      });
      addTearDown(() {
        messenger.setMockMethodCallHandler(channel, null);
        AppIcons.actual.value = null;
        debugDefaultTargetPlatformOverride = null;
      });
      SharedPreferences.setMockInitialValues({});
      final first = await AppStore.load();
      await tester.pumpWidget(JournalApp(store: first, repo: _Repo(first)));
      await tester.pumpAndSettle();
      expect(
        probe.mountedStore(WidgetsBinding.instance.rootElement),
        same(first),
      );
      expect(native, 'default');
      expect(first.settings.followThemeIcon, isTrue);
      expect(first.settings.themeColor, 'auto');

      final live = probe.mountedStore(WidgetsBinding.instance.rootElement)!;
      expect(await probe.persistTealSettings(live), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(native, 'teal');
      expect(requests, ['teal']);
      final prefs = await SharedPreferences.getInstance();
      await prefs.reload();
      final saved =
          jsonDecode(prefs.getString('data_v1')!) as Map<String, dynamic>;
      expect(saved['settings']['tc'], 'teal');
      expect(saved['settings']['followThemeIcon'], isTrue);

      await tester.pumpWidget(const SizedBox());
      first.dispose();
      final before = await AppIcons.current();
      final restored = await AppStore.load();
      await tester.pumpWidget(
        JournalApp(store: restored, repo: _Repo(restored)),
      );
      await tester.pumpAndSettle();
      expect(
        probe.mountedStore(WidgetsBinding.instance.rootElement),
        same(restored),
      );
      expect(
        probe.verifiedRestart(before, restored, await AppIcons.current()),
        isTrue,
      );
      expect(requests, ['teal']);
      expect(probe.verifiedRestart('default', restored, 'teal'), isFalse);
      expect(probe.verifiedRestart('teal', restored, 'default'), isFalse);
      restored.settings.followThemeIcon = false;
      expect(probe.verifiedRestart('teal', restored, 'teal'), isFalse);
      await tester.pumpWidget(const SizedBox());
      restored.dispose();
      expect(tester.takeException(), isNull);
    },
  );
}
