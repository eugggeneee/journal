import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _MarkerFailure extends InMemorySharedPreferencesStore {
  _MarkerFailure() : super.empty();
  bool fail = true;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (fail && key == 'flutter.widgetV2Schema') {
      fail = false;
      return false;
    }
    return super.setValue(type, key, value);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const oldSettings = {
    'widgetArt': false,
    'widgetMore': true,
    'widgetTheme': 'red',
    'widgetTimes': false,
    'widgetHighlight': false,
    'widgetDigitsOnly': true,
  };
  final date = DateTime(2026, 12, 22);
  Future<AppStore> seed() async {
    SharedPreferences.setMockInitialValues({});
    final s = await AppStore.load();
    s.settings.onboarded = true;
    s.setGroup('6312');
    s.saveGrade(
      Grade(id: 'g', subject: 'Экономика', value: 8, date: date, kind: 'ОКР'),
    );
    s.saveTask(Task(id: 't', text: 'Отчёт', due: date));
    s.saveAbsence(
      Absence(id: 'a', date: date, lesson: 2, subject: 'Экономика', hours: 2),
    );
    s.saveMark(DayMark(id: 'm', date: date, lesson: 2, label: 'Практика'));
    s.setPersonal('task/t', 500);
    await s.flushData();
    return s;
  }

  test('interrupted local migration keeps records available; an explicit foreground retry completes without widening permission', () async {
    final platform = _MarkerFailure();
    await platform.setValue('Bool', 'flutter.widgetPrivate', false);
    SharedPreferencesStorePlatform.instance = platform;
    SharedPreferences.resetStatic();
    final foreground = await AppStore.load();
    final old = await AppStore.load(background: true);
    addTearDown(foreground.dispose);
    addTearDown(old.dispose);
    expect(foreground.widgetV2Ready, false);
    foreground.saveGrade(
      Grade(id: 'g', subject: 'Информатика', value: 9, date: date),
    );
    await foreground.flushData();
    expect(await old.retryWidgetMigration(), false);
    expect(await foreground.retryWidgetMigration(), true);
    expect(foreground.widgetV2Personal, false);
    expect(foreground.grades.single.value, 9);
    expect(old.currentWidgetEpoch, false);
  });
  test('upgrade only touches exact retired names; records, recovery originals, reminders and arbitrary files untouched', () async {
    final s = await seed();
    final js = jsonEncode(s.exportMap());
    s.dispose();
    const cache = '[{"d":"2026-12-22","g":"6312","f":222,"slots":[]}]';
    SharedPreferences.setMockInitialValues({
      'data_v1': js,
      'sched_v1': cache,
      'data_v1_recovery.older': 'forensic',
      'skippedAlerts': ['111/9000'],
      'personalAlerts': ['500|task/t'],
      'watchGeneration': 444,
      'widgetPrivate': false,
      'widgetRooms': false,
      'widgetEpoch': 8,
      'backgroundWidgets': 'personal',
      'widgetRefreshResult:2026-12-22': 'obsolete',
      'widgetRefreshResult:staging': 'not ours',
      ...oldSettings,
    });
    final upgraded = await AppStore.load();
    addTearDown(upgraded.dispose);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('data_v1'), js);
    expect(prefs.getString('sched_v1'), cache);
    expect(upgraded.grades.single.isOkr, true);
    expect(upgraded.tasks.single.id, 't');
    expect(upgraded.marks.single.id, 'm');
    expect(upgraded.absences.single.hours, 2);
    expect(prefs.getString('data_v1_recovery.older'), 'forensic');
    expect(prefs.getStringList('personalAlerts'), ['500|task/t']);
    expect(prefs.getStringList('skippedAlerts'), ['111/9000']);
    expect(upgraded.watchGeneration, 444);
    expect(upgraded.widgetV2Ready, true);
    expect(upgraded.widgetV2Rooms, false);
    expect(upgraded.widgetV2Personal, false);
    expect(upgraded.widgetEpoch, 9);
    for (final key in [
      ...oldSettings.keys,
      'widgetPrivate',
      'widgetRooms',
      'widgetRefreshResult:2026-12-22',
      'backgroundWidgets',
    ]) {
      expect(prefs.containsKey(key), false, reason: key);
    }
    expect(prefs.getString('widgetRefreshResult:staging'), 'not ours');
    final again = await AppStore.load();
    addTearDown(again.dispose);
    expect(again.widgetEpoch, 9);
  });
  test('old .journal remains importable; new backups do not export widget configuration or disclosure', () async {
    final s = await seed();
    addTearDown(s.dispose);
    final copy = s.exportJournal();
    final body = jsonDecode(copy.substring(copy.indexOf('\n') + 1)) as Map;
    (body['preferences'] as Map).addAll(oldSettings);
    s.setWidgetDisclosure(personal: false, rooms: false);
    expect(await s.importJournal('JOURNAL/1\n${jsonEncode(body)}'), isNull);
    expect(s.widgetV2Personal || s.widgetV2Rooms, false);
    expect(s.exportJournal(), copy);
    expect(s.grades.single.id, 'g');
    (body['preferences'] as Map)['widgetTimes'] = 'wrong';
    expect(await s.importJournal('JOURNAL/1\n${jsonEncode(body)}'), isNotNull);
    expect(s.exportJournal(), copy);
  });
  test('only foreground completes interrupted old restore with retired preference before migration', () async {
    final s = await seed();
    final good = jsonEncode(s.exportMap());
    s.dispose();
    final oldUndo = jsonEncode({
      'data_v1': good,
      'widgetTimes': false,
      'backgroundWidgets': 'sensitive',
      'widgetEpoch': 26,
    });
    SharedPreferences.setMockInitialValues({
      'data_v1': 'bad',
      'journal.restore.undo.v1': oldUndo,
    });
    final background = await AppStore.load(background: true);
    expect(background.recoveryRequired, true);
    expect(background.widgetV2Ready, false);
    background.dispose();
    final repaired = await AppStore.load();
    addTearDown(repaired.dispose);
    expect(repaired.recoveryRequired, false);
    expect(repaired.grades.single.value, 8);
    expect(repaired.widgetEpoch, 27);
    expect(repaired.widgetV2Personal, false);
    final prefs = await SharedPreferences.getInstance();
    for (final k in [
      'widgetTimes',
      'backgroundWidgets',
      'journal.restore.undo.v1',
    ]) {
      expect(prefs.containsKey(k), false);
    }
  });
  test('fresh defaults allow home fields; explicit local privacy or interrupted migration cannot be widened', () async {
    SharedPreferences.setMockInitialValues({});
    final fresh = await AppStore.load();
    expect(fresh.widgetV2Personal && fresh.widgetV2Rooms, true);
    fresh.setWidgetDisclosure(personal: false);
    expect(fresh.widgetV2Personal, false);
    fresh.dispose();
    SharedPreferences.setMockInitialValues({
      'widgetV2Personal': false,
      'widgetV2Rooms': false,
    });
    final resumed = await AppStore.load();
    expect(resumed.widgetV2Personal || resumed.widgetV2Rooms, false);
    resumed.dispose();
  });
}
