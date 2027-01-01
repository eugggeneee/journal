import 'dart:async';

import 'package:flutter/foundation.dart'
    show TargetPlatform, debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/lesson_tracking_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2026, 12, 23);
  late DateTime now;
  late AppStore store;
  late ScheduleRepo repo;
  late LessonTrackingBridge bridge;
  late List<MethodCall> sent;
  Completer<bool>? hold;
  void seed() => store.putSchedule(
    DaySchedule(
      date: day,
      group: '6312',
      fetchedAt: now,
      slots: const [
        LessonSlot(
          number: 2,
          entries: [
            LessonEntry(
              subject: 'Private subject',
              room: '101',
              teacher: 'Private name',
            ),
          ],
        ),
      ],
    ),
    memoryOnly: true,
  );
  final epochOnly = () => {'epoch': store.watchGeneration};
  Map last() => sent.last.arguments as Map;
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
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
    now = minskInstant(day, 630);
    seed();
    repo = ScheduleRepo(store, clock: () => now);
    bridge = LessonTrackingBridge(store, repo);
    sent = [];
    hold = null;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      LessonTrackingBridge.channel,
      (call) async {
        sent.add(call);
        return hold?.future ?? true;
      },
    );
  });
  tearDown(() {
    if (hold case final pending? when !pending.isCompleted)
      pending.complete(false);
    bridge.dispose();
    store.dispose();
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      LessonTrackingBridge.channel,
      null,
    );
    debugDefaultTargetPlatformOverride = null;
  });
  test('foreground publishes only seven integers; explicit prepare never starts an activity', () async {
    expect(await bridge.prepare(), isFalse);
    expect(sent, isEmpty);
    bridge.foreground(true);
    expect(await bridge.prepare(), isTrue);
    expect(last(), {
      'epoch': store.watchGeneration,
      'number': 2,
      'startMs': minskInstant(day, 620).millisecondsSinceEpoch,
      'segmentStartMs': minskInstant(day, 620).millisecondsSinceEpoch,
      'segmentEndMs': minskInstant(day, 650).millisecondsSinceEpoch,
      'endMs': minskInstant(day, 700).millisecondsSinceEpoch,
      'verifiedAtMs': now.millisecondsSinceEpoch,
    });
    expect(sent.every((c) => c.method == 'syncTracking'), isTrue);
    bridge.foreground(false);
    final previous = sent.length;
    expect(await bridge.prepare(), isFalse);
    expect(sent.length, previous);
  });
  test('pending verification, negative/ambiguous results and known-stale cache do not resurrect a session', () async {
    bridge.foreground(true);
    expect(await bridge.prepare(), isTrue);
    void observed(DayState? state) =>
        repo.onCurrentDayChanged!('6312', store.watchGeneration, day, state);
    observed(null);
    now = now.add(const Duration(seconds: 1));
    seed();
    expect(await bridge.prepare(), isFalse);
    expect(last(), epochOnly());
    observed(const DayState(DayStatus.error, note: 'failed'));
    observed(
      DayState(
        DayStatus.ok,
        fromCache: true,
        schedule: store.cachedSchedule('6312', day),
      ),
    );
    expect(await bridge.prepare(), isFalse);
    observed(
      DayState(DayStatus.ok, schedule: store.cachedSchedule('6312', day)),
    );
    expect(await bridge.prepare(), isTrue);
    now = minskInstant(day, 650);
    expect(await bridge.prepare(), isFalse);
    expect(last(), epochOnly());
    now = minskInstant(day, 660);
    seed();
    expect(await bridge.prepare(), isTrue);
    expect(last()['segmentStartMs'], now.millisecondsSinceEpoch);
    now = now.add(const Duration(minutes: 20));
    expect(await bridge.prepare(), isFalse);
    expect(last(), epochOnly());
  });
  test('background may only extend an active mobile segment after a verified check', () async {
    final verified = store.cachedSchedule('6312', day)!;
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    store.setAlerts(check: true);
    expect(
      await LessonTrackingBridge.refreshActiveLesson(store, verified, now),
      isFalse,
    );
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    expect(
      await LessonTrackingBridge.refreshActiveLesson(
        store,
        verified,
        now.add(const Duration(minutes: 20)),
      ),
      isFalse,
    );
    expect(sent, isEmpty);
    expect(
      await LessonTrackingBridge.refreshActiveLesson(store, verified, now),
      isTrue,
    );
    expect(sent.single.method, 'refreshActiveTracking');
    expect(last().keys.toSet(), {
      'epoch',
      'number',
      'startMs',
      'segmentStartMs',
      'segmentEndMs',
      'endMs',
      'verifiedAtMs',
    });
    expect(last().values.every((v) => v is int), isTrue);
    store.setAlerts(check: false);
    expect(
      await LessonTrackingBridge.refreshActiveLesson(store, verified, now),
      isFalse,
    );
    expect(sent.length, 1);
  });

  test(
    'late positive reply after losing foreground cannot enable a tap',
    () async {
      bridge.foreground(true);
      expect(await bridge.prepare(), isTrue);
      final ack = hold = Completer<bool>();
      final waiting = bridge.prepare();
      bridge.foreground(false);
      // Cancellation must not depend on a hung native handler returning.
      expect(await waiting, isFalse);
      ack.complete(true);
      expect(sent.every((c) => c.method == 'syncTracking'), isTrue);
    },
  );
}
