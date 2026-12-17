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

  test(
    'Android не отправляет в отключённый системный канал Расписание',
    () async {
      AndroidFlutterLocalNotificationsPlugin.registerWith();
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.settings.group = '0000';
      store.settings.onboarded = true;
      store.setAlerts(check: true);
      final sync = NotificationSync(
        store,
        clock: () => DateTime.utc(2026, 12, 17, 7),
      );
      addTearDown(() {
        sync.dispose();
        store.dispose();
        messenger.setMockMethodCallHandler(channel, null);
      });

      var muted = true;
      final calls = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        return switch (call.method) {
          'initialize' || 'areNotificationsEnabled' => true,
          'getNotificationAppLaunchDetails' => {
            'notificationLaunchedApp': false,
          },
          'getNotificationChannels' => [
            {
              'id': 'schedule',
              'name': 'Расписание',
              'importance': muted ? 0 : 4,
              'showBadge': true,
              'bypassDnd': false,
              'playSound': true,
              'enableLights': false,
              'enableVibration': true,
              'ledColor': 0,
            },
          ],
          _ => null,
        };
      });

      final event = (
        id: 42,
        day: DateTime(2026, 12, 18),
        changed: false,
        count: 4,
      );
      var requested = false;
      try {
        requested = await sync.publish(event);
      } on StateError {
        // Блокировку можно оставить повторяемой в outbox.
      }
      expect(requested, isFalse);
      expect(calls, isNot(contains('show')));

      muted = false;
      expect(await sync.publish(event), isTrue);
      expect(calls.where((method) => method == 'show'), hasLength(1));
    },
  );
}
