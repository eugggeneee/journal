import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalSchedule extends ScheduleRepo {
  _LocalSchedule(super.store);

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
  for (final (platform, brightness, size, scale) in [
    (TargetPlatform.iOS, Brightness.dark, const Size(393, 852), 1.0),
    (TargetPlatform.iOS, Brightness.light, const Size(320, 568), 2.0),
    (TargetPlatform.android, Brightness.light, const Size(360, 640), 1.3),
    (TargetPlatform.android, Brightness.dark, const Size(320, 568), 2.0),
  ]) {
    testWidgets('beta.18 real navigation $platform $brightness $size ×$scale', (
      tester,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      final notch = platform == TargetPlatform.iOS && size.width >= 390;
      tester.view.padding = FakeViewPadding(
        top: notch ? 62 : 24,
        bottom: notch ? 34 : 24,
      );
      tester.view.viewPadding = tester.view.padding;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.reset();
        tester.platformDispatcher.clearTextScaleFactorTestValue();
        Motion.level = 0;
      });

      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.settings
        ..group = '6312'
        ..onboarded = true
        ..autoRefresh = false
        ..themeMode = brightness == Brightness.light ? 1 : 2;
      await tester.pumpWidget(
        JournalApp(store: store, repo: _LocalSchedule(store)),
      );
      await tester.pumpAndSettle();
      final nav = find.byType(NavigationBar);
      expect(nav, findsOneWidget);
      final screen = Offset.zero & size;
      for (final (index, label) in [
        (1, 'Расписание'),
        (2, 'Отметки'),
        (3, 'Пропуски'),
        (0, 'Главная'),
      ]) {
        final destination = find
            .descendant(
              of: nav,
              matching: find.byWidgetPredicate(
                (w) => w is NavigationDestination && w.label == label,
              ),
            )
            .hitTestable();
        expect(destination, findsOneWidget, reason: label);
        expect(screen.contains(tester.getCenter(destination)), isTrue);
        await tester.tap(destination);
        await tester.pumpAndSettle();
        expect(tester.widget<NavigationBar>(nav).selectedIndex, index);
        expect(tester.getRect(nav).bottom, lessThanOrEqualTo(size.height));
        expect(tester.takeException(), isNull, reason: label);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      store.dispose();
    });
  }
}
