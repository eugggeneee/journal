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
    exact = false;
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
      store.setAlerts(tasks: true);
      await t.pump();
      expect(sync.status, AlertStatus.approximate);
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
      expect(sync.status, AlertStatus.approximate);
      expect(queue.values.single['payload'], contains(':false:'));
      granted = false;
      sync.refresh();
      await t.pump();
      expect(queue, isEmpty);
      expect(sync.status, AlertStatus.blocked);
    },
  );

  testWidgets('Три даты и новое изменение получают разные системные ID', (
    t,
  ) async {
    sync.dispose();
    sync = NotificationSync(store, clock: () => DateTime.utc(2026, 12, 17, 7));
    store.setAlerts(check: true);
    final events = [
      (id: 11, day: DateTime(2026, 12, 18), changed: false, count: 4),
      (id: 12, day: DateTime(2026, 12, 19), changed: false, count: 3),
      (id: 13, day: DateTime(2026, 12, 21), changed: false, count: 5),
      (id: 14, day: DateTime(2026, 12, 18), changed: true, count: 1),
    ];
    for (final (index, subject) in [
      'Математика',
      'Литература',
      'Физика',
    ].indexed) {
      store.putSchedule(
        DaySchedule(
          date: events[index].day,
          group: '0000',
          slots: [
            LessonSlot(
              number: 1,
              entries: [
                LessonEntry(
                  subject: subject,
                  room: '214',
                  teacher: 'Преподаватель',
                ),
              ],
            ),
          ],
          fetchedAt: DateTime.utc(2026, 12, 17, 7),
        ),
      );
    }
    granted = false;
    await expectLater(sync.publish(events.first), throwsStateError);
    expect(calls.where((c) => c.method == 'show'), isEmpty);
    granted = true;
    for (final event in [...events, events.last]) {
      await sync.publish(event);
    }
    final shown = calls.where((c) => c.method == 'show').toList();
    expect(shown.map((c) => c.arguments['id']), [
      800000011,
      800000012,
      800000013,
      800000014,
      800000014,
    ]);
    expect(shown.first.arguments['body'], contains('Пт, 18 декабря'));
    expect(shown[1].arguments['body'], contains('Сб, 19 декабря'));
    expect(shown[2].arguments['body'], contains('Пн, 21 декабря'));
    expect(shown[3].arguments['title'], 'Расписание изменилось');
    String expanded(MethodCall c) =>
        c.arguments['platformSpecifics']['styleInformation']['bigText']
            as String;
    expect(expanded(shown[0]), contains('Математика · каб. 214'));
    expect(expanded(shown[0]), isNot(contains('Физика')));
    expect(expanded(shown[1]), contains('Литература'));
    expect(expanded(shown[2]), contains('Физика'));
    expect(shown[0].arguments['payload'], endsWith(':2026-12-18'));
  });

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
    expect(sync.status, AlertStatus.approximate);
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
