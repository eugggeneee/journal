import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/haptics.dart';
import 'package:journal/ui/kit/components/feedback.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('success and problem have one legible expressive surface', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      final key = GlobalKey<ScaffoldMessengerState>();
      final theme = AppTheme.themeFor('auto', brightness);
      await tester.pumpWidget(
        MaterialApp(
          scaffoldMessengerKey: key,
          theme: theme,
          home: const Scaffold(),
        ),
      );
      showSuccess(key.currentState!, 'Изменения сохранены');
      await tester.pumpAndSettle();
      final bar = find.byType(SnackBar);
      expect(tester.widget<SnackBar>(bar).behavior, SnackBarBehavior.floating);
      expect(
        tester.widget<SnackBar>(bar).backgroundColor,
        theme.colorScheme.secondaryContainer,
      );
      expect(find.byIcon(Icons.check_rounded), findsOneWidget);
      showProblem(key.currentState!, 'Не удалось прочитать файл');
      await tester.pumpAndSettle();
      expect(
        tester.widget<SnackBar>(bar).backgroundColor,
        theme.colorScheme.errorContainer,
      );
      expect(find.byIcon(Icons.error_outline_rounded), findsOneWidget);
      expect(find.text('Изменения сохранены'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('undo remains actionable above the keyboard at 320px and 200%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 460);
    tester.view.devicePixelRatio = 1;
    tester.view.viewInsets = const FakeViewPadding(bottom: 220);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    final haptics = Haptics.enabled;
    Haptics.enabled = false;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
      Haptics.enabled = haptics;
    });
    final key = GlobalKey<ScaffoldMessengerState>();
    var undos = 0;
    await tester.pumpWidget(
      MaterialApp(
        scaffoldMessengerKey: key,
        theme: AppTheme.themeFor('auto', Brightness.dark),
        home: Scaffold(
          body: const SizedBox.expand(),
          floatingActionButton: FloatingActionButton(
            onPressed: () {},
            child: const Icon(Icons.add),
          ),
          bottomNavigationBar: const SizedBox(height: 56),
        ),
      ),
    );
    showUndo(key.currentState!, 'Запись удалена из журнала', () => undos++);
    await tester.pumpAndSettle();
    final bar = find.byType(SnackBar);
    final undo = find.text('Отменить').hitTestable();
    expect(tester.widget<SnackBar>(bar).behavior, SnackBarBehavior.fixed);
    expect(undo, findsOneWidget);
    expect(tester.getRect(undo).bottom, lessThanOrEqualTo(240));
    expect(tester.takeException(), isNull);
    await tester.tap(undo);
    await tester.pumpAndSettle();
    expect(undos, 1);
    expect(bar, findsNothing);
  });

  testWidgets('alert fits large text and keeps explicit confirmation visible', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 440);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.reset();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    var didConfirm = false;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.dark),
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                didConfirm = await confirmDialog(
                  context,
                  title: 'Восстановить данные?',
                  message: List.filled(
                    4,
                    'Текущие записи будут заменены данными резервной копии.',
                  ).join(' '),
                  confirmLabel: 'Восстановить',
                  destructive: true,
                );
              },
              child: const Text('Проверить'),
            ),
          ),
        ),
      ),
    );
    final open = find.text('Проверить');
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Восстановить').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Отмена').hitTestable());
    await tester.pumpAndSettle();
    expect(didConfirm, isFalse);
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Восстановить').hitTestable());
    await tester.pumpAndSettle();
    expect(didConfirm, isTrue);
    expect(tester.takeException(), isNull);
  });
}
