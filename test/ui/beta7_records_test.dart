import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/components/empty_records.dart';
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
    double height = 874,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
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

  testWidgets('empty marks and absences are open on both themes at 200%', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final (page, heading, illustration, action, dialog) in [
        (
          const GradesPage(),
          'Пока нет отметок',
          Icons.menu_book_rounded,
          'Добавить отметку',
          'Новая отметка',
        ),
        (
          const AbsencesPage(),
          'Пропусков нет',
          Icons.calendar_month_rounded,
          'Пропуск',
          'Новый пропуск',
        ),
      ]) {
        await open(
          tester,
          page,
          brightness: brightness,
          scale: 2,
          width: 320,
          height: 480,
        );
        final body = find.byType(EmptyRecords);
        expect(body, findsOneWidget);
        expect(find.byType(ExpressiveState), findsNothing);
        expect(find.text(heading).hitTestable(), findsOneWidget);
        // В тесном окне с доступным шрифтом допускается прокрутка:
        // редакционный текст больше не уменьшается до крошечного размера.
        expect(
          find.descendant(
            of: body,
            matching: find.byIcon(Icons.star_outline_rounded),
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        final add = find.descendant(of: body, matching: find.text(action));
        await tester.ensureVisible(add);
        await tester.pumpAndSettle();
        expect(add.hitTestable(), findsOneWidget);
        await tester.tap(add);
        await tester.pumpAndSettle();
        expect(find.text(dialog), findsOneWidget);
        expect(tester.takeException(), isNull);

        await open(tester, page, brightness: brightness);
        expect(find.byType(Scrollable), findsNothing);
        expect(
          find.descendant(of: body, matching: find.byIcon(illustration)),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('empty absence journal still opens semester details', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final height in [480.0, 380.0]) {
        await open(
          tester,
          const AbsencesPage(),
          brightness: brightness,
          width: 320,
          height: height,
          scale: 2,
        );
        final details = find.text('Подробнее о семестре');
        await tester.ensureVisible(details);
        await tester.pumpAndSettle();
        expect(details.hitTestable(), findsOneWidget);
        await tester.tap(details);
        await tester.pumpAndSettle();
        expect(find.byType(EmptyRecords), findsOneWidget);
        expect(find.text('Период'), findsOneWidget);
        expect(details.hitTestable(), findsNothing);
        final settings = find.text('Настройки семестра');
        expect(settings, findsOneWidget);
        await Scrollable.ensureVisible(tester.element(settings), alignment: .5);
        await tester.pumpAndSettle();
        expect(settings.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('80 заданий, фильтр предмета, незавершённые и сброс', (
    tester,
  ) async {
    for (int i = 0; i < 80; i++) {
      store.tasks.add(
        Task(
          id: '$i',
          text: 'Задача $i',
          due: today(),
          subject: i.isEven ? 'Тест А' : 'Тест Б',
          done: i % 3 == 0,
        ),
      );
    }
    await open(tester, const TasksPage());
    await tester.tap(find.byTooltip('Фильтр по предмету'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Тест А').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Только невыполненные'));
    await tester.pumpAndSettle();
    expect(find.text('Задача 2'), findsOneWidget);
    expect(find.text('Задача 1'), findsNothing);
    await tester.tap(find.text('Сбросить фильтр'));
    await tester.pumpAndSettle();
    expect(find.text('Задача 1'), findsOneWidget);
    expect(find.text('Все предметы'), findsOneWidget);
  });

  testWidgets('300 отметок не превращаются в 300 подписей', (tester) async {
    final grades = List.generate(
      300,
      (i) => Grade(
        id: 'g$i',
        subject: 'Тест',
        date: addDays(today(), i),
        value: i % 10 + 1,
      ),
    );
    await open(tester, Scaffold(body: Spark(grades: grades)), width: 360);
    expect(find.byKey(const ValueKey('g0')), findsNothing);
    expect(find.byKey(const ValueKey('g299')), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Показано 30 из 300')), findsOneWidget);
  });

  testWidgets('empty tasks keep their existing presentation', (tester) async {
    await open(tester, const TasksPage(), width: 320, height: 480, scale: 2);
    expect(find.byType(ExpressiveState), findsOneWidget);
    expect(find.byType(EmptyRecords), findsNothing);
    expect(find.text('Всё сделано'), findsNothing);
    expect(find.text('Добавьте первое задание'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Редактор отметки открывается и закрывается без скачков', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(360, 780);
    addTearDown(tester.view.reset);
    final grade = Grade(id: 'g1', subject: 'Алгебра', value: 6, date: today());
    store.saveGrade(grade);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        child: MaterialApp(
          theme: AppTheme.themeFor('auto', Brightness.dark),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showGradeSheet(context, edit: grade),
                child: const Text('Правка'),
              ),
            ),
          ),
        ),
      ),
    );
    final sheet = find.byType(BottomSheet);
    double top() =>
        sheet.evaluate().isEmpty ? 780 : tester.getTopLeft(sheet).dy;
    Future<void> track(bool opening, int frames) async {
      await tester.pump();
      var prev = top();
      for (var i = 0; i < frames; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        final y = top();
        final step = opening ? prev - y : y - prev;
        expect(step, inInclusiveRange(-0.1, 115.0), reason: 'Кадр $i');
        prev = y;
      }
    }

    for (final frames in [26, 10]) {
      await tester.tap(find.text('Правка'));
      await track(true, frames);
      expect(find.text('Изменить отметку'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await track(false, 23);
      expect(sheet, findsNothing);
      expect(store.grades.single.value, 6);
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
    final kind = find.text('Не указан');
    await tester.ensureVisible(kind);
    await tester.tap(kind);
    await tester.pumpAndSettle();
    await tester.tap(find.text(Grade.okrKind).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(store.grades.single.value, 9);
    expect(store.grades.single.isOkr, isTrue);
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
