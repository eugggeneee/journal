import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/current_lesson.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absence_sheet.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _group = '6312';
const _math = LessonEntry(subject: 'Математика', room: '205', teacher: '');
const _eng = LessonEntry(subject: 'Английский', room: '302', teacher: '');
const _first = LessonSlot(number: 1, entries: [_math]);
const _second = LessonSlot(number: 2, entries: [_eng]);

DaySchedule _schedule(
  DateTime day, {
  List<LessonSlot> slots = const [_first, _second],
  String group = _group,
}) => DaySchedule(date: day, group: group, slots: slots, fetchedAt: day);

void main() {
  final weekday = DateTime(2026, 12, 14);
  const bells = BellProfile(
    slots: {
      1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
      2: BellSlot(start: 620, end: 700),
    },
  );

  LessonSlot? at(
    int minute, {
    DaySchedule? schedule,
    BellProfile profile = bells,
    String group = _group,
    int dayOffset = 0,
  }) => currentLesson(
    now: addDays(weekday, dayOffset).add(Duration(minutes: minute)),
    group: group,
    schedule: schedule ?? _schedule(weekday),
    bells: profile,
  );

  test('current lesson uses half-open bell and inside-break intervals', () {
    for (final (minute, expected) in [
      (499, null),
      (500, 1),
      (544, 1),
      (545, null),
      (554, null),
      (555, 1),
      (599, 1),
      (600, null),
      (619, null),
      (620, 2),
      (699, 2),
      (700, null),
    ]) {
      expect(at(minute)?.number, expected, reason: 'minute $minute');
    }
  });

  test('never guesses the subject on a wrong date or from another group', () {
    expect(at(510, dayOffset: 1), isNull);
    expect(at(510, group: '6313'), isNull);
    expect(at(510, group: ''), isNull);
    expect(at(510, profile: const BellProfile()), isNull);
    expect(at(510, schedule: _schedule(weekday, slots: [])), isNull);
    expect(
      currentLesson(now: weekday, group: _group, schedule: null, bells: bells),
      isNull,
    );
  });

  test('overlapping lessons and different subgroup subjects are ambiguous', () {
    expect(
      at(
        535,
        profile: const BellProfile(
          slots: {
            1: BellSlot(start: 500, end: 600),
            2: BellSlot(start: 530, end: 620),
          },
        ),
      ),
      isNull,
    );
    expect(
      at(
        510,
        schedule: _schedule(
          weekday,
          slots: const [
            LessonSlot(number: 1, entries: [_math, _eng]),
          ],
        ),
      ),
      isNull,
    );
    expect(
      at(
        510,
        schedule: _schedule(
          weekday,
          slots: const [
            LessonSlot(
              number: 1,
              entries: [
                _math,
                LessonEntry(
                  subject: 'Математика',
                  room: '207',
                  teacher: 'А. В.',
                ),
              ],
            ),
          ],
        ),
      )?.subject,
      'Математика',
    );
    expect(
      at(
        510,
        schedule: _schedule(
          weekday,
          slots: const [LessonSlot(number: 1, entries: [])],
        ),
      ),
      isNull,
    );
  });

  late AppStore store;
  late DateTime day;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup(_group);
    final now = minskClock(journalNow());
    day = dateOnly(now);
    final minute = now.hour * 60 + now.minute;
    store.setBellProfile(
      store.bellKeyOn(day),
      BellProfile(slots: {1: BellSlot(start: minute, end: 1440)}),
    );
    store.putSchedule(_schedule(day));
  });

  tearDown(() => store.dispose());

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext) action,
  ) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = const Size(402, 874);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        builder: (context, navigator) => StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: navigator!,
        ),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => action(context),
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
  }

  testWidgets('generic grade prefills the subject but not the grade', (
    tester,
  ) async {
    await open(tester, (context) => showGradeSheet(context));
    expect(
      tester.widget<SubjectPicker>(find.byType(SubjectPicker)).selected,
      'Математика',
    );
    expect(store.grades, isEmpty);
    await tester.tap(find.text('8'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(store.grades.single.subject, 'Математика');
    expect(store.grades.single.value, 8);
    expect(store.grades.single.date, day);
  });

  testWidgets('explicit subject and date override the running lesson', (
    tester,
  ) async {
    await open(
      tester,
      (context) =>
          showGradeSheet(context, subject: 'Физика', date: addDays(day, -1)),
    );
    expect(
      tester.widget<SubjectPicker>(find.byType(SubjectPicker)).selected,
      'Физика',
    );
    await tester.tap(find.text('9'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(store.grades.single.date, addDays(day, -1));
  });

  testWidgets('no current unique lesson means no last-grade guessing', (
    tester,
  ) async {
    store.putSchedule(
      _schedule(
        day,
        slots: const [
          LessonSlot(number: 1, entries: [_math, _eng]),
        ],
      ),
    );
    store.saveGrade(Grade(id: 'old', subject: 'Физика', value: 8, date: day));
    await open(tester, (context) => showGradeSheet(context));
    expect(
      tester.widget<SubjectPicker>(find.byType(SubjectPicker)).selected,
      isEmpty,
    );
  });

  testWidgets(
    'generic absence seeds only the existing pair selector and stays frozen',
    (tester) async {
      await open(tester, (context) => showAbsenceSheet(context));
      expect(find.text('Новый пропуск'), findsOneWidget);
      expect(find.text('Весь день · 2 пары'), findsOneWidget);
      final choices = tester.widgetList<ChoiceSquare>(
        find.byType(ChoiceSquare),
      );
      expect(choices.where((w) => w.selected).map((w) => w.label), ['1']);
      store.putSchedule(
        _schedule(
          day,
          slots: const [
            LessonSlot(number: 1, entries: [_eng]),
            _second,
          ],
        ),
      );
      await tester.tap(find.text('Без уважительной'));
      await tester.pumpAndSettle();
      expect(store.absences.single.lesson, 1);
      expect(store.absences.single.subject, 'Математика');
      expect(store.absences.single.date, day);
    },
  );

  for (final manual in [true, false]) {
    testWidgets('переключение типа из будущей пары, ручной срок $manual', (
      tester,
    ) async {
      final future = addDays(today(), 4);
      await open(
        tester,
        (context) => showTaskSheet(context, lessonDate: future, lesson: 1),
      );
      await tester.enterText(find.byType(TextField), 'Дело');
      await tester.pumpAndSettle();
      if (manual) {
        await tester.tap(find.text('Завтра'));
        await tester.pumpAndSettle();
      }
      for (final title in ['Заметка', 'Домашнее задание', 'Заметка']) {
        await tester.tap(find.text(title).last);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(store.tasks.single.due, manual ? addDays(today(), 1) : future);
    });
  }

  testWidgets('generic homework retains the normal due-date default', (
    tester,
  ) async {
    await open(tester, (context) => showTaskSheet(context));
    expect(
      tester.widget<SubjectPicker>(find.byType(SubjectPicker)).selected,
      'Математика',
    );
    await tester.enterText(find.byType(TextField), 'Параграф 5');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.subject, 'Математика');
    expect(store.tasks.single.lesson, 1);
    expect(store.tasks.single.date, day);
    expect(store.tasks.single.due, addDays(today(), 1));
  });
}
