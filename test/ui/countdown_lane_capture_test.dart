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
import 'package:journal/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_folio_capture_test.dart' show Demo, pairs;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final destination = Platform.environment['JOURNAL_CLOCK_LANE_CAPTURE'];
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
      testWidgets('Home clock lane · $platform $brightness', (t) async {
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
        addTearDown(() {
          t.view.reset();
          debugDefaultTargetPlatformOverride = null;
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
        final today = studyDay();
        final now = minskClock(journalNow());
        final minute = now.hour * 60 + now.minute;
        void endIn(int remaining) => store.setBellProfile(
          kBellWeek,
          BellProfile(
            slots: {
              1: const BellSlot(start: 500, end: 590),
              2: BellSlot(start: 620, end: minute + remaining),
              3: const BellSlot(start: 795, end: 875),
              4: const BellSlot(start: 885, end: 945),
            },
          ),
        );
        endIn(40);
        for (final day in [today, addDays(today, 1)]) {
          store.putSchedule(
            DaySchedule(
              date: day,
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
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: JournalApp(store: store, repo: Demo(store)),
          ),
        );
        await t.pumpAndSettle();
        final out = Directory(
          '$destination/${platform.name}-${brightness.name}',
        )..createSync(recursive: true);
        final digits = find.byKey(const ValueKey('home-timer-clock'));
        Future<void> frame(int n) async {
          expect(t.takeException(), isNull);
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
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

        expect(t.widget<Text>(digits).data, '40');
        final plain = t.getRect(digits);
        final timeline = find.byKey(const ValueKey('home-timeline-track'));
        final railY = t.getTopLeft(timeline).dy;
        await frame(0);
        endIn(100);
        await t.pump();
        for (var n = 1; n <= 60; n++) {
          await frame(n);
          expect(t.getTopLeft(timeline).dy, closeTo(railY, .01));
          await t.pump(const Duration(microseconds: 16667));
        }
        expect(t.widget<Text>(digits).data, '1:40');
        expect(t.getRect(digits).height, closeTo(plain.height, .1));
        expect(t.getRect(digits).left, closeTo(plain.left, .1));
        endIn(40);
        await t.pump();
        for (var n = 61; n <= 120; n++) {
          await frame(n);
          expect(t.getTopLeft(timeline).dy, closeTo(railY, .01));
          await t.pump(const Duration(microseconds: 16667));
        }
        await t.pumpAndSettle();
        expect(t.getRect(digits), plain);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        store.dispose();
      }, skip: destination == null);
    }
  }
}
