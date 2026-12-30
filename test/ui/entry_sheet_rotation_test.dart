import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absence_sheet.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/settings/bells_sheet.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _subject = 'Информационные технологии и электронная коммерция';
const _draft = 'Набранный текст при повороте';
const _portrait = Size(390, 844);
const _wide = Size(844, 390);
const _small = Size(640, 320);

Future<void> _open(
  WidgetTester tester,
  AppStore store,
  Future<void> Function(BuildContext) action, {
  Size size = _portrait,
  Brightness theme = Brightness.light,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('default', theme),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: const TextScaler.linear(2),
          disableAnimations: true,
        ),
        child: StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: navigator!,
        ),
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
  expect(tester.takeException(), isNull);
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.35);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _typeWithKeyboard(WidgetTester tester, double keyboard) async {
  final field = find.byType(TextField);
  await tester.ensureVisible(field);
  await tester.enterText(field, _draft);
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _rotate(
  WidgetTester tester,
  Size size, {
  required double keyboard,
  bool expectFocus = true,
}) async {
  tester.view
    ..physicalSize = size
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
  final field = find.byType(EditableText);
  expect(tester.widget<EditableText>(field).controller.text, _draft);
  if (expectFocus)
    expect(tester.widget<EditableText>(field).focusNode.hasFocus, isTrue);
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  expect(tester.getCenter(field).dy, lessThan(size.height - keyboard));
  expect(tester.takeException(), isNull);
}

Future<void> _closeKeyboard(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  tester.view.viewInsets = FakeViewPadding.zero;
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void main() {
  late AppStore store;
  late DateTime day;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
    day = today();
    store.putSchedule(
      DaySchedule(
        date: addDays(day, -1),
        group: '6312',
        fetchedAt: day,
        slots: const [
          LessonSlot(
            number: 3,
            entries: [LessonEntry(subject: _subject, room: '205', teacher: '')],
          ),
        ],
      ),
    );
  });
  tearDown(() => store.dispose());

  testWidgets(
    'Длинный заголовок звонков не выталкивает действие за край шторки',
    (t) async {
      await _open(
        t,
        store,
        (context) => showBellsSheet(context, DateTime(2026, 12, 22)),
        size: const Size(320, 568),
      );
      final handle = find.byKey(const ValueKey('journal-sheet-handle'));
      for (final h in [280.0, 560.0, 280.0]) {
        await t.tap(handle);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        expect(t.getSize(find.byType(BottomSheet)).height, closeTo(h, 1));
        expect(find.text('Настроить звонки').hitTestable(), findsOneWidget);
        expect(find.text('Звонки').hitTestable(), findsOneWidget);
      }
      await t.binding.handlePopRoute();
      await t.pumpAndSettle();
    },
  );

  testWidgets('Два положения защищённой формы, 320 dp и 200%', (t) async {
    final grade = Grade(id: 'test', subject: _subject, value: 7, date: day);
    store.saveGrade(grade);
    await _open(
      t,
      store,
      (context) => showGradeSheet(context, edit: grade),
      size: const Size(320, 568),
    );
    final handle = find.byKey(const ValueKey('journal-sheet-handle'));
    final panel = find.byType(BottomSheet);
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(t.getSize(panel).height, closeTo(280, 2));
    expect(t.takeException(), isNull);
    await t.drag(handle, const Offset(0, 245));
    await t.pumpAndSettle();
    expect(t.getSize(panel).height, closeTo(280, 2));
    await t.tap(handle);
    await t.pumpAndSettle();
    expect(t.getSize(panel).height, closeTo(560, 2));
    expect(store.grades.single.value, 7);
    await t.binding.handlePopRoute();
    await t.pumpAndSettle();
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'grade edit keeps chosen date, score and draft through both orientations',
    (tester) async {
      final grade = Grade(id: 'grade', subject: _subject, value: 7, date: day);
      store.saveGrade(grade);
      await _open(tester, store, (c) => showGradeSheet(c, edit: grade));
      await _tap(
        tester,
        find.descendant(of: find.byType(GradePad), matching: find.text('8')),
      );
      await _tap(tester, find.text('Вчера'));
      await _typeWithKeyboard(tester, 280);
      await _rotate(tester, _wide, keyboard: 185);
      await _rotate(tester, _portrait, keyboard: 280);
      await _closeKeyboard(tester);
      await _tap(tester, find.text('Готово'));
      expect(store.grades.single.id, 'grade');
      expect(store.grades.single.value, 8);
      expect(store.grades.single.date, addDays(day, -1));
      expect(store.grades.single.note, _draft);
    },
  );

  testWidgets(
    'absence edit keeps date, selected pair and draft through rotation',
    (tester) async {
      final absence = Absence(
        id: 'absence',
        date: day,
        lesson: 2,
        subject: _subject,
        hours: 2,
        excused: false,
      );
      store.saveAbsence(absence);
      await _open(
        tester,
        store,
        (c) => showAbsenceSheet(c, edit: absence),
        theme: Brightness.dark,
      );
      await _tap(tester, find.text('Вчера'));
      await _tap(tester, find.text('3'));
      await _typeWithKeyboard(tester, 280);
      await _rotate(tester, _wide, keyboard: 185);
      await _rotate(tester, _small, keyboard: 185);
      await _closeKeyboard(tester);
      await _tap(tester, find.text('Готово'));
      expect(store.absences.single.id, 'absence');
      expect(store.absences.single.lesson, 3);
      expect(store.absences.single.date, addDays(day, -1));
      expect(store.absences.single.note, _draft);
    },
  );

  testWidgets(
    'landscape-start task edit keeps deadline, bound pair and draft with keyboard',
    (tester) async {
      final task = Task(
        id: 'task',
        text: 'Текст записи',
        due: day,
        subject: _subject,
        date: day,
        lesson: 2,
        homework: true,
      );
      store.saveTask(task);
      await _open(
        tester,
        store,
        (c) => showTaskSheet(c, edit: task),
        size: _wide,
        theme: Brightness.dark,
      );
      await _tap(tester, find.text('Завтра'));
      await _typeWithKeyboard(tester, 185);
      await _rotate(tester, _portrait, keyboard: 280);
      await _rotate(tester, _small, keyboard: 185);
      await _closeKeyboard(tester);
      await _tap(tester, find.text('Готово'));
      expect(store.tasks.single.id, 'task');
      expect(store.tasks.single.lesson, 2);
      expect(store.tasks.single.date, day);
      expect(store.tasks.single.due, addDays(day, 1));
      expect(store.tasks.single.text, _draft);
    },
  );
}
