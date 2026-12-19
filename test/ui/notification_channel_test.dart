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

  testWidgets(
    'Фоновая проверка не просит разрешение и не открывает старые события',
    (tester) async {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      SharedPreferences.setMockInitialValues({
        'publishedAlerts': true,
        'changeAlerts': true,
      });
      final store = await AppStore.load();
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('publishedAlerts'), isFalse);
      expect(prefs.containsKey('changeAlerts'), isFalse);
      store.setAlerts(check: true);
      final sync = NotificationSync(store);
      addTearDown(() {
        sync.dispose();
        store.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'initialize' => true,
          'getNotificationAppLaunchDetails' => {
            'notificationLaunchedApp': true,
            'notificationResponse': {
              'notificationResponseType': 0,
              'payload': 'journal:watch:${store.watchGeneration}-12:2026-12-19',
            },
          },
          'pendingNotificationRequests' => [],
          _ => null,
        };
      });
      sync.start();
      await tester.pump();
      expect(sync.takeRoute(), isNull);
      expect(store.hasAlerts, isFalse);
      expect(calls, [
        'initialize',
        'getNotificationAppLaunchDetails',
        'pendingNotificationRequests',
      ]);
    },
  );
}
