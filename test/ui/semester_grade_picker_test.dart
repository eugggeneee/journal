import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('выбор отметок: отмена, сохранить всё, все и по одной', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final grades = [
      for (var i = 1; i <= 3; i++)
        Grade(
          id: 'g$i',
          subject: 'Предмет $i',
          value: i + 6,
          date: DateTime(2026, 12, i),
        ),
    ];
    Set<Grade>? result;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              child: const Text('Выбрать'),
              onPressed: () async {
                result = await Navigator.push<Set<Grade>>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => SemesterGradePicker(grades: grades),
                  ),
                );
              },
            ),
          ),
        ),
      ),
    );
    Future<void> tap(Finder finder) async {
      await tester.ensureVisible(finder);
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    await tap(find.text('Выбрать'));
    expect(find.text('Выбрано: 0 из 3'), findsOneWidget);
    await tap(find.text('Выбрать все'));
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(result, isNull);

    await tap(find.text('Выбрать'));
    await tap(find.text('Сохранить все отметки'));
    expect(result, isEmpty);

    await tap(find.text('Выбрать'));
    await tap(find.text('Выбрать все'));
    expect(find.text('Выбрано: 3 из 3'), findsOneWidget);
    await tap(find.byKey(const ValueKey('semester-grade-g2')));
    expect(find.text('Выбрано: 2 из 3'), findsOneWidget);
    await tap(find.text('Продолжить'));
    expect(result, {grades[0], grades[2]});
  });

  testWidgets(
    'отмена подтверждения ничего не стирает, подтверждение и отмена действия симметричны',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final day = DateTime(2026, 12, 22);
      store.grades.addAll([
        Grade(id: 'a', subject: 'Алгебра', value: 9, date: day),
        Grade(id: 'b', subject: 'Химия', value: 8, date: day),
      ]);
      await tester.pumpWidget(
        StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          child: MaterialApp(
            theme: AppTheme.themeFor('auto', Brightness.dark),
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () =>
                      AbsenceSettingsPage.reviewSemesterEnd(context, day),
                  child: const Text('Завершить семестр'),
                ),
              ),
            ),
          ),
        ),
      );
      Future<void> tap(Finder finder) async {
        await tester.ensureVisible(finder);
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Future<void> selectOne() async {
        await tap(find.text('Завершить семестр'));
        await tap(find.byKey(const ValueKey('semester-grade-a')));
        await tap(find.text('Продолжить'));
      }

      await selectOne();
      expect(find.textContaining('выбранные отметки: 1'), findsOneWidget);
      await tap(find.text('Отмена'));
      expect(store.semesterOn(day).number, 1);
      expect(store.grades.map((g) => g.id), ['a', 'b']);

      await selectOne();
      await tap(find.text('Завершить и удалить'));
      expect(store.semesterOn(day).number, 2);
      expect(store.grades.map((g) => g.id), ['b']);
      await tap(find.text('Отменить'));
      expect(store.semesterOn(day).number, 1);
      expect(store.grades.map((g) => g.id), ['a', 'b']);
    },
  );
}
