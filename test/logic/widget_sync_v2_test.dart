import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore s;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    s = await AppStore.load();
    s.settings.onboarded = true;
    s.settings.group = '6312';
    s.saveTask(Task(id: 'never-send-id', text: 'PRIVATE-ONE', due: today()));
    await s.flushData();
  });
  tearDown(() async {
    await s.flushData();
    s.dispose();
    debugDefaultTargetPlatformOverride = null;
  });
  testWidgets(
    'foreground atomic sync rejects missing native acceptance then retries without v1 payload',
    (t) async {
      final s2 = WidgetSync();
      addTearDown(s2.dispose);
      final calls = <Map>[];
      bool ok = false;
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        WidgetSync.channel,
        (c) async {
          expect(c.method, 'sync');
          calls.add(c.arguments as Map);
          return ok;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          WidgetSync.channel,
          null,
        ),
      );
      s2.schedule(s, immediate: true);
      await t.pump();
      expect(WidgetSync.available.value, false);
      ok = true;
      s2.retry(s);
      await t.pump();
      expect(WidgetSync.available.value, true);
      final payload = calls.last;
      expect(payload.keys.toSet(), {'home', 'lock', 'config', 'forceReload'});
      expect(payload['forceReload'], 'true');
      expect(payload['home'], contains('PRIVATE-ONE'));
      expect(payload['lock'], isNot(contains('PRIVATE-ONE')));
      expect(jsonDecode(payload['home'])['schema'], 2);
      expect(jsonDecode(payload['home']).containsKey('frames'), false);
      s2.schedule(s, immediate: true);
      await t.pump();
      expect(calls.length, 2);
      await t.runAsync(() async {
        s.setWidgetDisclosure(personal: false);
        s2.schedule(s);
        // Durable preferences and native acknowledgement are asynchronous.
        for (var i = 0; calls.length < 3 && i < 100; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(calls.length, 3);
      expect(calls.last['home'], isNot(contains('PRIVATE-ONE')));
      s.saveTask(Task(id: 'new', text: 'PRIVATE-TWO', due: today()));
      s2.schedule(s, immediate: true);
      await t.pump();
      expect(calls.length, 3);
      expect(s2.encodedSnapshots, 3);
    },
  );
  testWidgets(
    'resume rechecks unchanged native storage and explicit retry forces a reload',
    (t) async {
      final sync = WidgetSync();
      addTearDown(sync.dispose);
      final calls = <Map>[];
      bool nativeAvailable = true;
      final messenger = t.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
        expect(call.method, 'sync');
        calls.add(call.arguments as Map);
        return nativeAvailable;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
      );
      sync.schedule(s, immediate: true);
      await t.pump();
      expect(WidgetSync.available.value, true);
      sync.schedule(s, immediate: true);
      await t.pump();
      expect(calls, hasLength(1));
      nativeAvailable = false;
      sync.schedule(s, revalidate: true);
      await t.pump();
      expect(calls, hasLength(2));
      expect(calls.last.containsKey('forceReload'), false);
      expect(WidgetSync.available.value, false);
      nativeAvailable = true;
      sync.retry(s);
      await t.pump();
      expect(WidgetSync.available.value, true);
      expect(calls, hasLength(3));
      expect(calls.last['forceReload'], 'true');
      sync.schedule(s, immediate: true);
      await t.pump();
      expect(calls, hasLength(3));
    },
  );
  testWidgets('a changed native failure refreshes the visible diagnosis', (
    t,
  ) async {
    final sync = WidgetSync();
    addTearDown(sync.dispose);
    var failure = 'group';
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
      throw PlatformException(code: failure);
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
    );
    final reasons = <String?>[];
    void listener() => reasons.add(WidgetSync.failure);
    WidgetSync.available.addListener(listener);
    addTearDown(() => WidgetSync.available.removeListener(listener));
    sync.schedule(s, immediate: true);
    await t.pump();
    expect(WidgetSync.available.value, false);
    failure = 'extension';
    sync.schedule(s, revalidate: true);
    await t.pump();
    expect(WidgetSync.available.value, false);
    expect(reasons.last, 'extension');
  });

  testWidgets(
    'background result cannot resurrect records after a privacy or group change',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        final old = await AppStore.load();
        addTearDown(old.dispose);
        await WidgetSync.writeBackground(old, publicationTickUs: 12345);
        final prefs = await SharedPreferences.getInstance();
        final envelope = jsonDecode(prefs.getString('widgetV2Background')!);
        expect(envelope['home'], contains('PRIVATE-ONE'));
        expect(envelope['lock'], isNot(contains('PRIVATE-ONE')));
        expect(envelope['config'], '{}');
        expect(jsonDecode(envelope['home'])['publicationTickUs'], 12345);
        expect(jsonDecode(envelope['lock'])['publicationTickUs'], 12345);
        final key = ymd(studyDay());
        await WidgetSync.writeBackground(
          old,
          states: {key: const DayState(DayStatus.offline)},
        );
        final warning = jsonDecode(prefs.getString('widgetV2Background')!);
        expect(jsonDecode(warning['lock'])['days'][key]['status'], 'offline');
        s.setWidgetDisclosure(personal: false);
        await WidgetSync.writeBackground(old);
        expect(prefs.containsKey('widgetV2Background'), false);
        await WidgetSync.writeBackground(s);
        expect(
          prefs.getString('widgetV2Background'),
          isNot(contains('PRIVATE-ONE')),
        );
        s.setGroup('NEW');
        await WidgetSync.writeBackground(old);
        expect(prefs.containsKey('widgetV2Background'), false);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
  testWidgets(
    'reported backend loading/negative states reach the day; results from another group are ignored',
    (t) async {
      final sync = WidgetSync();
      addTearDown(sync.dispose);
      final calls = <Map>[];
      t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        WidgetSync.channel,
        (c) async {
          calls.add(jsonDecode((c.arguments as Map)['home']));
          return true;
        },
      );
      addTearDown(
        () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          WidgetSync.channel,
          null,
        ),
      );
      final date = studyDay(), id = ymd(date);
      sync.observe(s, s.settings.group, s.widgetEpoch, date, null);
      await t.pump(const Duration(milliseconds: 151));
      expect(calls.last['days'][id]['loading'], true);
      sync.observe(
        s,
        s.settings.group,
        s.widgetEpoch,
        date,
        const DayState(DayStatus.offline),
      );
      await t.pump(const Duration(milliseconds: 151));
      expect(calls.last['days'][id]['loading'], isNull);
      expect(calls.last['days'][id]['status'], 'offline');
      final n = calls.length;
      sync.observe(
        s,
        'OTHER',
        s.widgetEpoch,
        date,
        const DayState(DayStatus.noGroup),
      );
      await t.pump(const Duration(milliseconds: 151));
      expect(calls.length, n);
    },
  );
  testWidgets(
    'iOS receives protected config and separate redacted JSON even via background engine',
    (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        int count = 0;
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          WidgetSync.channel,
          (c) async {
            expect(c.method, 'sync');
            final p = c.arguments as Map;
            expect(jsonDecode(p['config'])['group'], '6312');
            expect(p['publicationTickUs'], '12345');
            expect(jsonDecode(p['lock'])['scope'], 'lock');
            expect(p['lock'], isNot(contains('6312')));
            count++;
            return true;
          },
        );
        addTearDown(
          () => t.binding.defaultBinaryMessenger.setMockMethodCallHandler(
            WidgetSync.channel,
            null,
          ),
        );
        await WidgetSync.writeBackground(s, publicationTickUs: 12345);
        expect(count, 1);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );
}
