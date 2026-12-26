import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/absences/absence_heatmap.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:journal/ui/kit/components/record_list.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/tasks/task_tile.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _lazy() => find.byWidgetPredicate((widget) => widget is RecordSliver);
RecordRows<Object?> _rows(WidgetTester tester) =>
    tester.widget<RecordSliver<Object?>>(_lazy().first).rows;

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  return (await AppStore.load())
    ..settings.group = '6312'
    ..settings.onboarded = true
    ..settings.followThemeIcon = false
    ..settings.autoRefresh = false
    ..settings.haptics = false
    ..settings.motion = 2;
}

Future<void> _launch(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(402, 874);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(JournalApp(store: store, repo: ScheduleRepo(store)));
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  expect(finder, findsOneWidget);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _tab(WidgetTester tester, String title) => _tap(
  tester,
  find.widgetWithText(NavigationDestination, title).hitTestable(),
);

Future<void> _release(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  store.dispose();
}

class _Probe extends StatefulWidget {
  const _Probe({super.key, required this.value});
  final int value;

  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  Widget build(BuildContext context) =>
      SizedBox(height: 56, child: Text('Строка ${widget.value}'));
}

void main() {
  testWidgets('80 заданий: предмет, открытые записи и общий сброс', (
    tester,
  ) async {
    final store = await _store();
    store.tasks = [
      for (var i = 0; i < 80; i++)
        Task(
          id: 'f$i',
          text: 'Задача $i',
          due: today(),
          subject: i.isEven ? 'Химия' : 'Физика',
          done: i % 4 == 0,
        ),
    ];
    await _launch(tester, store);
    final heading = find.widgetWithText(SectionHeader, 'Ближайшие задания');
    if (!tester.any(heading)) {
      await tester.scrollUntilVisible(
        heading,
        240,
        scrollable: find.byType(Scrollable).hitTestable().first,
      );
    }
    await _tap(tester, heading);
    await _tap(tester, find.text('Все предметы'));
    await _tap(tester, find.widgetWithText(PopupMenuItem<String>, 'Химия'));
    await _tap(tester, find.text('Только невыполненные'));
    Iterable<String> tasks() =>
        _rows(tester).keys.where((k) => k.startsWith('task-row-f'));
    expect(tasks(), hasLength(20));
    expect(
      tasks().every((k) => int.parse(k.split('task-row-f').last) % 4 == 2),
      isTrue,
    );
    await _tap(tester, find.text('Сбросить фильтр'));
    expect(tasks(), hasLength(80));
    await _release(tester, store);
  });

  testWidgets('300 отметок: диктор читает только окно и тренд', (tester) async {
    final store = await _store();
    await _launch(tester, store);
    final router = tester.state<NavigatorState>(find.byType(Navigator).first);
    final grades = List.generate(
      300,
      (i) => Grade(
        id: 'g$i',
        date: addDays(today(), i),
        subject: 'Химия',
        value: i == 299 ? 9 : 7,
      ),
    );
    router.push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          body: SizedBox(width: 360, child: Spark(grades: grades)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.bySemanticsLabel(RegExp('Показано 30 из 300, .*рост на 2')),
      findsOneWidget,
    );
    expect(_key('g269'), findsNothing);
    expect(_key('g299'), findsOneWidget);
    await _release(tester, store);
  });

  test('снимок кэша замечает изменения mutable-списка и перенос записей', () {
    final projection = RecordProjection<Object, Object>();
    final first = Object();
    final second = Object();
    final data = [first, second];
    var builds = 0;
    Object create(List<Object> snapshot) {
      builds++;
      return Object();
    }

    final a = projection.read(data, create);
    expect(projection.read(data, create), same(a));
    expect(projection.read([...data], create), same(a));
    expect(builds, 1);
    data[1] = Object(); // Изменение без смены списка, длины или позиции.
    final b = projection.read(data, create);
    expect(b, isNot(same(a)));
    expect(projection.read(data.reversed.toList(), create), isNot(same(b)));
    expect(builds, 3);
    data.removeLast();
    projection.read(data, create);
    expect(builds, 4);
  });

  testWidgets(
    '500 строк: делегат строит только viewport, ключ удерживает state',
    (tester) async {
      var built = 0;
      var plan = RecordRows<int>(List.generate(500, (i) => i), (n) => 'row-$n');
      late StateSetter update;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (_, setState) {
                update = setState;
                return CustomScrollView(
                  slivers: [
                    RecordSliver<int>(
                      rows: plan,
                      header: const Text('Журнал'),
                      itemBuilder: (_, __, n, key) {
                        built++;
                        return _Probe(key: key, value: n);
                      },
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      );
      expect(built, inExclusiveRange(0, 40));
      expect(_key('row-499'), findsNothing);
      final state = tester.state(_key('row-2'));
      update(() {
        plan = RecordRows<int>([
          510,
          511,
          for (var n = 0; n < 500; n++)
            if (n != 0) n,
        ], (n) => 'row-$n');
      });
      await tester.pump();
      expect(tester.state(_key('row-2')), same(state));
      expect(_key('row-0'), findsNothing);
      await tester.scrollUntilVisible(_key('row-60'), 420);
      expect(_key('row-60').hitTestable(), findsOneWidget);
      expect(built, lessThan(150));
      expect(_key('row-499'), findsNothing);
    },
  );

  testWidgets('отметки: большой журнал, фильтр, правка и возврат на вкладку', (
    tester,
  ) async {
    final store = await _store();
    final date = today();
    store.grades = [
      for (var i = 0; i < 360; i++)
        Grade(
          id: 'g${(1000 + i)}',
          subject: i.isEven ? 'Алгебра' : 'Геометрия',
          value: i % 10 + 1,
          date: date,
        ),
    ];
    await _launch(tester, store);
    await _tab(tester, 'Отметки');
    await _tap(tester, find.text('Журнал').hitTestable());
    final first = _rows(tester);
    store.setHaptics(true);
    await tester.pumpAndSettle();
    expect(_rows(tester), same(first));
    expect(first.keys.length, 361);
    expect(first.keys.take(3), [
      'month-${monthYear(date)}',
      'gr-g1359',
      'gr-g1358',
    ]);
    expect(find.byType(GradeTile).evaluate().length, lessThan(35));
    expect(_key('gr-g1000'), findsNothing);
    await _tap(tester, find.text('Все предметы').hitTestable());
    await _tap(tester, find.text('Алгебра').hitTestable());
    final filtered = _rows(tester);
    expect(filtered.keys.length, 181);
    expect(filtered.keys[1], 'gr-g1358');
    await _tab(tester, 'Расписание');
    await _tab(tester, 'Отметки');
    expect(_rows(tester), same(filtered));
    expect(find.text('Алгебра').hitTestable(), findsWidgets);
    final changed = store.grades.firstWhere((g) => g.id == 'g1358');
    store.saveGrade(changed.copyWith(subject: 'Геометрия'));
    await tester.pumpAndSettle();
    expect(_rows(tester).keys, isNot(contains('gr-g1358')));
    expect(_rows(tester).keys[1], 'gr-g1356');
    final replacement = Grade(
      id: 'latest',
      subject: 'Алгебра',
      value: 10,
      date: addDays(date, 1),
    );
    store.saveGrade(replacement);
    await tester.pump();
    expect(tester.widget<Reveal>(_key('gr-latest')).animate, isTrue);
    await tester.pumpAndSettle();
    store.deleteGrade('latest');
    await tester.pumpAndSettle();
    expect(_rows(tester).keys, isNot(contains('gr-latest')));
    expect(tester.takeException(), isNull);
    await _release(tester, store);
  });

  testWidgets(
    'пропуски: фильтр, правка, удаление и новый снимок того же размера',
    (tester) async {
      final store = await _store();
      final date = today();
      store.absences = [
        for (var i = 0; i < 320; i++)
          Absence(
            id: 'a$i',
            date: addDays(date, -i),
            lesson: 1,
            subject: 'Предмет $i',
            hours: 2,
            excused: i.isEven,
          ),
      ];
      await _launch(tester, store);
      await _tab(tester, 'Пропуски');
      final currentMonth = DateTime(date.year, date.month);
      final previous = find.byTooltip('Предыдущий месяц');
      final scrollable = find.byType(Scrollable).hitTestable().first;
      if (!tester.any(previous.hitTestable())) {
        await tester.scrollUntilVisible(previous, 180, scrollable: scrollable);
      }
      await _tap(tester, previous);
      final calendarMonth = DateTime(currentMonth.year, currentMonth.month - 1);
      expect(find.text(monthYear(calendarMonth)), findsOneWidget);
      final position = tester.state<ScrollableState>(scrollable).position;
      position.jumpTo(position.minScrollExtent);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Журнал').hitTestable());
      expect(_rows(tester).keys.length, 320);
      expect(_rows(tester).keys.take(2), ['ab-a0', 'ab-a1']);
      expect(_key('ab-a319'), findsNothing);
      await _tap(tester, find.text('Все пропуски').hitTestable());
      await _tap(
        tester,
        find
            .descendant(
              of: find.byType(BottomSheet),
              matching: find.text('По уважительной'),
            )
            .hitTestable(),
      );
      expect(_rows(tester).keys.length, 160);
      final a = store.absences.first;
      store.saveAbsence(a.copyWith(excused: false));
      await tester.pumpAndSettle();
      expect(_rows(tester).keys.first, 'ab-a2');
      store.deleteAbsence('a2');
      await tester.pumpAndSettle();
      expect(_rows(tester).keys.first, 'ab-a4');
      final restored = store.absences
          .map(
            (a) => a.id != 'a4'
                ? a.toJson()
                : a.copyWith(subject: 'Восстановлено').toJson(),
          )
          .toList();
      expect(
        store.importJson(
          jsonEncode(store.exportMap()..['absences'] = restored),
        ),
        isNull,
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('Восстановлено'), findsOneWidget);
      final journalPosition = tester
          .state<ScrollableState>(scrollable)
          .position;
      journalPosition.jumpTo(journalPosition.minScrollExtent);
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Календарь').hitTestable());
      final retainedMonth = find.text(monthYear(calendarMonth));
      if (!tester.any(retainedMonth)) {
        await tester.scrollUntilVisible(
          retainedMonth,
          180,
          scrollable: scrollable,
        );
      }
      // Не оставляем заголовок под панелью у края видимой области.
      await Scrollable.ensureVisible(
        tester.element(retainedMonth),
        alignment: .42,
      );
      await tester.pumpAndSettle();
      expect(find.byType(AbsenceHeatmap), findsOneWidget);
      expect(retainedMonth.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await _release(tester, store);
    },
  );

  testWidgets('календарь пропусков обновляется при прежней ревизии импорта', (
    tester,
  ) async {
    final store = await _store();
    final date = today();
    final original = Absence(
      id: 'restore',
      date: date,
      lesson: 1,
      subject: 'Алгебра',
      hours: 2,
    );
    store.saveAbsence(original);
    await _launch(tester, store);
    await _tab(tester, 'Пропуски');
    Finder cell(int hours) => find.byWidgetPredicate(
      (w) =>
          w is Semantics &&
          w.properties.label == '${date.day}-е число, ${hoursMissed(hours)}',
    );
    final scroll = find.byType(Scrollable).hitTestable().first;
    await tester.scrollUntilVisible(cell(2), 180, scrollable: scroll);
    expect(cell(2), findsOneWidget);
    final version = store.absencesVersion;
    final backup = store.exportMap()
      ..['absences'] = [original.copyWith(hours: 1).toJson()];
    expect(store.importJson(jsonEncode(backup)), isNull);
    expect(store.absencesVersion, version);
    await tester.pumpAndSettle();
    expect(cell(2), findsNothing);
    expect(cell(1), findsOneWidget);
    await _release(tester, store);
  });

  testWidgets(
    'главная → задания: длинный список, редактирование и перенос по id',
    (tester) async {
      final store = await _store();
      final date = today();
      store.tasks = [
        for (var i = 0; i < 340; i++)
          Task(
            id: 't-${1000 + i}',
            text: 'Учебное задание $i',
            due: i < 299 ? addDays(date, -3) : addDays(date, i % 3),
            done: i > 319,
          ),
      ];
      await _launch(tester, store);
      final heading = find.widgetWithText(SectionHeader, 'Ближайшие задания');
      if (!tester.any(heading)) {
        await tester.scrollUntilVisible(
          heading,
          240,
          scrollable: find.byType(Scrollable).hitTestable().first,
        );
      }
      await _tap(tester, heading);
      expect(find.byType(TasksPage), findsOneWidget);
      final rows = _rows(tester);
      expect(rows.keys.length, 345); // 340 заданий + пять заголовков.
      expect(rows.keys.take(3), [
        'task-group-overdue',
        'task-row-t-1000',
        'task-row-t-1001',
      ]);
      expect(find.byType(TaskTile).evaluate().length, lessThan(35));
      expect(_key('task-row-t-1280'), findsNothing);
      await _tap(tester, find.text('Учебное задание 0').hitTestable());
      expect(find.text('Изменить задание'), findsOneWidget);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      nav.pop();
      await tester.pumpAndSettle();
      store.saveTask(store.tasks.first.copyWith(text: 'Исправлено'));
      await tester.pumpAndSettle();
      expect(find.text('Исправлено'), findsOneWidget);
      store.toggleTask('t-1000');
      await tester.pumpAndSettle();
      final moved = _rows(tester).keys;
      expect(moved.where((key) => key == 'task-row-t-1000'), hasLength(1));
      expect(
        moved.indexOf('task-row-t-1000'),
        greaterThan(moved.indexOf('task-group-done')),
      );
      store.saveTask(
        Task(id: 'new', text: 'Свежее задание', due: addDays(date, -4)),
      );
      await tester.pump();
      expect(tester.widget<Reveal>(_key('task-row-new')).animate, isTrue);
      await tester.pumpAndSettle();
      store.deleteTask('new');
      await tester.pumpAndSettle();
      expect(_rows(tester).keys, isNot(contains('task-row-new')));
      expect(tester.takeException(), isNull);
      await _release(tester, store);
    },
  );
}
