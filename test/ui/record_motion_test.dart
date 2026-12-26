import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:journal/ui/kit/components/record_list.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/tasks/task_tile.dart';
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
  store.saveTask(
    Task(id: 'a', text: 'Пример A', subject: 'Алгебра', due: today()),
  );
  store.saveTask(
    Task(id: 'b', text: 'Пример B', subject: 'Физика', due: today()),
  );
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
            of: find.byKey(ValueKey('task-row-$id')),
            matching: find.byType(SizeTransition),
          )
          .first,
    )
    .sizeFactor
    .value;

Finder _row(String id) => find.byKey(ValueKey('task-row-$id'));
Finder _check(String id) =>
    find.descendant(of: _row(id), matching: find.byType(TaskCheck));

double _stamp(WidgetTester t, String id) => t
    .widget<Transform>(find.byKey(ValueKey('task-stamp-$id')))
    .transform
    .entry(0, 0);

void _oneSurface(WidgetTester t, String id) {
  final row = find
      .ancestor(of: _row(id), matching: find.byType(JournalGroupRow))
      .first;
  expect(t.widget<JournalGroupRow>(row).ownsSurface, isTrue);
  expect(
    find.descendant(of: row, matching: find.byType(Material)),
    findsOneWidget,
  );
  expect(
    find.descendant(of: row, matching: find.byType(ClipRRect)),
    findsOneWidget,
  );
}

List<String> _keys(WidgetTester t) => t
    .widget<RecordSliver<Object?>>(
      find.byWidgetPredicate((w) => w is RecordSliver),
    )
    .rows
    .keys;

void main() {
  testWidgets(
    'видимые задания сохраняют state при переносе и быстром возврате',
    (t) async {
      final store = await _mount(t, reduce: false);
      expect(_factor(t, 'a'), 1);
      expect(_factor(t, 'b'), 1);
      final a = t.element(_check('a'));
      final b = t.element(_check('b'));
      await t.tap(_check('a'));
      await t.pump();
      expect(store.tasks.where((task) => task.done).single.id, 'a');
      expect(_keys(t), [
        'task-group-today',
        'task-row-b',
        'task-group-done',
        'task-row-a',
      ]);
      expect(t.element(_check('a')), same(a));
      expect(t.element(_check('b')), same(b));
      expect(_factor(t, 'a'), 1);
      expect(_factor(t, 'b'), 1);
      await t.pump(const Duration(milliseconds: 45));
      _oneSurface(t, 'a');
      _oneSurface(t, 'b');
      final moving = _stamp(t, 'a');
      expect(moving, inExclusiveRange(1.0, 1.056));
      expect(_stamp(t, 'b'), 1);
      // The row is already readable at its real destination. A second tap
      // must act on this exact live task, not a copied outgoing card.
      await t.tap(_check('a'));
      await t.pump();
      expect(store.tasks.where((task) => task.done), isEmpty);
      expect(_keys(t), ['task-group-today', 'task-row-a', 'task-row-b']);
      expect(t.element(_check('a')), same(a));
      expect(t.element(_check('b')), same(b));
      _oneSurface(t, 'a');
      _oneSurface(t, 'b');
      expect(_stamp(t, 'a'), closeTo(moving, .0001));
      await t.pumpAndSettle();
      expect(_stamp(t, 'a'), 1);
      expect(_stamp(t, 'b'), 1);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );

  testWidgets('смена группы мгновенна при системном уменьшении движения', (
    t,
  ) async {
    final store = await _mount(t, reduce: true);
    final a = t.element(_check('a'));
    store.toggleTask('a');
    await t.pump();
    expect(t.element(_check('a')), same(a));
    expect(_factor(t, 'a'), 1);
    expect(_factor(t, 'b'), 1);
    expect(_stamp(t, 'a'), 1);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });

  testWidgets(
    'двойной callback до кадра оставляет верную отмену и не теряет правку',
    (t) async {
      final store = await _mount(t, reduce: false);
      Task live() => store.tasks.singleWhere((task) => task.id == 'a');
      final callback = t
          .widget<InkResponse>(
            find
                .descendant(of: _check('a'), matching: find.byType(InkResponse))
                .first,
          )
          .onTap!;
      callback();
      callback();
      expect(live().done, isFalse);
      await t.pumpAndSettle();
      expect(find.text('Задание снова открыто'), findsOneWidget);
      store.saveTask(live().copyWith(text: 'Правка после переключения'));
      await t.pumpAndSettle();
      await t.tap(find.text('Отменить').hitTestable());
      await t.pumpAndSettle();
      expect(live().done, isTrue);
      expect(live().text, 'Правка после переключения');
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
      store.dispose();
    },
  );

  testWidgets('фильтры не запускают повторный вход известных задач', (t) async {
    final store = await _mount(t, reduce: false);
    final select = t
        .widget<PopupMenuButton<String>>(find.byType(PopupMenuButton<String>))
        .onSelected!;
    select('Физика');
    await t.pump();
    expect(_row('a'), findsNothing);
    expect(_factor(t, 'b'), 1);
    select('');
    await t.pump();
    expect(_factor(t, 'a'), 1);
    expect(_factor(t, 'b'), 1);
    store.saveTask(
      Task(id: 'c', text: 'Новая задача', subject: 'Алгебра', due: today()),
    );
    await t.pump();
    expect(t.widget<Reveal>(_row('c')).animate, isTrue);
    expect(_factor(t, 'c'), lessThan(1));
    select('Физика');
    await t.pump();
    expect(_row('c'), findsNothing);
    select('');
    await t.pump();
    expect(_factor(t, 'c'), 1);
    expect(t.widget<Reveal>(_row('c')).animate, isFalse);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    store.dispose();
  });
}
