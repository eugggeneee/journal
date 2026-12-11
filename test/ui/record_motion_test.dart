import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<AppStore> _mount(WidgetTester tester, {required bool reduce}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  final original = Motion.level;
  Motion.level = 0;
  addTearDown(() => Motion.level = original);
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(400, 800);
  addTearDown(tester.view.reset);
  store.saveTask(Task(id: 'a', text: 'Пример A', due: today()));
  store.saveTask(Task(id: 'b', text: 'Пример B', due: today()));
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor('auto', Brightness.light),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduce),
        child: StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: navigator!,
        ),
      ),
      home: const TasksPage(),
    ),
  );
  await tester.pumpAndSettle();
  return store;
}

double _factor(WidgetTester tester, String id) => tester
    .widget<SizeTransition>(
      find
          .descendant(
            of: find.byKey(ValueKey('task-arrival-$id')),
            matching: find.byType(SizeTransition),
          )
          .first,
    )
    .sizeFactor
    .value;

void main() {
  testWidgets('в журнале движется только задание, сменившее группу', (
    tester,
  ) async {
    final store = await _mount(tester, reduce: false);
    expect(_factor(tester, 'today:a'), 1);
    expect(_factor(tester, 'today:b'), 1);

    store.toggleTask('a');
    await tester.pump();
    expect(find.byKey(const ValueKey('task-arrival-today:a')), findsNothing);
    expect(_factor(tester, 'today:b'), 1);
    expect(_factor(tester, 'done:a'), lessThan(1));
    await tester.pump(const Duration(milliseconds: 110));
    expect(_factor(tester, 'done:a'), inExclusiveRange(0.0, 1.0));
    await tester.pumpAndSettle();
    expect(_factor(tester, 'done:a'), 1);
    expect(store.tasks.where((task) => task.done).single.id, 'a');
    expect(tester.takeException(), isNull);
  });

  testWidgets('смена группы мгновенна при системном уменьшении движения', (
    tester,
  ) async {
    final store = await _mount(tester, reduce: true);
    store.toggleTask('a');
    await tester.pump();
    expect(_factor(tester, 'today:b'), 1);
    expect(_factor(tester, 'done:a'), 1);
    expect(tester.takeException(), isNull);
  });
}
