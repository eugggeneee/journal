import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final date = DateTime(2026, 12, 22);
  late AppStore store;
  LessonSlot slot(int n) => LessonSlot(
    number: n,
    entries: [LessonEntry(subject: 'Предмет $n', room: '$n', teacher: '')],
  );
  Finder row(int n) => find.byKey(ValueKey('pult-row-$n'));
  Finder action(int n) => find.byKey(ValueKey('pult-action-$n'));
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('А');
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          1: BellSlot(start: 600, end: 650, breakStart: 620, breakEnd: 625),
          3: BellSlot(start: 690, end: 740),
          5: BellSlot(start: 500, end: 580),
        },
      ),
    );
  });
  tearDown(() => store.dispose());
  Future<void> mount(
    WidgetTester t,
    List<int> ns,
    DateTime now, {
    bool stale = false,
  }) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DayTimeline(
              slots: ns.map(slot).toList(),
              date: date,
              now: now,
              store: store,
              cachedWarning: stale,
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  DateTime at(int minute) => DateTime(2026, 12, 22, minute ~/ 60, minute % 60);
  testWidgets(
    'Sort by actual bell time, then undated rows; stale cache never appears live',
    (t) async {
      await mount(t, [9, 3, 7, 5, 1], at(611));
      expect(t.getTopLeft(row(5)).dy, lessThan(t.getTopLeft(row(1)).dy));
      expect(t.getTopLeft(row(1)).dy, lessThan(t.getTopLeft(row(3)).dy));
      expect(t.getTopLeft(row(3)).dy, lessThan(t.getTopLeft(row(7)).dy));
      expect(t.getTopLeft(row(7)).dy, lessThan(t.getTopLeft(row(9)).dy));
      expect(action(1), findsOneWidget);
      expect(find.text('Идёт сейчас'), findsOneWidget);
      await mount(t, [9, 3, 7, 5, 1], at(611), stale: true);
      expect(find.text('Идёт сейчас'), findsNothing);
      expect(find.text('Сохранено'), findsOneWidget);
      expect(action(5), findsOneWidget);
      expect(find.text('Время звонков не задано'), findsOneWidget);
    },
  );
  testWidgets(
    'Internal break, real window, and unknown intervening bell stay distinct',
    (t) async {
      await mount(t, [1, 3], at(622));
      expect(find.text('Перерыв'), findsOneWidget);
      expect(find.text('3 мин'), findsOneWidget);
      expect(find.text('Перерыв 5 мин · 10:20–10:25'), findsOneWidget);
      await mount(t, [1, 3], at(670));
      expect(find.byKey(const ValueKey('pult-between-3')), findsOneWidget);
      expect(find.text('Окно 40 мин · 10:50–11:30'), findsOneWidget);
      expect(find.text('Идёт сейчас'), findsNothing);
      expect(action(3), findsOneWidget);
      await mount(t, [1, 2, 3], at(670));
      expect(find.byKey(const ValueKey('pult-between-3')), findsNothing);
      expect(find.text('Окно 40 мин · 10:50–11:30'), findsNothing);
    },
  );
  testWidgets(
    'First external group update clears a manual selection even when numbers repeat',
    (t) async {
      await mount(t, [1, 3], at(610));
      await t.tap(row(3));
      await t.pumpAndSettle();
      expect(action(3), findsOneWidget);
      store.setGroup('Б');
      await mount(t, [1, 3], at(610));
      expect(action(1), findsOneWidget);
      expect(action(3), findsNothing);
      await mount(t, [1, 3], DateTime(2026, 12, 23));
      expect(find.text('Идёт сейчас'), findsNothing);
      expect(find.text('По расписанию'), findsOneWidget);
    },
  );
  testWidgets(
    'A vanished selected slot does not restore when the publisher adds its number back',
    (t) async {
      await mount(t, [1, 3], at(610));
      await t.tap(row(3));
      await t.pumpAndSettle();
      expect(action(3), findsOneWidget);
      await mount(t, [1], at(610));
      expect(action(1), findsOneWidget);
      await mount(t, [1, 3], at(610));
      expect(action(1), findsOneWidget);
      expect(action(3), findsNothing);
    },
  );
}
