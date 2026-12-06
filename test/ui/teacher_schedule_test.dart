import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TeacherScheduleService extends ScheduleService {
  _TeacherScheduleService() : super();

  @override
  Future<FetchResult> download(DateTime date) async => FetchResult(
    FetchStatus.ok,
    page: ParsedPage(
      rows: [
        ParsedRow(
          'ИС-31',
          1,
          LessonEntry(
            subject: 'Предмет Альфа',
            room: '101',
            teacher: 'Альфа А. А.',
          ),
        ),
        ParsedRow(
          'ИС-31',
          2,
          LessonEntry(
            subject: 'Предмет Бета',
            room: '102',
            teacher: 'Бета Б. Б.',
          ),
        ),
      ],
      headerDates: {},
      hasText: true,
    ),
  );
}

void main() {
  late AppStore store;
  late ScheduleRepo repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
    repo = ScheduleRepo(store, service: _TeacherScheduleService());
  });

  Future<void> pumpPage(WidgetTester tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        home: StoreScope(
          store: store,
          repo: repo,
          child: const TeacherSchedulePage(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('переключение преподавателя A → B → A сохраняет пары', (
    tester,
  ) async {
    const alpha = 'Альфа А. А.';
    const beta = 'Бета Б. Б.';

    await pumpPage(tester);
    expect(find.text('Предмет Альфа'), findsAtLeastNWidgets(1));
    expect(find.text('Предмет Бета'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, alpha));
    await tester.pumpAndSettle();
    await tester.tap(find.text(beta));
    await tester.pumpAndSettle();
    expect(find.text('Предмет Бета'), findsAtLeastNWidgets(1));
    expect(find.text('Пар не найдено'), findsNothing);
    expect(find.text('Предмет Альфа'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, beta));
    await tester.pumpAndSettle();
    await tester.tap(find.text(alpha));
    await tester.pumpAndSettle();
    expect(find.text('Предмет Альфа'), findsAtLeastNWidgets(1));
    expect(find.text('Пар не найдено'), findsNothing);
    expect(find.text('Предмет Бета'), findsNothing);
  });
}
