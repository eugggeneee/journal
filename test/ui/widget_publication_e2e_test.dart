import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _group = '6312';
const _subject = 'SUBJECT-ACTUAL';
const _oldRoom = 'ROOM-SUPERSEDED';
const _newRoom = 'ROOM-CURRENT';
const _privateTeacher = 'TEACHER-NEVER-PUBLISH';
const _privateNote = 'NOTE-NEVER-PUBLISH';
const _taskId = 'ID-NEVER-PUBLISH-OLD';
const _gradeId = 'GRADE-ID-NEVER-PUBLISH';

LessonSlot _slot(String subject, String room) => LessonSlot(
  number: 1,
  entries: [
    LessonEntry(subject: subject, room: room, teacher: _privateTeacher),
  ],
);

DaySchedule _schedule(DateTime date, LessonSlot row, {LessonSlot? previous}) =>
    DaySchedule(
      date: date,
      group: _group,
      fetchedAt: journalNow(),
      slots: [row],
      previousSlots: previous == null ? null : [previous],
    );

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(super.store);

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    final group = store.settings.group;
    final result = store.cachedSchedule(group, date);
    final state = result == null
        ? const DayState(DayStatus.notPublished)
        : DayState(DayStatus.ok, schedule: result);
    onObservedDay?.call(group, store.widgetEpoch, date, state);
    return state;
  }

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

/// Decode the real channel payload, not another call to the projection builder.
class _Wire {
  _Wire(this.payload)
    : home = jsonDecode(payload['home'] as String) as Map<String, dynamic>,
      lock = jsonDecode(payload['lock'] as String) as Map<String, dynamic>,
      config = jsonDecode(payload['config'] as String) as Map<String, dynamic>;

  final Map payload;
  final Map<String, dynamic> home, lock, config;

  Map get personal => home['personal'] as Map;

  Map day(DateTime date, {bool protected = false}) =>
      ((protected ? lock : home)['days'] as Map)[ymd(date)] as Map;

  void expectPrivateFieldsAbsent() {
    // No original record IDs, raw notes or teacher names may reach either
    // platform. A lock/home toggle must never reveal even redacted names.
    for (final marker in [_privateTeacher, _privateNote, _taskId, _gradeId]) {
      expect(payload['home'], isNot(contains(marker)));
      expect(payload['lock'], isNot(contains(marker)));
    }
    expect(lock['scope'], 'lock');
    expect(lock['personalAllowed'], false);
    expect(lock['roomsAllowed'], false);
    expect(lock.containsKey('personal'), false);
    for (final marker in [_subject, _oldRoom, _newRoom, 'TASK-CURRENT']) {
      expect(payload['lock'], isNot(contains(marker)));
    }
    expect(home['schema'], 2);
    expect(lock['schema'], 2);
    expect(home['epoch'], lock['epoch']);
    expect(home['studyDate'], lock['studyDate']);
    expect(home['validUntilMs'], lock['validUntilMs']);
  }
}

Future<void> _flush(WidgetTester t) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 220));
  await t.pumpAndSettle();
}

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({
    'release.checked': journalNow().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..onboarded = true
    ..group = _group
    ..autoRefresh = false
    ..followThemeIcon = false
    ..haptics = false
    ..motion = 2;
  final day = studyDay();
  store.setBellProfile(
    store.bellKeyOn(day),
    const BellProfile(slots: {1: BellSlot(start: 500, end: 600)}),
  );
  store.putSchedule(_schedule(day, _slot('OLD-SUBJECT', _oldRoom)));
  store.saveTask(Task(id: _taskId, text: 'TASK-OLD', due: today()));
  store.saveGrade(
    Grade(
      id: _gradeId,
      date: today(),
      subject: _subject,
      value: 4,
      note: _privateNote,
    ),
  );
  store.saveAbsence(
    Absence(
      id: 'old-absence',
      date: today(),
      lesson: 1,
      subject: _subject,
      hours: 2,
      note: _privateNote,
    ),
  );
  await store.flushData();
  return store;
}

void main() {
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    testWidgets(
      'JournalApp publications follow every edited record and timetable on ${platform.name}',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        final wasAvailable = WidgetSync.available.value;
        final wasFailure = WidgetSync.failure;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          Motion.level = 0;
          WidgetSync.failure = wasFailure;
          WidgetSync.available.value = wasAvailable;
        });
        final store = await _store();
        final calls = <_Wire>[];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
          if (call.method != 'sync') return null;
          calls.add(_Wire(call.arguments as Map));
          return true;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
        );
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = const Size(402, 874);
        addTearDown(t.view.reset);
        await t.pumpWidget(JournalApp(store: store, repo: _LocalRepo(store)));
        await _flush(t);
        final initial = calls.last;
        expect(WidgetSync.available.value, true);
        expect(initial.personal['tasks']['count'], 1);
        expect(initial.personal['grades']['average'], 4);
        expect(initial.personal['absences']['monthHours'], 2);
        final date = studyDay();
        expect(initial.day(date)['slots'][0]['entries'][0]['room'], _oldRoom);
        initial.expectPrivateFieldsAbsent();
        final baseCount = calls.length;

        // Same actions used by the app's sheets and settings. Do not call
        // WidgetSync.schedule() manually: JournalApp must subscribe to them.
        store.toggleTask(_taskId);
        store.saveTask(
          Task(id: 'next', text: 'TASK-CURRENT', due: addDays(today(), 1)),
        );
        store.saveGrade(
          Grade(
            id: _gradeId,
            date: today(),
            subject: _subject,
            value: 8,
            note: _privateNote,
          ),
        );
        store.saveGrade(
          Grade(id: 'g2', date: today(), subject: _subject, value: 10),
        );
        store.saveGrade(
          Grade(
            id: 'okr',
            date: today(),
            subject: _subject,
            kind: Grade.okrKind,
            value: 6,
          ),
        );
        store.setGoal(_subject, 9);
        store.saveAbsence(
          Absence(
            id: 'old-absence',
            date: today(),
            lesson: 1,
            subject: _subject,
            hours: 2,
            excused: true,
            note: _privateNote,
          ),
        );
        store.saveAbsence(
          Absence(
            id: 'new-absence',
            date: today(),
            lesson: 2,
            subject: _subject,
            hours: 1,
          ),
        );
        store.setBellProfile(
          store.bellKeyOn(date),
          const BellProfile(slots: {1: BellSlot(start: 520, end: 610)}),
        );
        store.putSchedule(
          _schedule(
            date,
            _slot(_subject, _newRoom),
            previous: _slot('OLD-SUBJECT', _oldRoom),
          ),
        );
        await _flush(t);

        expect(
          calls.length,
          baseCount + 1,
          reason: 'One real coalesced publication for one batch',
        );
        final fresh = calls.last;
        fresh.expectPrivateFieldsAbsent();
        expect(fresh.personal['tasks']['totalCount'], 2);
        expect(fresh.personal['tasks']['count'], 1);
        expect(fresh.personal['tasks']['items'].single['text'], 'TASK-CURRENT');
        expect(fresh.payload['home'], isNot(contains('TASK-OLD')));
        expect(fresh.personal['grades']['count'], 3);
        expect(fresh.personal['grades']['average'], 7.5);
        expect(fresh.personal['grades']['goals'][_subject], {
          'target': 9,
          'average': 7.5,
        });
        expect(
          fresh.personal['grades']['latest'].any(
            (g) => g['kind'] == Grade.okrKind,
          ),
          true,
        );
        expect(fresh.personal['absences']['monthHours'], 1);
        expect(fresh.personal['absences']['monthRemaining'], 9);
        expect(fresh.day(date)['status'], 'scheduled');
        expect(fresh.day(date)['timingValid'], true);
        expect(fresh.day(date)['slots'][0]['entries'][0]['subject'], _subject);
        expect(fresh.day(date)['slots'][0]['entries'][0]['room'], _newRoom);
        expect(
          fresh.day(date)['slots'][0]['startMs'],
          minskInstant(date, 520).millisecondsSinceEpoch,
        );
        expect(fresh.day(date)['changes'].single['type'], 'changed');
        expect(
          fresh.day(date, protected: true)['slots'][0].containsKey('entries'),
          false,
        );
        if (platform == TargetPlatform.iOS) {
          expect(
            int.parse(fresh.payload['publicationTickUs'] as String),
            greaterThanOrEqualTo(0),
          );
          expect(fresh.config['group'], _group);
          expect(fresh.config['epoch'], fresh.home['epoch']);
          final dateConfig = (fresh.config['days'] as List).singleWhere(
            (d) => d['date'] == ymd(date),
          );
          expect(dateConfig['bells'].single['start'], 520);
        } else {
          expect(fresh.config, isEmpty);
          expect(
            fresh.home['publicationTickUs'],
            fresh.lock['publicationTickUs'],
          );
          expect(fresh.home['publicationTickUs'], greaterThanOrEqualTo(0));
        }

        // A lock-screen privacy change supersedes the whole envelope.
        final oldEpoch = fresh.home['epoch'] as int;
        store.setWidgetDisclosure(personal: false, rooms: false);
        await _flush(t);
        final revoked = calls.last;
        expect(revoked.home['epoch'], greaterThan(oldEpoch));
        expect(revoked.home['personalAllowed'], false);
        expect(revoked.home['roomsAllowed'], false);
        expect(revoked.home.containsKey('personal'), false);
        expect(revoked.payload['home'], isNot(contains(_newRoom)));
        expect(revoked.payload['home'], isNot(contains('TASK-CURRENT')));
        revoked.expectPrivateFieldsAbsent();

        // The actual application lifecycle revalidates the native container even
        // if no academic records were edited while the app was inactive.
        final beforeResume = calls.length;
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
        t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        await _flush(t);
        expect(calls.length, greaterThan(beforeResume));
        expect(calls.last.home['epoch'], revoked.home['epoch']);
        expect(calls.last.home.containsKey('personal'), false);
        expect(WidgetSync.available.value, true);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pumpAndSettle();
        store.flushScheduleCache();
        await store.flushData();
        store.dispose();
      },
    );

    testWidgets(
      'late native acceptance cannot misreport an epoch revoke on ${platform.name}',
      (t) async {
        debugDefaultTargetPlatformOverride = platform;
        final wasAvailable = WidgetSync.available.value;
        final wasFailure = WidgetSync.failure;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          WidgetSync.failure = wasFailure;
          WidgetSync.available.value = wasAvailable;
        });
        final store = await _store();
        final sync = WidgetSync();
        final calls = <_Wire>[];
        final replies = <Completer<bool>>[];
        final messenger = t.binding.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(WidgetSync.channel, (call) {
          expect(call.method, 'sync');
          calls.add(_Wire(call.arguments as Map));
          final reply = Completer<bool>();
          replies.add(reply);
          return reply.future;
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
        );

        // The new lease waits for the real store's durable policy/cache
        // writes, not for the hanging previous native acknowledgment. Give
        // asynchronous storage callbacks a bounded chance to resolve without
        // advancing anywhere near the bridge's 12-second deadline.
        Future<void> waitForCalls(int count) async {
          for (var pass = 0; pass < 20 && calls.length < count; pass++) {
            await t.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 5)),
            );
            await t.pump(const Duration(milliseconds: 10));
          }
          expect(calls, hasLength(count));
        }

        sync.schedule(store, immediate: true);
        await t.pump();
        expect(calls, hasLength(1));
        expect(calls.first.home['personalAllowed'], true);
        await store.flushData();
        store.setWidgetDisclosure(personal: false, rooms: false);
        sync.schedule(store);
        await waitForCalls(2);
        expect(replies[0].isCompleted, isFalse);
        expect(
          calls.last.home['epoch'],
          greaterThan(calls.first.home['epoch'] as int),
        );
        expect(calls.last.home.containsKey('personal'), false);
        replies[1].completeError(PlatformException(code: 'storage'));
        await t.pump();
        expect(WidgetSync.available.value, false);
        expect(WidgetSync.failure, 'storage');
        replies[0].complete(true);
        await t.pump();
        expect(WidgetSync.available.value, false);
        expect(WidgetSync.failure, 'storage');

        // Same-generation revalidation is coalesced behind the active
        // explicit retry. A newer group/privacy epoch must preempt that
        // waiter; the old native error cannot replace the accepted new state.
        sync.retry(store);
        await waitForCalls(3);
        expect(calls[2].payload['forceReload'], 'true');
        sync.schedule(store, revalidate: true);
        await t.pump();
        expect(calls, hasLength(3));
        store.setGroup('6313');
        sync.schedule(store);
        await waitForCalls(4);
        expect(replies[2].isCompleted, isFalse);
        expect(
          calls[3].home['epoch'],
          greaterThan(calls[2].home['epoch'] as int),
        );
        for (final publication in calls.skip(1)) {
          expect(publication.home.containsKey('personal'), false);
          publication.expectPrivateFieldsAbsent();
        }
        replies[3].complete(true);
        await t.pump();
        expect(WidgetSync.available.value, true);
        expect(WidgetSync.failure, isNull);
        replies[2].completeError(PlatformException(code: 'group'));
        await t.pump();
        expect(WidgetSync.available.value, true);
        expect(WidgetSync.failure, isNull);
        expect(t.takeException(), isNull);
        sync.dispose();
        await store.flushData();
        store.dispose();
      },
    );
  }
}
