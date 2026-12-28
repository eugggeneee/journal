import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends ScheduleRepo {
  _Repo(super.store, this.present);
  final bool present;
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async => !present
      ? const DayState(DayStatus.notPublished)
      : DayState(
          DayStatus.ok,
          schedule: DaySchedule(
            date: date,
            group: store.settings.group,
            fetchedAt: journalNow(),
            slots: const [
              LessonSlot(
                number: 1,
                entries: [
                  LessonEntry(
                    subject: 'Информатика',
                    room: '201',
                    teacher: 'А. А. Примеров',
                  ),
                ],
              ),
            ],
          ),
        );
}

void main() {
  for (final (size, inset, brightness) in const [
    (Size(402, 874), 0.0, Brightness.light),
    (Size(874, 402), 0.0, Brightness.dark),
    (Size(402, 874), 105.0, Brightness.dark),
  ]) {
    testWidgets(
      'day list and fixed status share one bottom clearance $size/$inset',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        t.view.padding = const FakeViewPadding(bottom: 34);
        t.view.viewPadding = t.view.padding;
        addTearDown(t.view.reset);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        store.setGroup('6312');
        store.setAutoRefresh(false);
        final date = DateTime(2026, 12, 28);
        final expected = inset == 0 ? 34 : inset;
        for (final present in [true, false]) {
          final repo = _Repo(store, present);
          await t.pumpWidget(
            MaterialApp(
              key: ValueKey(present),
              theme: AppTheme.themeFor(
                'default',
                brightness,
              ).copyWith(platform: TargetPlatform.iOS),
              builder: (context, navigator) => MediaQuery(
                data: MediaQuery.of(context).copyWith(disableAnimations: true),
                child: StoreScope(store: store, repo: repo, child: navigator!),
              ),
              home: Scaffold(
                body: CoreChromeScope(
                  topMode: TransparencyMode.off,
                  bottomMode: inset > 0
                      ? TransparencyMode.soft
                      : TransparencyMode.off,
                  bottomInset: inset,
                  child: DayView(date: date, onJump: (_) {}),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          if (present) {
            final list = t.widget<ListView>(find.byType(ListView));
            expect(
              list.padding!.resolve(TextDirection.ltr).bottom,
              24 + expected,
            );
          } else {
            final panel = find.byKey(const ValueKey('fixed-schedule-panel'));
            expect(
              t.getRect(panel).bottom,
              closeTo(size.height - expected, .1),
            );
          }
          expect(t.takeException(), isNull);
        }
        await t.pumpWidget(const SizedBox());
        store.dispose();
      },
    );
  }
}
