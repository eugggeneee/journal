import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/logic/widget_catalog_v2.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';
// Testing the order of writes requires controlling native persistence.
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _GatedPreferences extends InMemorySharedPreferencesStore {
  _GatedPreferences() : super.empty();
  String? target;
  Completer<bool>? request;

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == target) {
      final pending = request = Completer<bool>();
      if (!await pending.future) return false;
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  late WidgetSync sync;
  late _GatedPreferences prefs;
  final calls = <Map>[];

  setUp(() async {
    prefs = _GatedPreferences();
    SharedPreferencesStorePlatform.instance = prefs;
    SharedPreferences.resetStatic();
    store = await AppStore.load();
    store.settings
      ..onboarded = true
      ..group = '6312';
    store.saveTask(Task(id: 'task', text: 'PRIVATE-ONE', due: today()));
    await store.flushData();
    sync = WidgetSync();
    calls.clear();
  });

  tearDown(() async {
    sync.dispose();
    prefs.target = null;
    if (prefs.request case final pending? when !pending.isCompleted) {
      pending.complete(true);
    }
    await store.flushData();
    store.dispose();
    SharedPreferences.setMockInitialValues({});
    debugDefaultTargetPlatformOverride = null;
  });

  void install(FutureOr<bool> Function(Map<dynamic, dynamic>) accept) {
    addTearDown(sync.dispose);
    final messenger = binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
      expect(call.method, 'sync');
      final payload = call.arguments as Map;
      calls.add(payload);
      return await accept(payload);
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
    );
  }

  Future<void> flush([Duration elapsed = const Duration(milliseconds: 25)]) =>
      Future<void>.delayed(elapsed);

  Future<void> until(bool Function() condition) async {
    for (var i = 0; i < 200; i++) {
      if (condition()) return;
      await flush(const Duration(milliseconds: 10));
    }
    expect(condition(), true, reason: 'native acknowledgement timed out');
  }

  test(
    'a transient rejection retries the latest records automatically',
    () async {
      var accepted = false;
      install((_) => accepted);
      sync.schedule(store, immediate: true);
      await until(
        () => calls.length == 1 && WidgetSync.available.value == false,
      );
      expect(calls, hasLength(1));
      expect(WidgetSync.available.value, false);
      store.saveTask(Task(id: 'task', text: 'PRIVATE-TWO', due: today()));
      sync.schedule(store);
      accepted = true;
      await flush(const Duration(milliseconds: 300));
      expect(calls, hasLength(1));
      await until(
        () => calls.length == 2 && WidgetSync.available.value == true,
      );
      expect(calls, hasLength(2));
      expect(calls.last['home'], contains('PRIVATE-TWO'));
      expect(calls.last['home'], isNot(contains('PRIVATE-ONE')));
      expect(calls.last['lock'], isNot(contains('PRIVATE-TWO')));
      expect(WidgetSync.available.value, true);
    },
  );

  test(
    'privacy change immediately supersedes an obsolete native reply',
    () async {
      final first = Completer<bool>();
      install((_) => calls.length == 1 ? first.future : true);
      sync.schedule(store, immediate: true);
      await flush();
      expect(calls, hasLength(1));
      store.setWidgetDisclosure(personal: false);
      sync.schedule(store);
      await until(
        () => calls.length == 2 && WidgetSync.available.value == true,
      );
      // The hung old-epoch reply did not delay redaction. Its later error must
      // be consumed without downgrading the accepted current epoch.
      expect(calls, hasLength(2));
      first.completeError(StateError('obsolete'));
      await flush();
      expect(calls, hasLength(2));
      expect(calls.last['home'], isNot(contains('PRIVATE-ONE')));
      expect(calls.last['lock'], isNot(contains('PRIVATE-ONE')));
      expect(WidgetSync.available.value, true);
    },
  );

  test('same-epoch edits coalesce behind the native acknowledgement', () async {
    final first = Completer<bool>();
    install((_) => calls.length == 1 ? first.future : true);
    sync.schedule(store, immediate: true);
    await until(() => calls.length == 1);
    store.saveTask(Task(id: 'task', text: 'CURRENT-A', due: today()));
    sync.schedule(store, immediate: true);
    store.saveTask(Task(id: 'task', text: 'CURRENT-B', due: today()));
    sync.schedule(store, immediate: true);
    await flush(const Duration(milliseconds: 200));
    expect(calls, hasLength(1));
    first.complete(true);
    await until(() => calls.length == 2 && WidgetSync.available.value == true);
    expect(calls.last['home'], contains('CURRENT-B'));
    expect(calls.last['home'], isNot(contains('CURRENT-A')));
  });

  test(
    'tracking fence waits for ACK of latest same-epoch publication',
    () async {
      final previous = Completer<bool>(), current = Completer<bool>();
      install((_) => calls.length == 1 ? previous.future : current.future);
      sync.schedule(store, immediate: true);
      await until(() => calls.length == 1);
      store.saveTask(Task(id: 'task', text: 'CURRENT-A', due: today()));
      var done = false;
      final tracking = sync.ensureTrackingProjection(store).then((value) {
        done = true;
        return value;
      });
      await flush();
      expect(done, false);
      previous.complete(true);
      await until(() => calls.length == 2);
      expect(done, false);
      expect(calls.last['home'], contains('CURRENT-A'));
      current.complete(true);
      expect(await tracking, true);
    },
  );

  test('tracking fence is revoked by privacy epoch and late ACK', () async {
    final obsolete = Completer<bool>();
    install((_) => calls.length == 1 ? obsolete.future : true);
    final tracking = sync.ensureTrackingProjection(store);
    await until(() => calls.length == 1);
    store.setWidgetDisclosure(personal: false);
    sync.schedule(store, immediate: true);
    expect(await tracking, false);
    await until(() => calls.length == 2 && WidgetSync.available.value == true);
    obsolete.complete(true);
    await flush();
    expect(calls.last['home'], isNot(contains('PRIVATE-ONE')));
  });

  test(
    'tracking fence waits through restore and cancels on background',
    () async {
      final native = Completer<bool>();
      install((_) => native.future);
      sync.deferPublication(true);
      var done = false;
      final tracking = sync.ensureTrackingProjection(store).then((value) {
        done = true;
        return value;
      });
      await flush();
      expect(calls, isEmpty);
      expect(done, false);
      sync.deferPublication(false);
      sync.schedule(store, revalidate: true);
      await until(() => calls.length == 1);
      expect(done, false);
      sync.foreground(false);
      expect(await tracking, false);
      native.complete(true);
    },
  );

  testWidgets('disposing WidgetSync cancels the hung reply deadline', (
    t,
  ) async {
    // No real native acknowledgement is required to dispose the app safely.
    final reply = Completer<bool>();
    install((_) => reply.future);
    sync.schedule(store, immediate: true);
    await t.pump();
    expect(calls, hasLength(1));
    sync.dispose();
    // Flutter's pending-timer invariant independently detects an orphaned
    // timeout when this widget test ends. A late reply cannot mutate state.
    final before = WidgetSync.available.value;
    await t.pump();
    expect(reply.isCompleted, false);
    expect(WidgetSync.available.value, before);
    // Keep the unresolved native call past the widget-test invariant.
    addTearDown(() => reply.completeError(StateError('after dispose')));
  });

  test(
    'explicit reload survives rejection and foreground revalidation',
    () async {
      install((_) => calls.length != 2);
      sync.schedule(store, immediate: true);
      await flush();
      sync.retry(store);
      await flush();
      expect(calls.last['forceReload'], 'true');
      expect(WidgetSync.available.value, false);
      sync.foreground(false);
      await flush(const Duration(milliseconds: 750));
      expect(calls, hasLength(2));
      sync.foreground(true);
      sync.schedule(store, revalidate: true);
      await flush();
      expect(calls, hasLength(3));
      expect(calls.last['forceReload'], 'true');
      expect(WidgetSync.available.value, true);
    },
  );

  test(
    'the publication ordering stamp follows committed record persistence',
    () async {
      install((_) => true);
      prefs.target = 'flutter.data_v1';
      store.saveTask(Task(id: 'task', text: 'DURABLE', due: today()));
      sync.schedule(store, immediate: true);
      await flush();
      expect(prefs.request, isNotNull);
      expect(calls, isEmpty);
      prefs.target = null;
      prefs.request!.complete(true);
      await until(() => calls.isNotEmpty && WidgetSync.available.value == true);
      expect(calls, hasLength(1));
      expect(calls.single['home'], contains('DURABLE'));
    },
  );

  test(
    'failed privacy persistence blocks success until durable retry',
    () async {
      install((_) => true);
      sync.schedule(store, immediate: true);
      await flush();
      prefs.target = 'flutter.widgetV2Personal';
      store.setWidgetDisclosure(personal: false);
      sync.schedule(store);
      await flush();
      expect(calls, hasLength(1));
      expect(prefs.request, isNotNull);
      prefs.request!.complete(false);
      await flush();
      // A retry of the latest intended gate is still outstanding.
      expect(calls, hasLength(1));
      expect(prefs.request!.isCompleted, isFalse);
      prefs.target = null;
      prefs.request!.complete(true);
      await until(
        () => calls.length == 2 && WidgetSync.available.value == true,
      );
      expect(calls, hasLength(2));
      expect(calls.last['home'], isNot(contains('PRIVATE-ONE')));
    },
  );

  test('successful new schedule clears an old cached warning', () async {
    install((_) => true);
    final day = studyDay();
    DaySchedule schedule(String name, DateTime fetchedAt) => DaySchedule(
      date: day,
      group: '6312',
      fetchedAt: fetchedAt,
      slots: [
        LessonSlot(
          number: 1,
          entries: [
            LessonEntry(subject: name, room: '101', teacher: 'Teacher'),
          ],
        ),
      ],
    );
    final instant = journalNow();
    store.putSchedule(
      schedule('OLD', instant.subtract(const Duration(minutes: 5))),
    );
    sync.observe(
      store,
      store.settings.group,
      store.widgetEpoch,
      day,
      const DayState(DayStatus.offline, fromCache: true, note: 'cached'),
    );
    await until(() => calls.isNotEmpty && WidgetSync.available.value == true);
    Map fact() => jsonDecode(calls.last['home'])['days'][ymd(day)] as Map;
    expect(fact()['warning'], 'offline');
    sync.deferPublication(true);
    store.putSchedule(schedule('VERIFIED', instant));
    sync.schedule(store, immediate: true);
    await flush();
    expect(calls, hasLength(1));
    sync.deferPublication(false);
    sync.schedule(store, revalidate: true);
    await until(() => calls.length == 2 && WidgetSync.available.value == true);
    expect(calls, hasLength(2));
    expect(fact()['status'], 'scheduled');
    expect(fact()['warning'], isNull);
    expect(calls.last['home'], contains('VERIFIED'));
  });

  test(
    'provisional rest re-evaluates the deadline and does not invent an archive',
    () {
      final target = DateTime(2026, 12, 31);
      final previous = addDays(target, -1);
      const provisional = DayState(
        DayStatus.dayOff,
        reason: RestReason.possible,
      );
      Map fact(DateTime now, DayState state) {
        final snapshot = JournalWidgetSnapshot.build(
          store,
          now,
          policy: (personal: true, rooms: true),
          states: {ymd(target): state},
        );
        return (snapshot.home['days'] as Map)[ymd(target)] as Map;
      }

      final before = fact(minskInstant(previous, 800), provisional);
      expect(before['status'], 'notPublished');
      expect(before['reason'], isNull);
      expect(
        fact(minskInstant(previous, 900), provisional)['reason'],
        'possible',
      );
      expect(
        fact(minskInstant(previous, 961), provisional)['reason'],
        'deadline',
      );
      expect(
        fact(minskInstant(addDays(target, 1), 600), provisional)['status'],
        'archiveUnavailable',
      );
      expect(
        fact(
          minskInstant(previous, 800),
          const DayState(DayStatus.dayOff),
        )['status'],
        'empty',
      );
    },
  );
}
