import 'dart:async';

import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/notification_sync.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late AppStore store;
  late NotificationSync sync;
  late bool granted, exact, fail, revokeExact;
  late List<MethodCall> calls;
  late Map<int, Map> queue;
  Completer<void>? hold;
  bool skipOne = false;
  setUp(() async {
    AndroidFlutterLocalNotificationsPlugin.registerWith();
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings.group = '0000';
    store.settings.onboarded = true;
    store.saveTask(Task(id: 'abc', text: 'Задание', due: addDays(today(), 2)));
    granted = true;
    exact = true;
    fail = false;
    revokeExact = false;
    calls = [];
    queue = {};
    hold = null;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      switch (call.method) {
        case 'initialize':
          return debugDefaultTargetPlatformOverride != TargetPlatform.iOS;
        case 'requestPermissions':
          return granted;
        case 'checkPermissions':
          return {'isEnabled': granted};
        case 'getNotificationAppLaunchDetails':
          return {
            'notificationLaunchedApp': true,
            'notificationResponse': {
              'notificationResponseType': 0,
              'payload': 'journal:1:true:tasks',
            },
          };
        case 'requestNotificationsPermission':
        case 'areNotificationsEnabled':
          return granted;
        case 'canScheduleExactNotifications':
          return exact;
        case 'pendingNotificationRequests':
          if (fail) throw PlatformException(code: 'unavailable');
          return queue.values.toList();
        case 'zonedSchedule':
          if (skipOne) {
            skipOne = false;
            throw PlatformException(code: 'temporary');
          }
          if (revokeExact && call.arguments['payload'].contains(':true:')) {
            throw PlatformException(code: 'exact_alarms_not_permitted');
          }
          if (hold != null) await hold!.future;
          queue[call.arguments['id']] = call.arguments;
        case 'cancel':
          queue.remove(
            call.arguments is int ? call.arguments : call.arguments['id'],
          );
      }
      return null;
    });
    sync = NotificationSync(store);
  });
  tearDown(() {
    sync.dispose();
    store.dispose();
    messenger.setMockMethodCallHandler(channel, null);
  });

  testWidgets('тема и отметка не перечитывают очередь уведомлений', (t) async {
    store.setAlerts(tasks: true);
    sync.start();
    await t.pump();
    expect(queue, hasLength(1));
    calls.clear();
    store.setThemeMode(2);
    await t.pump();
    store.saveGrade(
      Grade(id: '1', subject: 'Алгебра', value: 9, date: today()),
    );
    await t.pump();
    expect(
      calls.where((c) => c.method == 'pendingNotificationRequests'),
      isEmpty,
    );
    granted = false;
    sync.refresh();
    await t.pump();
    expect(queue, isEmpty);
    expect(sync.status, AlertStatus.blocked);
  });

  testWidgets(
    'Разрешение только по запросу, запуск из уведомления, перенос и отмена',
    (t) async {
      sync.start();
      await t.pump();
      expect(
        calls.map((c) => c.method),
        isNot(contains('requestNotificationsPermission')),
      );
      expect(sync.takeRoute(), 'tasks');
      expect(sync.takeRoute(), isNull);
      granted = false;
      expect(await sync.request(), isFalse);
      expect(sync.status, AlertStatus.blocked);
      granted = true;
      expect(await sync.request(), isTrue);
      exact = false;
      store.setAlerts(tasks: true);
      await t.pump();
      expect(sync.status, AlertStatus.needsExact);
      expect(queue, isEmpty);
      expect(calls.where((c) => c.method == 'zonedSchedule'), isEmpty);
      exact = true;
      sync.refresh();
      await t.pump();
      expect(queue.length, 1);
      final old = queue.values.single['scheduledDateTime'];
      sync.refresh();
      await t.pump();
      expect(calls.where((c) => c.method == 'zonedSchedule'), hasLength(1));
      exact = true;
      store.setAlerts(hour: 17);
      await t.pump();
      expect(sync.status, AlertStatus.ready);
      expect(queue.values.single['scheduledDateTime'], isNot(old));
      revokeExact = true;
      store.setAlerts(hour: 18);
      await t.pump();
      expect(sync.status, AlertStatus.needsExact);
      expect(queue, isEmpty);
      expect(
        calls
            .where((c) => c.method == 'zonedSchedule')
            .every((c) => c.arguments['payload'].contains(':true:')),
        isTrue,
      );
      granted = false;
      sync.refresh();
      await t.pump();
      expect(queue, isEmpty);
      expect(sync.status, AlertStatus.blocked);
    },
  );

  testWidgets(
    'Первый запуск удаляет отложенные публикации и неточные напоминания',
    (t) async {
      store.setAlerts(check: true);
      queue.addAll({
        7: {'id': 7, 'payload': 'journal:watch:1-1:2026-12-19'},
        8: {'id': 8, 'payload': 'journal:watch:1-2:diff/2026-12-19'},
        9: {'id': 9, 'payload': 'journal:123:false:tasks'},
        10: {'id': 10, 'payload': 'other'},
      });
      sync.start();
      await t.pump();
      expect(queue.keys, [10]);
      expect(sync.status, AlertStatus.off);
      expect(
        calls.where((c) => ['show', 'zonedSchedule'].contains(c.method)),
        isEmpty,
      );
      expect(store.checkSchedule, isTrue);
    },
  );

  testWidgets('Сбой одного события не блокирует остальные, повтор без дублей', (
    t,
  ) async {
    store.setAlerts(tasks: true, morning: true);
    skipOne = true;
    sync.start();
    await t.pump();
    expect(sync.status, AlertStatus.failed);
    expect(queue.length, 1);
    await t.pump(const Duration(seconds: 5));
    expect(sync.scheduled, 2);
    expect(queue.length, 2);
    expect(calls.where((c) => c.method == 'zonedSchedule'), hasLength(3));
    expect(await sync.testDelivery(), isTrue);
    expect(calls.last.method, 'show');
    expect(queue.length, 2);
    store.setAlerts(tasks: false);
    await t.pump();
    expect(queue, isEmpty);
  });

  testWidgets('Изменения во время записи не теряются, сбой можно повторить', (
    t,
  ) async {
    store.setAlerts(tasks: true);
    fail = true;
    sync.start();
    await t.pump();
    expect(sync.status, AlertStatus.failed);
    fail = false;
    hold = Completer<void>();
    sync.refresh();
    await t.pump();
    store.toggleTask('abc');
    hold!.complete();
    await t.pump();
    expect(calls.last.method, 'cancel');
    expect(queue, isEmpty);
    expect(sync.status, AlertStatus.ready);
  });

  testWidgets('iOS: отложенный запрос разрешения и планирование', (t) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      IOSFlutterLocalNotificationsPlugin.registerWith();
      sync.start();
      await t.pump();
      expect(sync.status, AlertStatus.off);
      expect(calls.first.arguments['requestAlertPermission'], isFalse);
      expect(calls.map((c) => c.method), isNot(contains('requestPermissions')));
      expect(await sync.request(), isTrue);
      store.setAlerts(tasks: true);
      await t.pump();
      expect(sync.status, AlertStatus.ready);
      expect(queue.length, 1);
      store.setAlerts(tasks: false);
      await t.pump();
      expect(queue, isEmpty);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets('Уведомления при 200% и узком экране · $brightness', (t) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 640);
      addTearDown(t.view.reset);
      sync.start();
      await t.pumpWidget(
        StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          alerts: sync,
          child: MaterialApp(
            theme: AppTheme.themeFor('default', brightness),
            home: const MediaQuery(
              data: MediaQueryData(
                size: Size(320, 640),
                textScaler: TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: AlertSettingsPage(),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      await t.scrollUntilVisible(find.text('Начало пары'), 160);
      await t.ensureVisible(find.text('Начало пары'));
      await t.pumpAndSettle();
      await t.tap(find.text('Начало пары'));
      await t.pumpAndSettle();
      expect(store.lessonAlerts, isTrue);
      await t.scrollUntilVisible(find.text('Задания на завтра'), 160);
      await t.pumpAndSettle();
      await t.tap(find.text('Задания на завтра'));
      await t.pumpAndSettle();
      expect(store.taskAlerts, isTrue);
      await t.scrollUntilVisible(find.text('19:00'), 300);
      await t.pumpAndSettle();
      expect(find.text('19:00'), findsOneWidget);
      expect(t.takeException(), isNull);
      store.setAlerts(tasks: false, lessons: false);
      await t.pumpAndSettle();
    });
  }
}
