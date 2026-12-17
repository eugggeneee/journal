import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/app/notification_sync.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late AppStore foreground;
  late List<MethodCall> shown;
  Completer<bool>? initialize;

  setUp(() async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferences.setMockInitialValues({});
    foreground = await AppStore.load();
    foreground.settings.group = '0000';
    foreground.settings.onboarded = true;
    shown = [];
    initialize = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      switch (call.method) {
        case 'initialize':
          final barrier = initialize;
          return barrier == null ? true : await barrier.future;
        case 'areNotificationsEnabled':
          return true;
        case 'cancel':
          return null;
        case 'show':
          shown.add(call);
          return null;
        default:
          return null;
      }
    });
  });
  tearDown(() {
    foreground.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets(
    'A schedule event cannot acquire a new watch generation during plugin initialization',
    (tester) async {
      foreground.setAlerts(check: true);
      final sync = NotificationSync(foreground);
      addTearDown(sync.dispose);
      final before = foreground.watchGeneration;
      initialize = Completer<bool>();
      final oldEvent = sync.publish((
        id: 5,
        day: addDays(minskClock(journalNow()), 1),
        changed: false,
        count: 2,
      ));
      await tester.pump();
      foreground.setGroup('0001');
      expect(foreground.settings.group, '0001');
      // Observe the state after the real public group setter, not test prefs edits.
      expect(foreground.watchGeneration, isNot(before));
      initialize!.complete(true);
      await oldEvent;
      await tester.pump();
      expect(
        shown,
        isEmpty,
        reason: 'an old-group publication must not be relabelled as a new-group alert',
      );
    },
  );

  testWidgets(
    'A publication disabled while a native initialization call is in flight must not be submitted',
    (tester) async {
      foreground.setAlerts(check: true);
      final sync = NotificationSync(foreground);
      addTearDown(sync.dispose);
      initialize = Completer<bool>();
      final oldEvent = sync.publish((
        id: 8,
        day: addDays(minskClock(journalNow()), 1),
        changed: false,
        count: 3,
      ));
      await tester.pump();
      foreground.setAlerts(published: false, changes: true);
      expect(foreground.publishedAlerts, isFalse);
      initialize!.complete(true);
      await oldEvent;
      await tester.pump();
      expect(
        shown,
        isEmpty,
        reason:
            'the current event-category switch must be respected before OS I/O',
      );
    },
  );
}
