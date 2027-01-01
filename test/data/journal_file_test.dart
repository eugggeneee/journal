import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _FailingPreferences extends InMemorySharedPreferencesStore {
  _FailingPreferences() : super.empty();
  String? failNext;
  String? pauseNext;
  final paused = Completer<void>();
  final resume = Completer<void>();
  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (key == pauseNext) {
      pauseNext = null;
      paused.complete();
      await resume.future;
    }
    if (key == failNext) {
      failNext = null;
      return Future.value(false);
    }
    return super.setValue(valueType, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2026, 12, 22);
  const slot = LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'Физика', room: '207', teacher: 'А. Б.')],
  );
  late AppStore source;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    source = await AppStore.load();
    source.setGroup('6312');
    source.saveGrade(Grade(id: 'g1', subject: 'Физика', value: 9, date: day));
    source.saveTask(Task(id: 't1', text: 'Реферат', due: day));
    source.setPersonal('task/t1', 500);
    source.setPersonal('pair/6312/2026-12-22/1', 15);
    source.putSchedule(
      DaySchedule(
        group: '6312',
        date: day,
        fetchedAt: day,
        slots: const [slot],
        previousSlots: const [],
      ),
    );
    source.skipAlert(111, DateTime(2090), route: 'task/t1');
    source.setAlerts(lessons: true, lead: 25, details: true);
    await source.flushData();
  });

  test('portable journal restores all sections and survives an application restart', () async {
    final copy = source.exportJournal();
    expect(copy, startsWith('JOURNAL/1\n'));
    expect(copy, isNot(contains('alertDetails')));
    SharedPreferences.setMockInitialValues({'alertDetails': false});
    final target = await AppStore.load();
    expect(await target.importJournal(copy), isNull);
    SharedPreferences.resetStatic();
    final restored = await AppStore.load();
    expect(restored.exportJournal(), copy);
    expect(restored.personal, source.personal);
    expect(restored.skipped(111, DateTime(2090), route: 'task/t1'), isTrue);
    expect(restored.cachedSchedule('6312', day)!.previousSlots, isEmpty);
    expect(restored.alertDetails, isFalse);
    expect(restored.lessonAlerts, isTrue);
    expect(restored.alertLead, 25);
  });

  test(
    'ретронастройки не переносятся; записи прежней версии сохраняются',
    () async {
      final saved = source.exportJournal();
      final old = jsonDecode(saved.split('\n').last) as Map<String, dynamic>;
      final prefs = old['preferences'] as Map<String, dynamic>;
      prefs['widgetMore'] = false;
      prefs['widgetTheme'] = 'default';
      final target = await AppStore.load();
      expect(
        await target.importJournal('JOURNAL/1\n${jsonEncode(old)}'),
        isNull,
      );
      expect(target.exportJournal(), saved);
      prefs['widgetMore'] = 1;
      expect(
        await target.importJournal('JOURNAL/1\n${jsonEncode(old)}'),
        isNotNull,
      );
      expect(target.exportJournal(), saved);
    },
  );

  test('upgrade deletes only obsolete device data, never journal or unrelated keys', () async {
    final prior = source.exportJournal();
    final prefs = await SharedPreferences.getInstance();
    final key = 'widgetV2RefreshResult:2026-12-22';
    await prefs.setString('widgetV2Background', 'private payload');
    await prefs.setString(key, 'old');
    await prefs.setString('widgetV2RefreshResult:unrelated', 'keep');
    await prefs.setString('widgetV2Other', 'keep');
    SharedPreferences.resetStatic();
    final store = await AppStore.load();
    final upgraded = await SharedPreferences.getInstance();
    expect(upgraded.containsKey('widgetV2Background'), isFalse);
    expect(upgraded.containsKey(key), isFalse);
    expect(upgraded.getString('widgetV2RefreshResult:unrelated'), 'keep');
    expect(upgraded.getString('widgetV2Other'), 'keep');
    expect(store.exportJournal(), prior);
  });

  test('old .journal gains only new transparency defaults; malformed values cannot restore', () async {
    final old = jsonDecode(
      source.exportJournal().split('\n').last,
    ) as Map<String, dynamic>;
    final settings = old['journal']['settings'] as Map<String, dynamic>;
    for (final key in [
      'transparency',
      'transparencyBottomNav',
      'transparencyTopBars',
    ]) {
      settings.remove(key);
    }
    final target = await AppStore.load();
    expect(await target.importJournal('JOURNAL/1\n${jsonEncode(old)}'), isNull);
    expect(target.settings.transparency, 1);
    expect(target.settings.transparencyBottomNav, isTrue);
    expect(target.settings.transparencyTopBars, isTrue);
    expect(target.grades.single.id, 'g1');
    settings['transparency'] = 7;
    expect(
      await target.importJournal('JOURNAL/1\n${jsonEncode(old)}'),
      isNotNull,
    );
    expect(target.grades.single.id, 'g1');
    target.setTransparency(2);
    target.setTransparencyBottomNav(false);
    target.setTransparencyTopBars(false);
    await target.flushData();
    SharedPreferences.resetStatic();
    final restored = await AppStore.load();
    expect(restored.settings.transparency, 2);
    expect(restored.settings.transparencyBottomNav, isFalse);
    expect(restored.settings.transparencyTopBars, isFalse);
  });

  test(
    'malformed last section, future and oversized files leave old state intact',
    () async {
      final copy = source.exportJournal();
      String changed(void Function(Map<String, dynamic>) mutate) {
        final data = jsonDecode(
          copy.substring(copy.indexOf('\n') + 1),
        ) as Map<String, dynamic>;
        mutate(data);
        return 'JOURNAL/1\n${jsonEncode(data)}';
      }

      for (final bad in [
        changed((d) => d['preferences']['unrecognizedPreference'] = true),
        changed((d) => d['skippedReminders'] = [false]),
        changed((d) => d['schedules'][0]['slots'][0]['e'] = []),
        changed((d) => d['journal']['grades'][0]['v'] = 1.5),
        copy.replaceFirst('JOURNAL/1', 'JOURNAL/7'),
        'z' * (AppStore.maxBackupInputBytes + 1),
      ]) {
        expect(await source.importJournal(bad), isNotNull);
        expect(source.exportJournal(), copy);
        expect(
          (await SharedPreferences.getInstance()).containsKey(
            'journal.restore.undo.v1',
          ),
          isFalse,
        );
      }
    },
  );

  test('legacy JSON remains importable; no clipboard or on-device migration needed', () async {
    final old = source.exportMap()
      ..['version'] = 1
      ..remove('marks')
      ..remove('tasks');
    expect(await source.importJournal(jsonEncode(old)), isNull);
    expect(source.grades.single.id, 'g1');
    expect(source.tasks, isEmpty);
    expect(source.personal, isEmpty);
    expect(source.cachedSchedule('6312', day), isNotNull);
    expect(source.alertLead, 25);
  });

  test(
    'late native write failure undoes even previously committed keys',
    () async {
      final copy = source.exportJournal();
      final platform = _FailingPreferences();
      SharedPreferencesStorePlatform.instance = platform;
      SharedPreferences.resetStatic();
      final target = await AppStore.load();
      target.setGroup('1111');
      await target.flushData();
      final old = target.exportJournal();
      platform.failNext = 'flutter.sched_v1';
      expect(await target.importJournal(copy), isNotNull);
      expect(target.exportJournal(), old);
      SharedPreferences.resetStatic();
      expect((await AppStore.load()).exportJournal(), old);
    },
  );

  test('a local grade arriving during an import is not lost', () async {
    final copy = source.exportJournal();
    final platform = _FailingPreferences();
    SharedPreferencesStorePlatform.instance = platform;
    SharedPreferences.resetStatic();
    final target = await AppStore.load();
    target.setGroup('1111');
    await target.flushData();
    platform.pauseNext = 'flutter.sched_v1';
    final importing = target.importJournal(copy);
    await platform.paused.future;
    expect(await target.importJournal(copy), isNotNull);
    target.saveGrade(
      Grade(id: 'concurrent', subject: 'Информатика', value: 10, date: day),
    );
    platform.resume.complete();
    expect(await importing, contains('изменился'));
    SharedPreferences.resetStatic();
    final reopened = await AppStore.load();
    expect(reopened.settings.group, '1111');
    expect(reopened.grades.single.id, 'concurrent');
    expect(reopened.tasks, isEmpty);
  });

  test(
    'only foreground startup can roll back an interrupted restore',
    () async {
      final prefs = await SharedPreferences.getInstance();
      final old = prefs.getString('data_v1');
      await prefs.setString(
        'journal.restore.undo.v1',
        jsonEncode({
          'data_v1': old,
          'alertLead': 25,
          'widgetEpoch': 3,
          'widgetV2Background': '{}',
        }),
      );
      await prefs.setString('data_v1', '{}');
      await prefs.setInt('alertLead', 2);
      expect((await AppStore.load(background: true)).recoveryRequired, isTrue);
      expect(prefs.containsKey('journal.restore.undo.v1'), isTrue);
      final restored = await AppStore.load();
      expect(restored.grades.single.id, 'g1');
      expect(restored.alertLead, 25);
      expect(prefs.containsKey('journal.restore.undo.v1'), isFalse);
    },
  );
}
