import 'dart:async';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/app/widget_tracking.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final date = DateTime(2026, 12, 23);
const slot = LessonSlot(
  number: 2,
  entries: [LessonEntry(subject: 'Курс', room: 'А101', teacher: 'Педагог')],
);
final start = find.byKey(const ValueKey('widget-start-tracking'));
final stop = find.byKey(const ValueKey('widget-stop-tracking'));
void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform: no automatic activity; real tap and four anonymous boundary fields; stop',
      (t) async {
        final f = await _Mount.make(t, platform: platform);
        expect(start, findsOneWidget);
        expect(f.writes, isEmpty);
        await t.tap(start);
        await t.pumpAndSettle();
        expect(f.writes.single.method, 'trackNow');
        expect(f.writes.single.arguments, {
          'epoch': f.store.widgetEpoch,
          'number': 2,
          'startMs': minskInstant(date, 620).millisecondsSinceEpoch,
          'endMs': minskInstant(date, 700).millisecondsSinceEpoch,
        });
        expect(stop, findsOneWidget);
        await t.tap(stop);
        await t.pumpAndSettle();
        expect(f.writes.map((e) => e.method), ['trackNow', 'stopTracking']);
        expect(f.writes.last.arguments, isNull);
        await f.end();
      },
    );
  }
  testWidgets(
    'unsupported, malformed or missing capability creates no fake control',
    (t) async {
      final f = await _Mount.make(t, supported: false);
      expect(start, findsNothing);
      expect(stop, findsNothing);
      expect(f.writes, isEmpty);
      f.bad = true;
      await f.render(
        LessonTrackingButton(
          key: const ValueKey('again'),
          date: date,
          slot: slot,
        ),
      );
      expect(start, findsNothing);
      expect(f.writes, isEmpty);
      await f.end();
    },
  );
  testWidgets(
    'a break, group race, revised slot or stale data do not start an activity',
    (t) async {
      final f = await _Mount.make(t);
      expect(start, findsOneWidget);
      final wait = f.statusWait = Completer<Object?>();
      await t.tap(start);
      await t.pump();
      f.now = minskInstant(date, 650);
      wait.complete({'supported': true, 'active': false});
      await t.pumpAndSettle();
      expect(f.writes, isEmpty);
      expect(start, findsNothing);
      f.now = minskInstant(date, 660);
      f.statusWait = null;
      f.seed();
      await f.render(
        LessonTrackingButton(
          key: const ValueKey('live'),
          date: date,
          slot: slot,
        ),
      );
      expect(start, findsOneWidget);
      final wait2 = f.statusWait = Completer<Object?>();
      await t.tap(start);
      await t.pump();
      f.store.settings.group = '6399';
      wait2.complete({'supported': true, 'active': false});
      await t.pumpAndSettle();
      expect(f.writes, isEmpty);
      expect(start, findsNothing);
      await f.end();
    },
  );
  testWidgets(
    'settings offers stop only for an active session and never starts one',
    (t) async {
      final f = await _Mount.make(t, settings: true);
      expect(start, findsNothing);
      expect(stop, findsNothing);
      f.active = true;
      await f.render(const WidgetTrackingStatus(key: ValueKey('activity')));
      expect(stop, findsOneWidget);
      await t.tap(stop);
      await t.pumpAndSettle();
      expect(f.writes.map((e) => e.method), ['stopTracking']);
      expect(start, findsNothing);
      expect(stop, findsNothing);
      await f.end();
    },
  );
  testWidgets(
    'inactive, past, stale and changed source do not even request start',
    (t) async {
      final f = await _Mount.make(t);
      f.now = minskInstant(date, 650);
      await f.render(
        LessonTrackingButton(
          key: const ValueKey('pause'),
          date: date,
          slot: slot,
        ),
      );
      expect(start, findsNothing);
      f.now = minskInstant(date, 665);
      await f.render(
        LessonTrackingButton(
          key: const ValueKey('outdated'),
          date: date,
          slot: slot,
        ),
      );
      expect(start, findsNothing);
      f.seed();
      const wrong = LessonSlot(
        number: 2,
        entries: [LessonEntry(subject: 'Другой', room: '', teacher: '')],
      );
      await f.render(
        LessonTrackingButton(
          key: const ValueKey('wrong'),
          date: date,
          slot: wrong,
        ),
      );
      expect(start, findsNothing);
      await f.render(
        LessonTrackingButton(
          key: const ValueKey('yesterday'),
          date: addDays(date, -1),
          slot: slot,
        ),
      );
      expect(start, findsNothing);
      expect(f.writes, isEmpty);
      await f.end();
    },
  );
}

// DateTime isn't const: use the actual fixture for every host control.
class _Mount {
  _Mount(this.t, this.store, this.supported);
  final WidgetTester t;
  final AppStore store;
  bool supported, active = false, bad = false;
  Completer<Object?>? statusWait;
  DateTime now = minskInstant(date, 630);
  late final repo = ScheduleRepo(store, clock: () => now);
  final writes = <MethodCall>[];
  static Future<_Mount> make(
    WidgetTester t, {
    TargetPlatform platform = TargetPlatform.android,
    bool supported = true,
    bool settings = false,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final f = _Mount(t, store, supported);
    store.settings
      ..group = '6312'
      ..onboarded = true;
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          2: BellSlot(start: 620, end: 700, breakStart: 650, breakEnd: 660),
        },
      ),
    );
    f.seed();
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      WidgetSync.channel,
      (c) async {
        if (c.method == 'trackingStatus') {
          if (f.statusWait case final w?) return w.future;
          return f.bad
              ? {'supported': 'yes', 'active': 0}
              : {'supported': f.supported, 'active': f.active};
        }
        f.writes.add(c);
        if (c.method == 'trackNow') {
          f.active = true;
          return true;
        }
        if (c.method == 'stopTracking') {
          f.active = false;
          return true;
        }
        return false;
      },
    );
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        WidgetSync.channel,
        null,
      );
      store.dispose();
    });
    await f.render(
      settings
          ? const WidgetTrackingStatus()
          : LessonTrackingButton(date: date, slot: slot),
    );
    return f;
  }

  void seed() => store.putSchedule(
    DaySchedule(date: date, group: '6312', fetchedAt: now, slots: [slot]),
    memoryOnly: true,
  );
  Future<void> render(Widget w) async {
    await t.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          repo: repo,
          child: Scaffold(body: w),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> end() async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
    debugDefaultTargetPlatformOverride = null;
  }
}
