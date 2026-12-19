import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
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
        case 'pendingNotificationRequests':
          return [];
        case 'zonedSchedule':
          shown.add(call);
          return null;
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

  for (final changeGroup in [true, false]) {
    testWidgets(
      'Изменение настроек во время инициализации не включает доставку, группа=$changeGroup',
      (tester) async {
        foreground.setAlerts(check: true, lessons: true);
        final sync = NotificationSync(foreground);
        addTearDown(sync.dispose);
        final before = foreground.watchGeneration;
        initialize = Completer<bool>();
        sync.start();
        await tester.pump();
        if (changeGroup) {
          foreground.setGroup('0001');
          expect(foreground.watchGeneration, isNot(before));
        }
        foreground.disableAlerts();
        initialize!.complete(true);
        await tester.pump();
        expect(foreground.checkSchedule, isTrue);
        expect(sync.status, AlertStatus.off);
        expect(shown, isEmpty);
      },
    );
  }
}
