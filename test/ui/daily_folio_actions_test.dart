import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const subjects = ['История', 'Физика'];
const source = [
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(subject: 'История', room: '101', teacher: 'А. А.'),
      LessonEntry(subject: 'Физика', room: 'Лаборатория 307', teacher: 'Б. Б.'),
    ],
  ),
  LessonSlot(
    number: 4,
    entries: [
      LessonEntry(subject: 'Физика', room: '102', teacher: 'В. В.'),
      LessonEntry(subject: 'Физика', room: '203', teacher: 'Г. Г.'),
    ],
  ),
];
void main() {
  late AppStore s;
  final day = DateTime(2030, 2, 13);
  final date = DateTime(2030, 2, 13, 9, 10);
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    s = await AppStore.load();
    s.settings.group = 'A';
    s.settings.motion = 2;
    s.settings.haptics = false;
    s.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          2: BellSlot(start: 540, end: 600),
          4: BellSlot(start: 660, end: 740),
        },
      ),
    );
    s.putSchedule(
      DaySchedule(group: 'A', date: day, slots: source, fetchedAt: date),
      memoryOnly: true,
    );
  });
  tearDown(() async {
    await s.flushData();
    s.dispose();
  });
  Future<void> mount(
    WidgetTester t, {
    double width = 402,
    double textScale = 1,
    DateTime? now,
    bool cached = false,
  }) async {
    t.view.physicalSize = Size(width, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        builder: (c, nav) => MediaQuery(
          data: MediaQuery.of(c).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: true,
          ),
          child: StoreScope(store: s, repo: ScheduleRepo(s), child: nav!),
        ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: DayTimeline(
              store: s,
              date: day,
              slots: source,
              now: now ?? date,
              cachedWarning: cached,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Finder k(String x) => find.byKey(ValueKey(x));
  Finder child(Finder root, String text) =>
      find.descendant(of: root, matching: find.text(text));
  Future<void> tap(WidgetTester t, Finder f) async {
    expect(f, findsOneWidget);
    await Scrollable.ensureVisible(t.element(f), alignment: .45);
    await t.pumpAndSettle();
    await t.tap(f);
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  }

  testWidgets(
    'вторая подгруппа → отметка ОКР: сохраняется реальный предмет, балл и дата',
    (t) async {
      await mount(t, width: 320, textScale: 2);
      await tap(t, k('pult-subgroup-2-1'));
      final sheet = find.byType(LessonDetails);
      expect(t.widget<LessonDetails>(sheet).initialSubject, subjects[1]);
      await tap(t, child(sheet, 'Добавить отметку по предмету'));
      await tap(
        t,
        find.byWidgetPredicate((w) => w is ChoiceSquare && w.label == '9'),
      );
      await tap(t, find.byType(KindPicker));
      await tap(t, find.text('ОКР'));
      await tap(t, find.text('Сохранить'));
      expect(s.grades, hasLength(1));
      final v = s.grades.single;
      expect(
        [v.subject, v.value, v.kind, v.date],
        [subjects[1], 9, 'ОКР', day],
      );
    },
  );
  testWidgets(
    '⋮ → переключить предмет → домашнее задание, тип и привязка без потери',
    (t) async {
      await mount(t);
      await tap(t, k('pult-action-2'));
      final sheet = find.byType(LessonDetails);
      await tap(t, child(k('subject-pick'), subjects[1]));
      await tap(t, child(sheet, 'Домашнее задание'));
      final field = find.byType(TextField).first;
      await t.enterText(field, 'Глава 4');
      await t.pumpAndSettle();
      await tap(t, find.text('Сохранить'));
      final task = s.tasks.single;
      expect(
        [
          task.subject,
          task.homework,
          task.date,
          task.lesson,
          task.due,
          task.text,
        ],
        [subjects[1], true, day, 2, addDays(day, 1), 'Глава 4'],
      );
    },
  );
  testWidgets(
    'тот же предмет, разные кабинеты: оба видны, заметка о паре не дублирует данные',
    (t) async {
      await mount(t, cached: true);
      await tap(t, k('pult-row-4'));
      expect(find.textContaining('203'), findsOneWidget);
      expect(find.textContaining('102'), findsOneWidget);
      await tap(t, k('pult-subgroup-4-1'));
      expect(k('subject-pick'), findsNothing);
      await tap(t, child(find.byType(LessonDetails), 'Заметка'));
      await t.enterText(find.byType(TextField).first, 'Калькулятор');
      await t.pumpAndSettle();
      await tap(t, find.text('Сохранить'));
      final task = s.tasks.single;
      expect(
        [task.subject, task.homework, task.date, task.lesson, task.due],
        [subjects[1], false, day, 4, day],
      );
    },
  );
  testWidgets(
    'долгое нажатие, разные предметы → пропуск по уважительной; повторное удаление и отмена',
    (t) async {
      await mount(t);
      await t.longPress(k('pult-row-2'));
      await t.pumpAndSettle();
      await tap(t, find.text(subjects[1]).last);
      await tap(t, find.text('По уважительной').last);
      final a = s.absences.single;
      expect(
        [a.subject, a.hours, a.date, a.lesson, a.excused],
        [subjects[1], s.settings.absenceHours, day, 2, true],
      );
      await t.longPress(k('pult-row-2'));
      await t.pumpAndSettle();
      expect(s.absences, isEmpty);
      await tap(t, find.text('Отменить').last);
      expect(s.absences.single.id, a.id);
    },
  );

  testWidgets(
    'смена A → B перед первым внешним обновлением сбрасывает выбранную пару',
    (t) async {
      await mount(t);
      expect(k('pult-subgroup-2-0'), findsOneWidget);
      await tap(t, k('pult-row-4'));
      expect(k('pult-subgroup-4-0'), findsOneWidget);
      s.settings.group = 'B';
      await mount(t);
      expect(k('pult-subgroup-4-0'), findsNothing);
      expect(k('pult-subgroup-2-0'), findsOneWidget);
    },
  );
  testWidgets(
    '⋮ → пометка ОКР привязана к нужной паре и не создаёт числовую отметку',
    (t) async {
      await mount(t);
      await tap(t, k('pult-row-4'));
      await tap(t, k('pult-action-4'));
      await tap(t, child(find.byType(LessonDetails), 'Добавить'));
      await tap(t, find.text('ОКР'));
      await tap(t, find.text('Сохранить'));
      expect(s.grades, isEmpty);
      final m = s.marks.single;
      expect([m.label, m.lesson, m.date], ['ОКР', 4, day]);
    },
  );
  testWidgets(
    'долгое нажатие на тело подгруппы и существующий пропуск другого предмета',
    (t) async {
      await mount(t, width: 320, textScale: 2);
      final subgroup = k('pult-subgroup-2-1');
      await Scrollable.ensureVisible(t.element(subgroup), alignment: .45);
      await t.pumpAndSettle();
      await t.longPress(subgroup);
      await t.pumpAndSettle();
      expect(find.byType(LessonDetails), findsNothing);
      await tap(t, find.text(subjects[0]).last);
      await tap(t, find.text('По уважительной').last);
      final id = s.absences.single.id;
      expect(s.absences.single.subject, subjects[0]);
      await tap(t, subgroup);
      final sheet = find.byType(LessonDetails);
      expect(t.widget<LessonDetails>(sheet).initialSubject, subjects[1]);
      expect(child(sheet, 'Пропуск · История'), findsOneWidget);
      await tap(t, child(sheet, '1 час'));
      expect(
        [
          s.absences.single.id,
          s.absences.single.subject,
          s.absences.single.hours,
        ],
        [id, subjects[0], 1],
      );
    },
  );
}
