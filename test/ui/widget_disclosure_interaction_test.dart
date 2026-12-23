import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/widget_catalog_v2.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/settings/widget_settings.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'Real settings disclosure row vs switch, independent policies across restarts: ${platform.name}',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        final s = await AppStore.load();
        s.settings.group = '0000';
        s.settings.onboarded = true;
        final day = studyDay();
        s.saveGrade(
          Grade(id: '1', subject: 'PRIVATEGRADE', value: 8, date: day),
        );
        s.putSchedule(
          DaySchedule(
            date: day,
            group: '0000',
            fetchedAt: DateTime.now(),
            slots: [
              LessonSlot(
                number: 1,
                entries: [
                  LessonEntry(
                    subject: 'Учебный предмет',
                    room: 'PRIVATEROOM',
                    teacher: '',
                  ),
                ],
              ),
            ],
          ),
        );
        await s.flushData();
        final chan = t.binding.defaultBinaryMessenger;
        chan.setMockMethodCallHandler(
          WidgetSync.channel,
          (c) async => c.method == 'trackingStatus'
              ? {'supported': false, 'active': false}
              : false,
        );
        addTearDown(
          () => chan.setMockMethodCallHandler(WidgetSync.channel, null),
        );
        t.view.physicalSize = const Size(320, 800);
        t.view.devicePixelRatio = 1;
        addTearDown(t.view.reset);
        await t.pumpWidget(
          StoreScope(
            store: s,
            repo: ScheduleRepo(s),
            child: MaterialApp(
              theme: AppTheme.themeFor(
                'default',
                Brightness.dark,
              ).copyWith(platform: platform),
              builder: (c, ch) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: TextScaler.linear(2)),
                child: ch!,
              ),
              home: const WidgetSettingsPage(),
            ),
          ),
        );
        await t.pumpAndSettle();
        Finder findGate(String key) => find.byKey(ValueKey('widget-$key-gate'));
        Future<void> tap(String key, {bool hitSwitch = false}) async {
          final gate = findGate(key);
          if (gate.evaluate().isEmpty)
            await t.scrollUntilVisible(
              gate,
              180,
              scrollable: find.byType(Scrollable).first,
            );
          await t.ensureVisible(gate);
          await t.pumpAndSettle();
          if (hitSwitch) {
            await t.tap(
              find.descendant(of: gate, matching: find.byType(Switch)),
            );
          } else {
            await t.tap(
              find.descendant(
                of: gate,
                matching: find.text(
                  key == 'room'
                      ? 'Номера кабинетов'
                      : 'Личные данные на главном экране',
                ),
              ),
            );
          }
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        }

        Future<void> verify(bool person, bool room) async {
          expect((s.widgetV2Personal, s.widgetV2Rooms), (person, room));
          final result = JournalWidgetSnapshot.build(
            s,
            DateTime.now(),
            policy: (personal: s.widgetV2Personal, rooms: s.widgetV2Rooms),
          );
          expect(result.home.toString().contains('PRIVATEGRADE'), person);
          expect(result.home.toString().contains('PRIVATEROOM'), room);
          expect(result.lock.toString(), isNot(contains('PRIVATE')));
          final newStore = await AppStore.load();
          expect(
            (newStore.widgetV2Personal, newStore.widgetV2Rooms),
            (person, room),
          );
          newStore.dispose();
          final backup = s.exportJournal();
          expect(
            backup.contains('widgetV2Personal') ||
                backup.contains('widgetV2Rooms'),
            false,
          );
        }

        await verify(true, true);
        await tap('personal');
        await verify(false, true);
        await tap('room', hitSwitch: true);
        await verify(false, false);
        await tap('personal', hitSwitch: true);
        await verify(true, false);
        await tap('room');
        await verify(true, true);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        s.dispose();
      },
    );
  }
}
