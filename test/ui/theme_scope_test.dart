import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('задача и отметка сохраняют оболочку, смена темы обновляет её', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final day = DateTime(2030, 1, 1);
    await tester.pumpWidget(
      JournalApp(store: store, repo: ScheduleRepo(store)),
    );
    await tester.pump();
    MaterialApp app() => tester.widget<MaterialApp>(find.byType(MaterialApp));
    final original = app();
    store.saveTask(Task(id: '1', text: 'Тест', due: day));
    await tester.pump();
    final task = app();
    store.saveGrade(Grade(id: '1', value: 9, date: day, subject: 'Тест'));
    await tester.pump();
    final grade = app();
    store.setThemeMode(2);
    await tester.pump();
    expect(app().themeMode, ThemeMode.dark);
    // ignore: avoid_print
    print(
      'MaterialApp replacements on records: ${[task, grade].where((a) => !identical(a, original)).length}',
    );
    await tester.pumpWidget(const SizedBox());
    expect(task, same(original));
    expect(grade, same(original));
  });
}
