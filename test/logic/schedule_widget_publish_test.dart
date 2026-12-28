import 'dart:convert';
import 'dart:developer' show Timeline;
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/check_coordinator.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/widget_catalog_v2.dart';
import 'package:journal/ui/app/schedule_monitor.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:sqlite3/open.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  if (Platform.isLinux) {
    open.overrideFor(
      OperatingSystem.linux,
      () => DynamicLibrary.open('libsqlite3.so.0'),
    );
  }
  databaseFactory = databaseFactoryFfiNoIsolate;
  late Directory directory;
  late Database db;
  late SharedPreferences prefs;
  late AppStore foreground;
  late AppStore originalWorker;
  setUp(() async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    foreground = await AppStore.load();
    foreground.settings.onboarded = true;
    foreground.settings.group = '6312';
    foreground.saveTask(Task(id: 'old', text: 'OLD-TASK', due: today()));
    await foreground.flushData();
    originalWorker = await AppStore.load(background: true);
    directory = await Directory.systemTemp.createTemp(
      'journal-widget-publish-',
    );
    await databaseFactory.setDatabasesPath(directory.path);
    db = await databaseFactory.openDatabase(
      '${directory.path}/journal_checks.db',
      options: OpenDatabaseOptions(
        version: ScheduleCheckCoordinator.schemaVersion,
        onCreate: ScheduleCheckCoordinator.create,
      ),
    );
  });
  tearDown(() async {
    await foreground.flushData();
    foreground.dispose();
    originalWorker.dispose();
    await db.close();
    await directory.delete(recursive: true);
    debugDefaultTargetPlatformOverride = null;
  });

  Future<bool> publish(Future<bool> Function() stillCurrent) =>
      publishLatestScheduleWidgets(
        prefs: prefs,
        epoch: originalWorker.widgetEpoch,
        group: originalWorker.settings.group,
        generation: originalWorker.watchGeneration,
        stillCurrent: stillCurrent,
      );

  test(
    'background widget projection reloads edited records and SQLite facts',
    () async {
      // The existing worker began before an edit and before a later schedule
      // transaction committed. Neither change is present in its AppStore.
      foreground.saveTask(Task(id: 'new', text: 'NEW-TASK', due: today()));
      await foreground.flushData();
      final date = studyDay();
      final schedule = DaySchedule(
        date: date,
        group: '6312',
        fetchedAt: journalNow(),
        slots: const [
          LessonSlot(
            number: 1,
            entries: [
              LessonEntry(
                subject: 'NEW-SQLITE-SUBJECT',
                room: '101',
                teacher: 'DO-NOT-SEND',
              ),
            ],
          ),
        ],
      );
      await db.insert('days', {
        'g': '6312',
        'd': ymd(date),
        'generation': originalWorker.watchGeneration,
        'attempted': schedule.fetchedAt.millisecondsSinceEpoch,
        'success': schedule.fetchedAt.millisecondsSinceEpoch,
        'status': 'Актуально',
        'snapshot': jsonEncode(schedule.toJson()),
      });
      expect(originalWorker.tasks.map((t) => t.id), ['old']);
      expect(originalWorker.cachedSchedule('6312', date), isNull);

      final before = Timeline.now;
      var afterRestore = 0;
      expect(
        await publish(() async {
          afterRestore = Timeline.now;
          return true;
        }),
        isTrue,
      );
      final envelope =
          jsonDecode(prefs.getString('widgetV2Background')!) as Map;
      expect(envelope['home'], contains('NEW-TASK'));
      expect(envelope['home'], contains('NEW-SQLITE-SUBJECT'));
      expect(envelope['lock'], isNot(contains('NEW-TASK')));
      expect(envelope['lock'], isNot(contains('NEW-SQLITE-SUBJECT')));
      final homeTick =
          (jsonDecode(envelope['home']) as Map)['publicationTickUs'];
      expect(homeTick, greaterThanOrEqualTo(before));
      expect(homeTick, lessThanOrEqualTo(afterRestore));
      expect(
        (jsonDecode(envelope['lock']) as Map)['publicationTickUs'],
        homeTick,
      );
    },
  );

  test(
    'two-week restore reads committed archive and negative facts only',
    () async {
      final monday = DateTime(2026, 12, 28);
      final now = minskInstant(addDays(monday, 3), 600);
      final generation = foreground.watchGeneration;
      final coordinator = ScheduleCheckCoordinator(
        foreground,
        database: db,
        clock: () => now,
      );
      addTearDown(coordinator.dispose);
      final mondaySnapshot = DaySchedule(
        date: monday,
        group: '6312',
        fetchedAt: minskInstant(monday, 500),
        slots: const [
          LessonSlot(
            number: 1,
            entries: [
              LessonEntry(subject: 'ARCHIVE', room: '101', teacher: 'Teacher'),
            ],
          ),
        ],
      );
      Future<void> put(
        int offset,
        String status, {
        DaySchedule? snapshot,
        int? rowGeneration,
        DateTime? attempted,
      }) async {
        await db.insert('days', {
          'g': '6312',
          'd': ymd(addDays(monday, offset)),
          'generation': rowGeneration ?? generation,
          'attempted': (attempted ?? now).millisecondsSinceEpoch,
          if (snapshot != null) 'snapshot': jsonEncode(snapshot.toJson()),
          'status': status,
        });
      }

      await put(0, 'Актуально', snapshot: mondaySnapshot);
      await put(3, 'Нет связи');
      await put(4, 'Ещё не опубликовано');
      await put(7, 'Группа не найдена', rowGeneration: generation + 1);
      await put(
        8,
        'Группа не найдена',
        attempted: now.add(const Duration(hours: 1)),
      );
      final facts = await coordinator.restoreWidgetDays(monday, 14);
      expect(foreground.cachedSchedule('6312', monday)?.slots.single.subjects, [
        'ARCHIVE',
      ]);
      expect(facts[ymd(monday)]?.status, DayStatus.ok);
      expect(facts[ymd(addDays(monday, 3))]?.status, DayStatus.offline);
      expect(facts[ymd(addDays(monday, 4))]?.status, DayStatus.notPublished);
      expect(foreground.missingPublication('6312', addDays(monday, 4)), now);
      expect(facts.containsKey(ymd(addDays(monday, 7))), isFalse);
      expect(facts.containsKey(ymd(addDays(monday, 8))), isFalse);
    },
  );

  test('clock rewind never promotes a future timestamp over a verified replacement', () async {
    final monday = DateTime(2026, 12, 28);
    final now = minskInstant(monday, 600);
    final coordinator = ScheduleCheckCoordinator(
      foreground,
      database: db,
      clock: () => now,
    );
    addTearDown(coordinator.dispose);
    final future = now.add(const Duration(hours: 1));
    DaySchedule schedule(DateTime day, String subject, DateTime verified) =>
        DaySchedule(
          date: day,
          group: '6312',
          fetchedAt: verified,
          slots: [
            LessonSlot(
              number: 1,
              entries: [
                LessonEntry(subject: subject, room: '101', teacher: 'Teacher'),
              ],
            ),
          ],
        );
    final old = schedule(monday, 'OLD-FUTURE', future);
    foreground.putSchedule(old);
    final projection = JournalWidgetSnapshot.build(
      foreground,
      now,
      policy: (personal: true, rooms: true),
    );
    Map fact(Map snapshot, DateTime day) =>
        (snapshot['days'] as Map)[ymd(day)] as Map;
    expect(fact(projection.home, monday)['warning'], 'cached');
    final replacement = schedule(monday, 'REVERIFIED', now);
    final laterDay = addDays(monday, 1);
    final current = schedule(laterDay, 'CURRENT', now);
    foreground.putSchedule(current);
    for (final (snapshot, attempted) in [
      (replacement, now),
      (schedule(laterDay, 'FUTURE-DB', future), future),
    ]) {
      await db.insert('days', {
        'g': '6312',
        'd': ymd(snapshot.date),
        'generation': foreground.watchGeneration,
        'attempted': attempted.millisecondsSinceEpoch,
        'status': 'Актуально',
        'snapshot': jsonEncode(snapshot.toJson()),
      });
    }
    final facts = await coordinator.restoreWidgetDays(monday, 14);
    expect(foreground.cachedSchedule('6312', monday)?.slots.single.subjects, [
      'REVERIFIED',
    ]);
    expect(foreground.cachedSchedule('6312', laterDay)?.slots.single.subjects, [
      'CURRENT',
    ]);
    expect(facts.containsKey(ymd(laterDay)), isFalse);
    final refreshed = JournalWidgetSnapshot.build(
      foreground,
      now,
      policy: (personal: true, rooms: true),
    );
    expect(fact(refreshed.home, monday)['warning'], isNull);
  });

  test(
    'latest publication stops when the old profile or authorization changes',
    () async {
      var checked = false;
      expect(
        await publish(() async {
          checked = true;
          return false;
        }),
        isFalse,
      );
      expect(checked, isTrue);
      expect(prefs.containsKey('widgetV2Background'), isFalse);
      foreground.setWidgetDisclosure(personal: false);
      await prefs.reload();
      checked = false;
      expect(
        await publish(() async {
          checked = true;
          return true;
        }),
        isFalse,
      );
      expect(checked, isFalse);
      expect(prefs.containsKey('widgetV2Background'), isFalse);
    },
  );
}
