import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/testing.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'beta.17 читает сохранённые данные beta.16 и расписание офлайн',
    () async {
      const oldData = '''
{"app":"journal","version":3,"settings":{"group":"6312","onb":true,"tc":"teal","theme":2,"auto":false,"mot":2,"tourDone":true},"grades":[{"id":"grade0","s":"Математика","v":9,"d":"2026-10-30","k":"Практика","n":"Примечание"}],"absences":[{"id":"absence0","d":"2026-10-30","l":1,"s":"Математика","h":2,"e":true,"n":"Данные пользователя"}],"marks":[{"id":"mark0","d":"2026-10-30","l":2,"t":"Проверочная"}],"tasks":[{"id":"task0","t":"Задание","due":"2026-10-31","s":"Математика","d":"2026-10-30","l":1,"hw":true,"ok":true}]}
''';
      const oldCache = '''
[{"d":"2026-10-30","g":"6312","f":1793390400000,"slots":[{"n":1,"e":[{"s":"Математика","r":"301","t":"Преподаватель"}]}]}]
''';
      SharedPreferences.setMockInitialValues({
        'data_v1': oldData,
        'sched_v1': oldCache,
      });
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final cache = store.cachedSchedule('6312', DateTime(2026, 10, 30));
      expect(store.settings.group, '6312');
      expect(store.settings.themeColor, 'teal');
      expect(store.settings.themeMode, 2);
      expect(store.settings.autoRefresh, isFalse);
      expect(store.settings.motion, 2);
      expect(store.grades.single.value, 9);
      expect(store.grades.single.note, 'Примечание');
      expect(store.absences.single.excused, isTrue);
      expect(store.absences.single.note, 'Данные пользователя');
      expect(store.marks.single.label, 'Проверочная');
      expect(store.tasks.single.done, isTrue);
      expect(cache?.slots.single.entries.single.room, '301');
      final canonical = store.exportMap();
      final source = jsonDecode(oldData) as Map<String, dynamic>;
      for (final section in ['grades', 'absences', 'marks', 'tasks']) {
        expect(canonical[section], source[section]);
      }

      var reads = 0;
      final repo = ScheduleRepo(
        store,
        service: ScheduleService(
          client: MockClient((_) async {
            reads++;
            throw StateError('Без сети');
          }),
        ),
      );
      final offline = await repo.load(DateTime(2026, 10, 30), force: true);
      expect(reads, 1);
      expect(offline.status, DayStatus.ok);
      expect(offline.fromCache, isTrue);
      expect(offline.schedule, same(cache));
      expect(store.exportMap(), canonical);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('data_v1'), oldData);
      expect(prefs.getString('sched_v1'), oldCache);
    },
  );
  testWidgets('уход приложения в фон немедленно сохраняет подгруженный день', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final prefs = await SharedPreferences.getInstance();
    await tester.pumpWidget(
      JournalApp(store: store, repo: ScheduleRepo(store)),
    );
    final date = DateTime(2026, 12, 12);
    store.putSchedule(
      DaySchedule(date: date, group: '6312', slots: const [], fetchedAt: date),
      deferCacheWrite: true,
    );
    expect(store.cachedSchedule('6312', date), isNotNull);
    expect(prefs.getString('sched_v1'), isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
    await tester.pump();
    expect(prefs.getString('sched_v1'), contains('2026-12-12'));
    expect(prefs.getString('data_v1'), isNull);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
