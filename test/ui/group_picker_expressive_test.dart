import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Groups extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async => (
    groups: ['101', '32311', '32312', '32315', '42101', '42102'],
    offline: false,
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('контуры, читаемые номера и выбор с клавиатуры: $brightness', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final repo = ScheduleRepo(store, service: _Groups());
      final semantics = tester.ensureSemantics();

      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(320, 640);
      addTearDown(tester.view.reset);
      String? choice;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('auto', brightness),
          builder: (context, child) => StoreScope(
            store: store,
            repo: repo,
            child: MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: true,
                textScaler: const TextScaler.linear(2),
              ),
              child: child!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                child: const Text('Открыть список'),
                onPressed: () => showGroupSheet(
                  context,
                  selected: '32311',
                  onSelected: (group) => choice = group,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть список'));
      await tester.pumpAndSettle();

      for (final (number, selected, leadingRadius) in [
        ('101', false, 26.0),
        ('32311', true, 17.0),
      ]) {
        final tile = find.bySemanticsLabel('Группа $number');
        expect(tile.hitTestable(), findsOneWidget);
        expect(tester.widget<Semantics>(tile).properties.selected, selected);
        final ink = find.descendant(of: tile, matching: find.byType(InkWell));
        final outline =
            tester.widget<InkWell>(ink).customBorder! as RoundedRectangleBorder;
        final radius = outline.borderRadius.resolve(TextDirection.ltr);
        expect(radius.topLeft.x, leadingRadius);
        expect(radius.topRight.x, 26);
        final size = tester.getSize(ink);
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
        final path = outline.getOuterPath(
          Offset.zero & size,
          textDirection: TextDirection.ltr,
        );
        expect(path.contains(Offset.zero), isFalse);
        expect(path.contains(size.center(Offset.zero)), isTrue);
        expect(
          find.descendant(of: ink, matching: find.text(number)),
          findsOneWidget,
        );
      }

      await tester.tap(find.byType(TextField));
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pumpAndSettle();
      final first = find.text('101');
      expect(Focus.of(tester.element(first)).hasFocus, isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(choice, '101');
      expect(find.byType(GroupSheet), findsNothing);
      expect(tester.takeException(), isNull);
      semantics.dispose();
    });
  }
}
