import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await (FontLoader(
      'RobotoFlex',
    )..addFont(rootBundle.load('assets/fonts/RobotoFlex.ttf'))).load();
  });

  for (final direction in TextDirection.values) {
    testWidgets(
      'Видны обе части названия задания при 320 dp и 200% · $direction',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        final task = Task(id: 'a', text: 'Пример текста задания', due: today());
        store.saveTask(task);
        tester.view.physicalSize = const Size(320, 780);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('default', Brightness.light),
            builder: (context, navigator) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(2)),
              child: StoreScope(
                store: store,
                repo: ScheduleRepo(store),
                child: Directionality(
                  textDirection: direction,
                  child: navigator!,
                ),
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

        const title = 'Домашнее задание';
        final label = find.text(title);
        await tester.ensureVisible(label);
        await tester.pumpAndSettle();
        final text = tester.renderObject<RenderParagraph>(label);
        // У ChoiceChip однострочный fade может скрыть буквы даже при
        // didExceedMaxLines == false. Проверяем границы обоих слов.
        expect(text.didExceedMaxLines, isFalse);
        for (var i = 0; i < title.length; i++) {
          // Разделитель в конце строки не рисуется.
          if (title[i] == ' ') continue;
          final box = text
              .getBoxesForSelection(
                TextSelection(baseOffset: i, extentOffset: i + 1),
              )
              .single;
          expect(box.left, greaterThanOrEqualTo(-.5));
          expect(box.right, lessThanOrEqualTo(text.size.width + .5));
          expect(box.top, greaterThanOrEqualTo(-.5));
          expect(box.bottom, lessThanOrEqualTo(text.size.height + .5));
        }
        expect(tester.getSemantics(label).label, contains(title));
        expect(label.hitTestable(), findsOneWidget);
        await tester.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
