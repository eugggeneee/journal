import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grade_calculator_sheet.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late AppStore store;
  late ScheduleRepo repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    repo = ScheduleRepo(store);
  });

  const targetKey = ValueKey('grade-calculator-target');
  const countKey = ValueKey('grade-calculator-count');

  void seed() {
    for (var i = 0; i < 25; i++) {
      store.saveGrade(
        Grade(
          id: 'm$i',
          subject: i < 14 ? 'Математика' : 'Экономика',
          value: i < 14 ? 9 : 8,
          date: DateTime(2026, 12, 12),
        ),
      );
    }
  }

  Future<void> start(
    WidgetTester tester, {
    Brightness brightness = Brightness.light,
    double scale = 1,
    Size size = const Size(402, 874),
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        key: UniqueKey(),
        theme: AppTheme.themeFor('default', brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(store: store, repo: repo, child: navigator!),
        ),
        home: const Scaffold(body: GradesPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(gradeCalculatorActionLabel));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'approved populated forecast, subject scope and no grade writes',
    (tester) async {
      seed();
      await start(tester);
      final snapshot = store.exportJson();
      expect(find.text('Сейчас ≈ 8,56 · 25 отметок'), findsOneWidget);
      expect(find.text('Варианты для цели 8,60'), findsOneWidget);
      expect(find.text('≈ 8,62'), findsNWidgets(2));
      expect(find.text('≈ 8,69'), findsOneWidget);

      await tester.enterText(find.byKey(targetKey), '9,00');
      await tester.pumpAndSettle();
      expect(find.text('За 4 отметки цель 9,00 недостижима'), findsOneWidget);
      expect(find.text('Минимум для цели: 11 отметок по 10.'), findsOneWidget);

      await tester.enterText(find.byKey(targetKey), '8,76');
      await tester.pumpAndSettle();
      expect(
        find.text(
          '≈ 8,76 получится после округления. Точное значение ниже цели.',
        ),
        findsOneWidget,
      );
      await tester.enterText(find.byKey(targetKey), '9,00');
      await tester.pumpAndSettle();

      await tester.tap(find.text('Все предметы'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Математика').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Сейчас ≈ 9,00 · 14 отметок'), findsOneWidget);
      expect(find.text('За 4 отметки цель 9,00 недостижима'), findsNothing);

      await tester.enterText(find.byKey(countKey), '');
      await tester.pumpAndSettle();
      expect(find.text('Укажите от 1 до 999 будущих отметок.'), findsOneWidget);

      expect(store.exportJson(), snapshot);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('empty grades lets you calculate without displaying 0,00', (
    tester,
  ) async {
    await start(tester);
    expect(find.text('Пока нет отметок'), findsNWidgets(2));
    expect(find.text('Сейчас 0,00'), findsNothing);
    expect(
      find.byKey(const ValueKey('grade-calculator-plan-0')),
      findsOneWidget,
    );
    expect(store.grades, isEmpty);
  });

  testWidgets(
    'narrow at 200 percent, both themes, all controls scroll into view',
    (tester) async {
      seed();
      for (final brightness in Brightness.values) {
        await start(
          tester,
          brightness: brightness,
          scale: 2,
          size: const Size(320, 480),
        );
        expect(tester.takeException(), isNull);
        for (final key in [
          targetKey,
          countKey,
          const ValueKey('grade-calculator-plan-2'),
        ]) {
          final item = find.byKey(key);
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          expect(item.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }
        final count = find.byKey(countKey);
        await tester.ensureVisible(count);
        await tester.enterText(count, '999');
        await tester.pumpAndSettle();
        final grouped = find.textContaining('× 999');
        expect(
          grouped,
          findsNothing,
        ); // Три плана разбиты на группы, не на 999 чипов.
        expect(find.textContaining(RegExp(r'× [1-9]\d{2}')), findsWidgets);
        expect(tester.takeException(), isNull);
        final done = find.text('Готово');
        await tester.ensureVisible(done);
        await tester.pumpAndSettle();
        await tester.tap(done);
        await tester.pumpAndSettle();
        expect(find.byKey(targetKey), findsNothing);
      }
    },
  );
}
