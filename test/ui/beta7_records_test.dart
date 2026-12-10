import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppStore store;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
  });

  Future<void> open(
    WidgetTester tester,
    Widget page, {
    Brightness brightness = Brightness.light,
    double scale = 1,
    double width = 402,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 874);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.themeFor('auto', brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            child: navigator!,
          ),
        ),
        home: Scaffold(body: page),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('empty records use full panels in both themes and at 200%', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final item in [
        (const GradesPage(), 'Отметок пока нет'),
        (const AbsencesPage(), 'Пропусков нет'),
        (const TasksPage(), 'Всё сделано'),
      ]) {
        await open(
          tester,
          item.$1,
          brightness: brightness,
          scale: 2,
          width: 320,
        );
        expect(find.byType(ExpressiveState), findsOneWidget);
        expect(find.text(item.$2), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('grade journal can edit a mark and subject goal can be set', (
    tester,
  ) async {
    store.saveGrade(
      Grade(id: 'g1', subject: 'Алгебра', value: 8, date: today()),
    );
    await open(tester, const GradesPage());
    await tester.tap(find.text('Журнал'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Алгебра'));
    await tester.pumpAndSettle();
    expect(find.text('Изменить отметку'), findsOneWidget);
    final nine = find.bySemanticsLabel('Отметка 9').hitTestable();
    expect(nine, findsOneWidget);
    await tester.tap(nine);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(store.grades.single.value, 9);
    await tester.tap(find.text('Предметы'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Алгебра'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Цель по предмету'));
    await tester.tap(find.text('Цель по предмету'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Средний балл 10'));
    await tester.pumpAndSettle();
    expect(store.settings.goals['Алгебра'], 10);
    expect(find.byType(ExpressiveProgress), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('absence journal filters reasons without losing calendar month', (
    tester,
  ) async {
    final t = today();
    store.saveAbsence(
      Absence(id: 'a1', date: t, lesson: 1, subject: 'Алгебра', hours: 2),
    );
    store.saveAbsence(
      Absence(
        id: 'a2',
        date: t,
        lesson: 2,
        subject: 'Физика',
        hours: 1,
        excused: true,
      ),
    );
    await open(tester, const AbsencesPage(), brightness: Brightness.dark);
    final previous = find.byTooltip('Предыдущий месяц');
    await tester.ensureVisible(previous);
    await tester.tap(previous);
    await tester.pumpAndSettle();
    final priorMonth = monthYear(DateTime(t.year, t.month - 1));
    expect(find.text(priorMonth), findsOneWidget);
    await tester.drag(find.byType(CustomScrollView), const Offset(0, 1000));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Журнал'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Все пропуски'));
    await tester.pumpAndSettle();
    final selected = find.descendant(
      of: find.byType(BottomSheet),
      matching: find.text('По уважительной'),
    );
    await tester.tap(selected);
    await tester.pumpAndSettle();
    expect(find.textContaining('Физика'), findsOneWidget);
    expect(find.textContaining('Алгебра'), findsNothing);
    await tester.tap(find.text('Календарь'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('Предыдущий месяц'));
    expect(find.text(priorMonth), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('tasks remain editable, can be completed and undone', (
    tester,
  ) async {
    store.saveTask(
      Task(
        id: 't1',
        text: 'Решить пример',
        due: addDays(today(), 1),
        subject: 'Алгебра',
      ),
    );
    await open(tester, const TasksPage(), brightness: Brightness.dark);
    await tester.tap(find.text('Решить пример'));
    await tester.pumpAndSettle();
    expect(find.text('Изменить задание'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Проверить пример');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.text, 'Проверить пример');
    await tester.tap(find.bySemanticsLabel('Отметить выполненным'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.done, isTrue);
    expect(find.text('Выполнено'), findsOneWidget);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.done, isFalse);
    expect(tester.takeException(), isNull);
  });
}
