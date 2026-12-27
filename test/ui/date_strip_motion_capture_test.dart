import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/foundation/platform_transparency.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_folio_capture_test.dart' show Demo, pairs;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final destination = Platform.environment['JOURNAL_DATE_MOTION_CAPTURE'];
  setUpAll(() async {
    if (destination == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets('clean date strip motion · $platform $brightness', (t) async {
        expect(
          const String.fromEnvironment('JOURNAL_CLOCK'),
          '2026-12-22T08:08:00Z',
        );
        debugDefaultTargetPlatformOverride = platform;
        t.view.physicalSize = platform == TargetPlatform.iOS
            ? const Size(402, 874)
            : const Size(432, 970);
        t.view.devicePixelRatio = 1;
        t.view.padding = platform == TargetPlatform.iOS
            ? const FakeViewPadding(top: 24, bottom: 12)
            : const FakeViewPadding(top: 24, bottom: 24);
        t.view.viewPadding = t.view.padding;
        final messenger = t.binding.defaultBinaryMessenger;
        if (platform == TargetPlatform.iOS) {
          messenger.setMockMethodCallHandler(PlatformTransparency.channel, (
            call,
          ) async {
            expect(call.method, 'get');
            return false;
          });
        }
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            PlatformTransparency.channel,
            null,
          );
          debugDefaultTargetPlatformOverride = null;
          t.view.reset();
        });
        SharedPreferences.setMockInitialValues({
          'release.checked': journalNow().millisecondsSinceEpoch,
        });
        final store = await AppStore.load();
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..themeColor = 'default'
          ..autoRefresh = false
          ..haptics = false
          ..motion = 0;
        store.setThemeMode(brightness == Brightness.light ? 1 : 2);
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((b) => b.id == 'week1').profile,
        );
        store.setTransparency(1);
        final today = studyDay();
        for (var i = -10; i <= 14; i++) {
          final date = addDays(today, i);
          store.putSchedule(
            DaySchedule(
              date: date,
              group: '6312',
              fetchedAt: journalNow(),
              slots: pairs,
            ),
          );
        }
        store.saveGrade(
          Grade(
            id: 'demo-grade',
            subject: 'Бухгалтерский учёт',
            value: 10,
            date: today,
          ),
        );

        final root = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: root,
            child: JournalApp(store: store, repo: Demo(store)),
          ),
        );
        await t.pumpAndSettle();
        await t.tap(find.byType(NavigationDestination).at(1));
        await t.pumpAndSettle();
        final strip = find.byKey(const ValueKey('schedule-week-strip'));
        final original = t.getRect(strip);
        final out = Directory(
          '$destination/${platform.name}-${brightness.name}',
        )..createSync(recursive: true);
        int sequence = 0;
        Future<void> frame() async {
          expect(t.takeException(), isNull);
          expect(t.getRect(strip), original);
          final boundary =
              root.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final n = sequence++;
          await t.runAsync(() async {
            final picture = await boundary.toImage(pixelRatio: 1.5);
            try {
              final bytes = (await picture.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              File('${out.path}/${n.toString().padLeft(3, '0')}.png')
                  .writeAsBytesSync(bytes.buffer.asUint8List());
            } finally {
              picture.dispose();
            }
          });
        }

        Future<void> frames(int n) async {
          for (var i = 0; i < n; i++) {
            await t.pump(const Duration(microseconds: 16667));
            await frame();
          }
        }

        Finder calendar(DateTime date) => find
            .byWidgetPredicate(
              (w) => w is CalendarDate && sameDay(w.date, date),
            )
            .hitTestable();
        Future<void> select(DateTime date) async {
          await t.tap(calendar(date).first);
          await t.pump();
          await frame();
        }

        void checkSelected(DateTime date) {
          expect(t.widget<CalendarDate>(calendar(date).first).selected, isTrue);
        }

        checkSelected(today);
        await frame();
        await select(addDays(today, 1));
        await frames(42);
        checkSelected(addDays(today, 1));
        await select(addDays(today, 2));
        await frames(6);
        await select(today);
        await frames(42);
        checkSelected(today);
        var drag = await t.startGesture(t.getCenter(strip));
        for (var i = 0; i < 8; i++) {
          await drag.moveBy(const Offset(-44, 0));
          await frames(1);
        }
        await drag.up();
        await frames(38);
        // Rapid reversal through the real PageView, not a synthetic still.
        drag = await t.startGesture(t.getCenter(strip));
        for (var i = 0; i < 8; i++) {
          await drag.moveBy(const Offset(44, 0));
          await frames(1);
        }
        await drag.up();
        await frames(38);
        await t.pumpAndSettle();
        checkSelected(today);
        await frame();
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        store.dispose();
      }, skip: destination == null);
    }
  }
}
