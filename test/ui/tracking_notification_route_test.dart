import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/lesson_tracking_bridge.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(super.store);
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
  @override
  Future<DayState> load(DateTime day, {bool force = false}) async =>
      const DayState(DayStatus.notPublished);
}

void main() {
  testWidgets(
    'only the current-lesson notification navigates, never starts tracking',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.reset);
      SharedPreferences.setMockInitialValues({
        'release.checked': DateTime.now().millisecondsSinceEpoch,
      });
      final store = await AppStore.load();
      store.settings
        ..group = '0000'
        ..onboarded = true
        ..autoRefresh = false;
      final repo = _LocalRepo(store);
      final messenger = t.binding.defaultBinaryMessenger;
      final calls = <String>[];
      String? route = 'invalid';
      messenger.setMockMethodCallHandler(LessonTrackingBridge.channel, (
        call,
      ) async {
        calls.add(call.method);
        if (call.method == 'open') {
          final next = route;
          route = null;
          return next;
        }
        return null;
      });
      addTearDown(() {
        store.dispose();
        messenger.setMockMethodCallHandler(LessonTrackingBridge.channel, null);
      });
      await t.pumpWidget(
        MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: AppTheme.themeFor('standard', Brightness.light),
          builder: (_, child) =>
              StoreScope(store: store, repo: repo, child: child!),
          home: const Shell(),
        ),
      );
      await t.pumpAndSettle();
      int tab() =>
          t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
      expect(tab(), 0);
      route = 'now';
      final data = const StandardMethodCodec().encodeMethodCall(
        const MethodCall('routeAvailable'),
      );
      await messenger.handlePlatformMessage(
        LessonTrackingBridge.channel.name,
        data,
        (_) {},
      );
      await t.pumpAndSettle();
      expect(tab(), 1);
      expect(calls, isNot(contains('trackNow')));
      expect(calls, isNot(contains('stopTracking')));
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pump();
    },
  );
}
