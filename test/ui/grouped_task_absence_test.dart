import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> start(
    WidgetTester tester,
    AppStore store,
    Widget screen,
    Brightness brightness,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', brightness),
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
        home: Scaffold(body: screen),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'группы заданий и их действия доступны при 200% · ${brightness.name}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        store.saveTask(
          Task(
            id: 'a',
            text: 'Решить пример',
            subject: 'Алгебра',
            due: today(),
          ),
        );
        store.saveTask(
          Task(
            id: 'b',
            text: 'Повторить правило',
            subject: 'Биология',
            due: today(),
          ),
        );
        await start(tester, store, const TasksPage(), brightness);
        expect(
          find.byKey(const ValueKey('task-filters-group')),
          findsOneWidget,
        );
        final row = find.byKey(const ValueKey('task-arrival-today:a'));
        await tester.ensureVisible(row);
        final check = find.descendant(
          of: row,
          matching: find.bySemanticsLabel('Отметить выполненным'),
        );
        await tester.ensureVisible(check);
        await tester.tap(check);
        await tester.pumpAndSettle();
        expect(store.tasks.where((t) => t.id == 'a').single.done, isTrue);
        expect(
          find.byKey(const ValueKey('task-arrival-today:b')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets(
      'сводка пропусков и сведения о семестре читаются при 200% · ${brightness.name}',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        store.saveAbsence(
          Absence(
            id: 'a',
            date: today(),
            lesson: 1,
            subject: 'Алгебра',
            hours: 2,
          ),
        );
        await start(tester, store, const AbsencesPage(), brightness);
        expect(
          find.byKey(const ValueKey('absence-summary-group')),
          findsOneWidget,
        );
        final track = find.text('За семестр');
        await tester.ensureVisible(track);
        await tester.pumpAndSettle();
        await tester.tap(track);
        await tester.pumpAndSettle();
        final group = find.byKey(const ValueKey('semester-details-group'));
        expect(group, findsOneWidget);
        expect(
          find.descendant(of: group, matching: find.text('Период')),
          findsOneWidget,
        );
        expect(
          find.descendant(of: group, matching: find.text('Осталось до лимита')),
          findsOneWidget,
        );
        expect(tester.widget<JournalGroup>(group).children, hasLength(3));
        expect(tester.takeException(), isNull);
      },
    );
  }
}
