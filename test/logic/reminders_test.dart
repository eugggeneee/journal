import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  final day = DateTime(2026, 12, 16);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings.group = '0000';
    store.settings.onboarded = true;
    store.setBellProfile(
      kBellWeek,
      const BellProfile(slots: {1: BellSlot(start: 500, end: 590)}),
    );
    store.putSchedule(
      DaySchedule(
        date: day,
        group: '0000',
        fetchedAt: day,
        slots: const [
          LessonSlot(
            number: 1,
            entries: [
              LessonEntry(subject: 'А', room: '15', teacher: 'Фамилия'),
              LessonEntry(subject: 'Б', room: '16', teacher: 'Фамилия'),
            ],
          ),
          LessonSlot(
            number: 2,
            entries: [LessonEntry(subject: 'В', room: '', teacher: '')],
          ),
        ],
      ),
    );
  });
  tearDown(() => store.dispose());

  test('Первая по факту, конец дня и перенос звонков', () {
    store.setAlerts(lessons: true, first: true, end: true, lead: 60);
    expect(reminders(store, day), hasLength(1)); // У последней пары нет звонка.
    final slots = store.cachedSchedule('0000', day)!.slots;
    store.putSchedule(
      DaySchedule(
        date: day,
        group: '0000',
        fetchedAt: day,
        slots: [
          LessonSlot(number: 4, entries: slots.first.entries),
          slots.last,
        ],
      ),
    );
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          2: BellSlot(start: 600, end: 690),
          4: BellSlot(start: 800, end: 880),
        },
      ),
    );
    final plan = reminders(store, day);
    expect(plan.map((r) => r.at), [
      DateTime.utc(2026, 12, 16, 6).toLocal(),
      DateTime.utc(2026, 12, 16, 11, 40).toLocal(),
    ]);
    expect(plan.first.title, startsWith('2-я'));
    expect(plan.last.title, 'Пары окончены');
    expect(reminders(store, plan.first.at).single.id, plan.last.id);
    store.setAlerts(lessons: false);
    expect(reminders(store, day).single.id, plan.last.id);
    store.setAlerts(end: false);
    expect(reminders(store, day), isEmpty);
  });

  test(
    'Вечер и утро независимы, выполнение после вечерней сводки отменяет повтор',
    () {
      store.setAlerts(tasks: true, morning: true, morningTime: 7);
      store.saveTask(Task(id: '1', text: 'Скрыто', due: addDays(day, 1)));
      final plan = reminders(store, day);
      expect(plan.map((r) => r.at), [
        DateTime(2026, 12, 16, 19),
        DateTime(2026, 12, 17, 7),
      ]);
      expect(plan.first.id, isNot(plan.last.id));
      expect(reminders(store, plan.first.at).single.title, 'Сдать сегодня');
      store.toggleTask('1');
      expect(reminders(store, plan.first.at), isEmpty);
      store.toggleTask('1');
      store.setAlerts(tasks: false);
      expect(reminders(store, day), isEmpty);
    },
  );

  test('Изначально выключены, настройки остаются на устройстве', () async {
    expect(reminders(store, day), isEmpty);
    store.setAlerts(lessons: true, lead: 15);
    expect(store.exportJson(), isNot(contains('lessonAlerts')));
    final loaded = await AppStore.load();
    expect(loaded.lessonAlerts, isTrue);
    expect(loaded.alertLead, 15);
    loaded.dispose();
  });

  test('Подгруппы, скрытие кабинетов, смена звонков и группы', () {
    store.setAlerts(lessons: true);
    final first = reminders(store, day).single;
    expect(first.at, DateTime.utc(2026, 12, 16, 4, 50).toLocal());
    expect(first.body, isNot(contains('15')));
    expect(reminders(store, first.at), isEmpty);
    store.setAlerts(details: true, lead: 5);
    store.setBellProfile(
      kBellShort,
      const BellProfile(slots: {1: BellSlot(start: 540, end: 600)}),
    );
    store.saveMark(
      DayMark(id: 'short', date: day, lesson: 0, label: kShortDayMark),
    );
    final changed = reminders(store, day).single;
    expect(changed.id, first.id);
    expect(changed.at, DateTime.utc(2026, 12, 16, 5, 55).toLocal());
    expect(changed.body, 'А · 15 / Б · 16');
    expect(changed.route, ymd(day));
    store.setGroup('1111');
    expect(reminders(store, day), isEmpty);
  });

  test('Один срок — одно уведомление без личных записей, отмена и возврат', () {
    store.setAlerts(tasks: true, hour: 20);
    for (final id in ['a', 'b']) {
      store.saveTask(Task(id: id, text: 'Секрет', due: addDays(day, 1)));
    }
    final first = reminders(store, day).single;
    expect(first.at, DateTime(2026, 12, 16, 20));
    expect(first.body, 'Осталось выполнить: 2');
    expect(first.route, 'tasks');
    store.toggleTask('a');
    expect(reminders(store, day).single.body, 'Осталось выполнить: 1');
    store.deleteTask('b');
    expect(reminders(store, day), isEmpty);
    store.toggleTask('a');
    expect(reminders(store, day).single.id, first.id);
    expect(reminders(store, first.at), isEmpty);
  });

  test('Ближайшие 60 сроков независимо от порядка ввода', () {
    store.setAlerts(tasks: true);
    store.tasks = [
      for (int i = 72; i > 0; i--)
        Task(id: '$i', text: 'Задание', due: addDays(day, i)),
    ];
    final plan = reminders(store, day);
    expect(plan.length, 60);
    expect(plan.map((r) => r.id).toSet().length, 60);
    expect(sameDay(plan.first.at, day), isTrue);
    expect(sameDay(plan.last.at, addDays(day, 59)), isTrue);
    store.settings.onboarded = false;
    expect(reminders(store, day), isEmpty);
  });

  test('Личные сроки, пометка, тишина, перенос и отмена', () {
    final task = Task(id: 'x', due: addDays(day, 1), text: 'Секрет');
    store.saveTask(task);
    store.saveMark(DayMark(id: 'y', date: day, lesson: 0, label: 'Личное'));
    store.setPersonal('task/x', 1440 + 22 * 60);
    store.setPersonal(
      'mark/y',
      DateTime(2026, 12, 16, 16, 35).millisecondsSinceEpoch,
    );
    final plan = reminders(store, day);
    expect(plan.map((r) => r.route), ['mark/y', 'task/x']);
    expect(plan.toString(), isNot(contains('Секрет')));
    expect(plan.toString(), isNot(contains('Личное')));
    expect(plan.last.at, DateTime(2026, 12, 16, 22));
    store.setAlerts(quiet: true, respectNight: true);
    expect(reminders(store, day).last.at, DateTime(2026, 12, 17, 7));
    store.saveTask(task.copyWith(due: addDays(day, 2)));
    final moved = reminders(store, day).last;
    expect(moved.id, plan.last.id);
    expect(moved.at, DateTime(2026, 12, 18, 7));
    store.skipAlert(moved.id, moved.at);
    expect(reminders(store, day).single.route, 'mark/y');
    store.deleteMark('y');
    expect(reminders(store, day), isEmpty);
    expect(store.importJson(store.exportJson()), isNull);
    expect(store.personal, isEmpty);
  });
  test('Выбранная пара заменяет общее время, не дублирует его', () {
    store.setPersonal('pair/0000/${ymd(day)}/1', 15);
    final first = reminders(store, day).single;
    expect(first.at, minskInstant(day, 485));
    store.setAlerts(lessons: true, lead: 60);
    expect(reminders(store, day).single, first);
    store.disableAlerts();
    expect(reminders(store, day), isEmpty);
  });

  test('Одна вечерняя сводка, только подтверждённое время и число заданий', () {
    store.setAlerts(tasks: true, digest: true);
    store.saveTask(Task(id: 'a', text: 'Скрыто', due: day));
    final plan = reminders(store, addDays(day, -1));
    expect(plan, hasLength(4));
    expect(plan.first.at, DateTime(2026, 12, 15, 19));
    expect(
      plan.first.body,
      'Первая пара в 08:20 по Минску. Заданий на завтра: 1',
    );
    expect(plan[1].body, contains('не подтверждено'));
    store.toggleTask('a');
    expect(reminders(store, addDays(day, -1)).first.body, endsWith(': 0'));
  });
  test('Категории можно приостановить без потери личного правила', () {
    store.saveTask(Task(id: 'a', text: 'Скрыто', due: day));
    store.setPersonal('task/a', 480);
    store.setAlerts(individualTasks: false);
    expect(reminders(store, day), isEmpty);
    store.setAlerts(individualTasks: true);
    expect(reminders(store, day).single.at, DateTime(2026, 12, 16, 8));
  });

  test(
    'Пометка на паре следует за звонком и не переезжает в другую группу',
    () {
      store.saveMark(DayMark(id: 'exam', date: day, lesson: 1, label: 'Зачёт'));
      store.setPersonal('mark/exam', -15);
      expect(reminders(store, day).single.at, minskInstant(day, 485));
      store.setBellProfile(
        kBellWeek,
        const BellProfile(slots: {1: BellSlot(start: 600, end: 690)}),
      );
      expect(reminders(store, day).single.at, minskInstant(day, 585));
      store.putSchedule(
        DaySchedule(date: day, group: '0000', fetchedAt: day, slots: []),
      );
      expect(reminders(store, day), isEmpty);
      store.setGroup('1111');
      expect(store.personal, isEmpty);
    },
  );
}
