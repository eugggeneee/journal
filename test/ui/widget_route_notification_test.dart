import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(super.store);

  final forced = <DateTime>[];

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}

  @override
  Future<DayState> load(DateTime day, {bool force = false}) async {
    if (force) forced.add(day);
    return const DayState(DayStatus.notPublished, note: 'Проверено тестом');
  }
}

void main() {
  testWidgets('Виджет: холодный запуск и проверка завтра без resume', (
    t,
  ) async {
    // Native checkToday/checkTomorrow route the college's Minsk calendar,
    // not the phone's personal task date (these may differ around midnight).
    final studyDate = studyDay();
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
    String? nextRoute = 'checkToday';
    messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
      if (call.method != 'open') return null;
      final route = nextRoute;
      nextRoute = null;
      return route;
    });
    addTearDown(() {
      store.dispose();
      messenger.setMockMethodCallHandler(WidgetSync.channel, null);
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
    expect(repo.forced.map(ymd), [ymd(studyDate)]);
    expect(
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      1,
    );

    nextRoute = 'checkTomorrow';
    final message = const StandardMethodCodec().encodeMethodCall(
      const MethodCall('routeAvailable'),
    );
    // Same channel and operation used by native AppWidget/WidgetKit. There is
    // deliberately no lifecycle/resume event between these two deliveries.
    await messenger.handlePlatformMessage(
      WidgetSync.channel.name,
      message,
      (_) {},
    );
    await messenger.handlePlatformMessage(
      WidgetSync.channel.name,
      message,
      (_) {},
    );
    await t.pumpAndSettle();
    expect(repo.forced.map(ymd), [ymd(studyDate), ymd(addDays(studyDate, 1))]);
    expect(
      find.descendant(
        of: find.byType(SnackBar),
        matching: find.text('Проверено тестом'),
      ),
      findsOneWidget,
    );
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  });
}
