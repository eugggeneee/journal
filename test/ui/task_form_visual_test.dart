import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  for (final (width, scale, brightness) in [
    (393.0, 1.0, Brightness.light),
    (320.0, 2.0, Brightness.dark),
  ]) {
    testWidgets('composer outline stays coherent through focus $width/$scale', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final task = Task(id: 'a', text: 'Пример текста задания', due: today());
      store.saveTask(task);
      tester.view.physicalSize = Size(width, 780);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('default', brightness),
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: StoreScope(
              store: store,
              repo: ScheduleRepo(store),
              child: navigator!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showTaskSheet(context, edit: task),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      final field = find.byType(TextField).first;
      final decoration = tester.widget<TextField>(field).decoration!;
      for (final border in [
        decoration.enabledBorder,
        decoration.focusedBorder,
        decoration.errorBorder,
        decoration.focusedErrorBorder,
      ]) {
        expect(
          (border! as OutlineInputBorder).borderRadius,
          BorderRadius.circular(JournalLayout.cardRadius),
        );
      }
      expect(
        decoration.fillColor,
        Theme.of(tester.element(field)).colorScheme.surfaceContainerHighest,
      );
      await tester.ensureVisible(field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 220);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Обновлённое задание');
      await tester.pumpAndSettle();
      tester.view.resetViewInsets();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      final save = find.text('Готово');
      await tester.ensureVisible(save);
      await tester.pumpAndSettle();
      expect(save.hitTestable(), findsOneWidget);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(store.tasks.single.text, 'Обновлённое задание');
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}
