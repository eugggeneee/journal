import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/grades/subject_page.dart';
import 'package:journal/ui/kit/components/record_list.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'Сводка и история предмета: обе темы, крупный текст, ленивые строки',
    (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      for (final theme in Brightness.values) {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        const subject = 'Деловые коммуникации';
        store.grades = [
          for (var i = 1; i <= 360; i++)
            Grade(
              id: 'stable-$i',
              value: 1 + i % 10,
              subject: subject,
              date: DateTime(2026, 1, i),
              kind: 'Ответ',
            ),
        ];
        await tester.pumpWidget(
          MaterialApp(
            key: UniqueKey(),
            theme: AppTheme.themeFor('auto', theme),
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
            home: const SubjectPage(subject: subject),
          ),
        );
        await tester.pumpAndSettle();
        final group = find.byKey(const ValueKey('subject-insights-group'));
        // При крупном шрифте диаграмма занимает два ряда, поэтому группа
        // может ещё не попасть в кэш ленивого списка.
        await tester.scrollUntilVisible(group, 180, maxScrolls: 15);
        expect(tester.widget(group), isA<JournalGroup>());
        for (final title in [
          'Сводка по предмету',
          'Цель по предмету',
          'Динамика отметок',
        ]) {
          expect(
            find.descendant(of: group, matching: find.text(title)),
            findsOneWidget,
          );
        }
        final goalCard = find.byKey(const ValueKey('subject-goal-card'));
        expect(tester.widget(goalCard), isA<InkWell>());
        expect(
          find.descendant(of: goalCard, matching: find.byType(Material)),
          findsNothing,
        );
        expect(
          find.descendant(of: goalCard, matching: find.byType(CookieIcon)),
          findsNothing,
        );
        await tester.scrollUntilVisible(
          find.text('Все отметки'),
          240,
          maxScrolls: 15,
        );
        await tester.pumpAndSettle();
        final history = find.byWidgetPredicate(
          (w) => w is RecordSliver<Grade>,
          skipOffstage: false,
        );
        final initial = tester.widget<RecordSliver<Grade>>(history).rows;
        expect(initial.keys.first, 'gr-stable-360');
        expect(initial.entries, hasLength(360));
        expect(find.byType(GradeTile).evaluate().length, lessThan(35));
        store.setGoal(subject, 9);
        await tester.pumpAndSettle();
        expect(tester.widget<RecordSliver<Grade>>(history).rows, same(initial));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      }
    },
  );

  testWidgets(
    'В истории короткая серия распределена по ширине; числа и порядок доступны',
    (tester) async {
      final grades = [
        for (final (day, value) in [(1, 5), (2, 8), (3, 10)])
          Grade(
            id: 'point-$day',
            value: value,
            subject: 'Алгебра',
            date: DateTime(2026, 1, day),
          ),
      ];
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('auto', brightness),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 300,
                  child: Spark(
                    grades: grades,
                    spread: true,
                    height: 36,
                    barWidth: 24,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final bars = [
          for (final grade in grades) find.byKey(ValueKey(grade.id)),
        ];
        expect(
          tester.getCenter(bars.last).dx - tester.getCenter(bars.first).dx,
          200,
        );
        for (final grade in grades)
          expect(find.text('${grade.value}'), findsOneWidget);
        expect(
          find.bySemanticsLabel(RegExp('Отметки: 5, 8, 10')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}
