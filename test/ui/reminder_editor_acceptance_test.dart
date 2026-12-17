import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/notification_sync.dart';
import 'package:journal/ui/app/reminder_field.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/marks.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    for (final mark in [false, true]) {
      testWidgets(
        '${platform.name}: редактор ${mark ? 'пометки' : 'задания'} → очередь → пауза → восстановление',
        (tester) async {
          debugDefaultTargetPlatformOverride = platform;
          addTearDown(() => debugDefaultTargetPlatformOverride = null);
          final apple = platform == TargetPlatform.iOS;
          if (apple) {
            IOSFlutterLocalNotificationsPlugin.registerWith();
          } else {
            AndroidFlutterLocalNotificationsPlugin.registerWith();
          }

          final queue = <int, Map<dynamic, dynamic>>{};
          final queuedMethods = <String>[];
          messenger.setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'initialize':
                return !apple;
              case 'getNotificationAppLaunchDetails':
                return {'notificationLaunchedApp': false};
              case 'requestPermissions':
              case 'requestNotificationsPermission':
              case 'areNotificationsEnabled':
                return true;
              case 'checkPermissions':
                return {
                  'isEnabled': true,
                  'isAlertEnabled': true,
                  'isSoundEnabled': true,
                };
              case 'canScheduleExactNotifications':
                return true;
              case 'getNotificationChannels':
                return [];
              case 'pendingNotificationRequests':
                return queue.values.toList();
              case 'zonedSchedule':
                queuedMethods.add(call.method);
                final args = call.arguments as Map<dynamic, dynamic>;
                queue[args['id'] as int] = args;
                return null;
              case 'cancel':
                queuedMethods.add(call.method);
                final id = call.arguments is int
                    ? call.arguments as int
                    : call.arguments['id'] as int;
                queue.remove(id);
                return null;
              default:
                return null;
            }
          });
          addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

          SharedPreferences.setMockInitialValues({});
          final store = await AppStore.load();
          final alerts = NotificationSync(store);
          addTearDown(() {
            alerts.dispose();
            store.dispose();
          });
          store.settings.group = '0000';
          store.settings.onboarded = true;
          final due = addDays(today(), 2);
          final task = Task(id: 'test-task', text: 'Учебное задание', due: due);
          final note = DayMark(
            id: 'test-mark',
            date: due,
            lesson: 0,
            label: 'Зачёт',
          );
          if (mark) {
            store.saveMark(note);
          } else {
            store.saveTask(task);
          }
          alerts.start();
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(450, 975);
          addTearDown(tester.view.reset);
          await tester.pumpWidget(
            StoreScope(
              store: store,
              repo: ScheduleRepo(store),
              alerts: alerts,
              child: MaterialApp(
                theme: AppTheme.themeFor('default', Brightness.light),
                home: Scaffold(
                  body: Builder(
                    builder: (context) => TextButton(
                      onPressed: () {
                        if (mark) {
                          showMarkSheet(context, due, edit: note);
                        } else {
                          showTaskSheet(context, edit: task);
                        }
                      },
                      child: const Text('Открыть редактор'),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          await tester.tap(find.text('Открыть редактор'));
          await tester.pumpAndSettle();
          await tester.ensureVisible(find.byType(ReminderField));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Напомнить'));
          await tester.pumpAndSettle();
          await tester.tap(find.text(mark ? 'Завтра утром' : 'В день срока'));
          await tester.pumpAndSettle();
          expect(find.byType(TimePickerDialog), findsOneWidget);
          await tester.tap(
            find.descendant(
              of: find.byType(TimePickerDialog),
              matching: find.text('Готово'),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            queue,
            isEmpty,
            reason: 'Несохранённая форма не создаёт таймер.',
          );
          await tester.tap(find.text('Готово'));
          await tester.pumpAndSettle();

          final key = mark ? 'mark/test-mark' : 'task/test-task';
          final day = mark ? addDays(today(), 1) : due;
          final when = DateTime(day.year, day.month, day.day, 8);
          expect(store.personal[key], mark ? when.millisecondsSinceEpoch : 480);
          expect(queue, hasLength(1));
          final id = queue.keys.single;
          final call = queue.values.single;
          expect(
            call['payload'],
            'journal:${when.millisecondsSinceEpoch}:true:$key',
          );
          expect(call['timeZoneName'], isIn(['UTC', 'Etc/UTC']));
          final nativeWhen =
              call[apple ? 'scheduledDateTimeISO8601' : 'scheduledDateTime']
                  as String;
          expect(
            DateTime.parse(
              nativeWhen.endsWith('Z') ? nativeWhen : '${nativeWhen}Z',
            ),
            when.toUtc(),
          );
          expect(call['body'], 'Нажмите, чтобы открыть');
          expect(alerts.status, AlertStatus.ready);

          if (mark) {
            store.setAlerts(individualMarks: false);
          } else {
            store.toggleTask(task.id);
          }
          await tester.pump();
          expect(queue, isEmpty);
          expect(queuedMethods, ['zonedSchedule', 'cancel']);
          expect(store.personal, contains(key));

          if (mark) {
            store.setAlerts(individualMarks: true);
          } else {
            store.toggleTask(task.id);
          }
          await tester.pump();
          expect(queue.keys.single, id);
          expect(queue.values.single['payload'], call['payload']);
          expect(queuedMethods, ['zonedSchedule', 'cancel', 'zonedSchedule']);

          store.setPersonal(key, null);
          await tester.pump();
          expect(queue, isEmpty);
        },
      );
    }
  }
}
