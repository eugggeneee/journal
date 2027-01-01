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
import 'package:journal/ui/app/lesson_tracking_bridge.dart';
import 'package:journal/ui/app/lesson_tracking.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final date = DateTime(2026, 12, 23);
const slot = LessonSlot(
  number: 2,
  entries: [LessonEntry(subject: 'Курс', room: 'А101', teacher: 'Педагог')],
);
final start = find.byKey(const ValueKey('lesson-start-tracking'));
final stop = find.byKey(const ValueKey('lesson-stop-tracking'));
void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets(
      '$platform: no automatic activity; real tap and seven anonymous boundary fields; stop',
      (t) async {
        final f = await _Mount.make(t, platform: platform);
        expect(start, findsOneWidget);
        expect(f.writes, isEmpty);
        await t.tap(start);
        await t.pumpAndSettle();
        expect(f.writes.single.method, 'trackNow');
        expect(f.writes.single.arguments, {
          'epoch': f.store.watchGeneration,
          'number': 2,
          'verifiedAtMs': f.store
              .cachedSchedule('6312', date)!
              .fetchedAt
              .millisecondsSinceEpoch,
          'startMs': minskInstant(date, 620).millisecondsSinceEpoch,
          'endMs': minskInstant(date, 700).millisecondsSinceEpoch,
          'segmentStartMs': minskInstant(date, 620).millisecondsSinceEpoch,
          'segmentEndMs': minskInstant(date, 650).millisecondsSinceEpoch,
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
  testWidgets('start in the second half uses the actual final bell', (t) async {
    final f = await _Mount.make(t, instant: minskInstant(date, 660));
    await t.tap(start);
    await t.pumpAndSettle();
    expect(f.writes.single.method, 'trackNow');
    expect(f.writes.single.arguments, {
      'epoch': f.store.watchGeneration,
      'number': 2,
      'verifiedAtMs': f.store
          .cachedSchedule('6312', date)!
          .fetchedAt
          .millisecondsSinceEpoch,
      'startMs': minskInstant(date, 620).millisecondsSinceEpoch,
      'endMs': minskInstant(date, 700).millisecondsSinceEpoch,
      'segmentStartMs': minskInstant(date, 660).millisecondsSinceEpoch,
      'segmentEndMs': minskInstant(date, 700).millisecondsSinceEpoch,
    });
    await f.end();
  });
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
  testWidgets('a fresh schedule before the bell re-arms exact start', (
    t,
  ) async {
    final f = await _Mount.make(
      t,
      instant: minskInstant(date, 619).add(const Duration(seconds: 59)),
      cacheAge: const Duration(minutes: 25),
    );
    expect(start, findsNothing);
    f.seed();
    await t.pumpAndSettle();
    expect(start, findsNothing);
    f.now = minskInstant(date, 620);
    await t.pump(const Duration(seconds: 1));
    await t.pumpAndSettle();
    expect(start, findsOneWidget);
    f.now = minskInstant(date, 650);
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(start, findsNothing);
    expect(f.writes, isEmpty);
    await f.end();
  });

  testWidgets(
    'start waits for current publication ACK and double taps coalesce',
    (t) async {
      final f = await _Mount.make(t);
      final ack = f.prepareWait = Completer<bool>();
      await t.tap(start);
      await t.pump();
      expect(f.prepareCalls, 1);
      expect(f.writes, isEmpty);
      await t.tap(start);
      await t.pump();
      expect(f.prepareCalls, 1);
      expect(f.writes, isEmpty);
      ack.complete(true);
      await t.pumpAndSettle();
      expect(f.writes.map((e) => e.method), ['trackNow']);
      expect(stop, findsOneWidget);
      await f.end();
    },
  );

  testWidgets('rejected publication and a changed lesson half cannot start', (
    t,
  ) async {
    final f = await _Mount.make(t, instant: minskInstant(date, 649));
    final rejected = f.prepareWait = Completer<bool>();
    await t.tap(start);
    await t.pump();
    rejected.complete(false);
    await t.pumpAndSettle();
    expect(f.writes, isEmpty);
    final accepted = f.prepareWait = Completer<bool>();
    await t.tap(start);
    await t.pump();
    f.now = minskInstant(date, 660);
    f.seed();
    await t.pump();
    accepted.complete(true);
    await t.pumpAndSettle();
    expect(f.writes, isEmpty);
    expect(start, findsOneWidget);
    await f.end();
  });

  testWidgets('pause and resume revoke an in-flight opt-in', (t) async {
    final f = await _Mount.make(t);
    final ack = f.prepareWait = Completer<bool>();
    await t.tap(start);
    await t.pump();
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    await t.pump();
    expect(start, findsNothing);
    t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await t.pumpAndSettle();
    ack.complete(true);
    await t.pumpAndSettle();
    expect(f.writes, isEmpty);
    expect(start, findsOneWidget);
    await f.end();
  });

  testWidgets('covering the lesson sheet revokes an in-flight opt-in', (
    t,
  ) async {
    final f = await _Mount.make(t);
    final ack = f.prepareWait = Completer<bool>();
    final context = t.element(start);
    await t.tap(start);
    await t.pump();
    final dialog = showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Проверка'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Закрыть'),
          ),
        ],
      ),
    );
    await t.pumpAndSettle();
    ack.complete(true);
    await t.pumpAndSettle();
    expect(f.writes, isEmpty);
    await t.tap(find.text('Закрыть'));
    await t.pumpAndSettle();
    await dialog;
    expect(start, findsOneWidget);
    await f.end();
  });

  testWidgets(
    'command timeout means unknown, not a second start or fake stop',
    (t) async {
      final f = await _Mount.make(t);
      final first = f.commandWait = Completer<bool>();
      await t.tap(start);
      await t.pump();
      expect(f.writes.map((e) => e.method), ['trackNow']);
      f.now = f.now.add(const Duration(seconds: 12));
      await t.pump(const Duration(seconds: 12));
      await t.pumpAndSettle();
      expect(f.writes.map((e) => e.method), ['trackNow']);
      expect(start, findsOneWidget);
      expect(stop, findsNothing);
      f.commandWait = null;
      first.complete(true); // OS may have accepted the timed-out request later.
      await t.pumpAndSettle();
      f.now = f.now.add(const Duration(minutes: 1));
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(stop, findsOneWidget);
      final second = f.commandWait = Completer<bool>();
      await t.tap(stop);
      await t.pump();
      f.now = f.now.add(const Duration(seconds: 12));
      await t.pump(const Duration(seconds: 12));
      await t.pumpAndSettle();
      expect(f.writes.map((e) => e.method), ['trackNow', 'stopTracking']);
      expect(stop, findsOneWidget); // actual OS state is still active
      f.commandWait = null;
      second.complete(true);
      await t.pumpAndSettle();
      f.now = f.now.add(const Duration(minutes: 1));
      await t.pump(const Duration(seconds: 5));
      await t.pumpAndSettle();
      expect(start, findsOneWidget);
      expect(f.writes.map((e) => e.method), ['trackNow', 'stopTracking']);
      await f.end();
    },
  );

  testWidgets('hung native status recovers and late replies are ignored', (
    t,
  ) async {
    final f = await _Mount.make(t);
    final lateReply = f.statusWait = Completer<Object?>();
    await f.render(
      LessonTrackingButton(
        key: const ValueKey('timeout'),
        date: date,
        slot: slot,
      ),
    );
    expect(start, findsNothing);
    await t.pump(const Duration(seconds: 12));
    await t.pumpAndSettle();
    expect(start, findsNothing);
    f.statusWait = null;
    lateReply.complete({'supported': true, 'active': true});
    await t.pumpAndSettle();
    expect(stop, findsNothing);
    f.now = f.now.add(const Duration(seconds: 5));
    await t.pump(const Duration(seconds: 5));
    await t.pumpAndSettle();
    expect(start, findsOneWidget);
    expect(f.writes, isEmpty);
    await f.end();
  });

  testWidgets(
    'settings offers stop only for an active session and never starts one',
    (t) async {
      final f = await _Mount.make(t, settings: true);
      expect(start, findsNothing);
      expect(stop, findsNothing);
      f.active = true;
      await f.render(const LessonTrackingStatus(key: ValueKey('activity')));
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
  Completer<bool>? prepareWait, commandWait;
  int prepareCalls = 0;
  DateTime now = minskInstant(date, 630);
  late final repo = ScheduleRepo(store, clock: () => now);
  final writes = <MethodCall>[];
  static Future<_Mount> make(
    WidgetTester t, {
    TargetPlatform platform = TargetPlatform.android,
    bool supported = true,
    bool settings = false,
    DateTime? instant,
    Duration cacheAge = Duration.zero,
  }) async {
    debugDefaultTargetPlatformOverride = platform;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final f = _Mount(t, store, supported);
    if (instant != null) f.now = instant;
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
    f.seed(age: cacheAge);
    t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      LessonTrackingBridge.channel,
      (c) async {
        if (c.method == 'trackingStatus') {
          if (f.statusWait case final w?) return w.future;
          return f.bad
              ? {'supported': 'yes', 'active': 0}
              : {'supported': f.supported, 'active': f.active};
        }
        f.writes.add(c);
        if (c.method == 'trackNow' || c.method == 'stopTracking') {
          final accepted = await (f.commandWait?.future ?? Future.value(true));
          if (accepted) f.active = c.method == 'trackNow';
          return accepted;
        }
        return false;
      },
    );
    addTearDown(() {
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        LessonTrackingBridge.channel,
        null,
      );
      store.dispose();
    });
    await f.render(
      settings
          ? const LessonTrackingStatus()
          : LessonTrackingButton(date: date, slot: slot),
    );
    return f;
  }

  void seed({Duration age = Duration.zero}) => store.putSchedule(
    DaySchedule(
      date: date,
      group: '6312',
      fetchedAt: now.subtract(age),
      slots: [slot],
    ),
    memoryOnly: true,
  );
  Future<void> render(Widget w) async {
    await t.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          repo: repo,
          prepareTracking: () async {
            prepareCalls++;
            return await (prepareWait?.future ?? Future.value(true));
          },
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
