import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart' show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:journal/ui/settings/settings_home.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/settings/theme_page.dart';
import 'package:journal/ui/settings/widget_settings.dart';
import 'package:journal/ui/settings/home_layout_page.dart';
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/absences/absence_sheet.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
final day = studyDay();
const captureRecentGradeValues = <int>[10, 5, 1];
const subjects = ['Математика', 'Товароведение', 'Экономика', 'Физика'];
const teachers = ['И. И. Иванова', 'А. С. Миронова', 'Н. В. Ларина', 'М. П. Соколов'];

class DemoService extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async => (groups: ['0000'], offline: false);

  @override
  Future<FetchResult> download(DateTime date) async {
    final rows = <ParsedRow>[
      for (final group in ['0000', '0001', '0002'])
        for (var i = 1; i <= 4; i++)
          ParsedRow(
            group,
            i,
            LessonEntry(
              subject: subjects[(i - 1) % subjects.length],
              room: '${200 + i}',
              teacher: teachers[(i - 1) % teachers.length],
            ),
          ),
    ];
    return FetchResult(FetchStatus.ok, page: ParsedPage(rows: rows, headerDates: const {}, hasText: true));
  }
}

class DemoRepo extends ScheduleRepo {
  DemoRepo(AppStore store) : super(store, service: DemoService());

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    final cached = store.cachedSchedule('0000', date);
    return DayState(cached == null ? DayStatus.dayOff : DayStatus.ok, schedule: cached, reason: cached == null ? RestReason.sunday : null);
  }
}

Future<AppStore> fixture() async {
  SharedPreferences.setMockInitialValues({'data_v1': '{"version":3,"settings":{"followThemeIcon":false},"grades":[],"absences":[],"marks":[],"tasks":[]}',
    'release.checked': DateTime.now().millisecondsSinceEpoch});
  final store = await AppStore.load();
  store.settings
    ..group = '0000'
    ..onboarded = true
    ..themeColor = 'default'
    ..autoRefresh = false
    ..haptics = false
    ..motion = 2;
  for (final key in [kBellWeek, kBellSat]) {
    store.setBellProfile(key, kBellPresets.firstWhere((p) => p.key == key).profile);
  }
  for (var delta = -28; delta <= 14; delta++) {
    final date = day.add(Duration(days: delta));
    if (date.weekday == DateTime.sunday) continue;
    final slots = [
      for (var i = 0; i < (date.weekday == DateTime.saturday ? 3 : 4); i++)
        LessonSlot(number: i + 1, entries: [LessonEntry(subject: subjects[(i + delta.abs()) % subjects.length],
          room: '${201 + 13 * i}', teacher: teachers[i % teachers.length])]),
    ];
    store.putSchedule(DaySchedule(date: date, group: '0000', slots: slots, fetchedAt: day));
    if (delta <= 0) {
      final s = slots[delta.abs() % slots.length];
      store.saveGrade(Grade(id: 'grade-$delta', date: date, subject: s.subject, value: delta >= -2 ? captureRecentGradeValues[-delta] : [9,8,10,7,9][delta.abs()%5],
        kind: delta.isEven ? 'Практика' : 'Ответ', note: 'Разбор учебного примера'));
      if (delta % 5 == 0) {
        final missed = slots[s.number % slots.length];
        store.saveAbsence(Absence(id: 'absence-$delta', date: date, lesson: missed.number, subject: missed.subject,
          hours: delta.isEven ? 1 : 2, excused: delta.isOdd, note: 'Учебная запись'));
      }
    }
  }
  store.setGoal(subjects.first, 9);
  store.saveMark(DayMark(id: 'mark', date: day, lesson: 2, label: 'Проверочная работа'));
  final titles = ['Решить задачи по процентам', 'Сравнить маркировку товаров', 'Рассчитать торговую надбавку', 'Проверить условия хранения'];
  for (var i = 0; i < titles.length; i++) {
    store.saveTask(Task(id: 'task-$i', text: titles[i], subject: subjects[i],
      lesson: i + 1, date: day, due: day.add(Duration(days: i + 1)), done: i == 3));
  }
  return store;
}

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(path));
      await loader.load();
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets('Visual evidence · $platform · $brightness', (tester) async {
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = platform == TargetPlatform.iOS
            ? const Size(402, 874) : const Size(432, 970);
        addTearDown(tester.view.reset);
        final store=await fixture(); final repo=DemoRepo(store);
        final key=GlobalKey();
        Future<void> mount(Widget page, {bool pushed = false}) async {
          final nav = GlobalKey<NavigatorState>();
          await tester.pumpWidget(RepaintBoundary(
            key:key,
            child: MaterialApp(
              navigatorKey:nav,
              key:UniqueKey(),
              debugShowCheckedModeBanner:false,
              theme: AppTheme.themeFor('auto',brightness),
              builder:(context,navigator)=>MediaQuery(
                data:MediaQuery.of(context).copyWith(disableAnimations:true),
                child:StoreScope(store:store,repo:repo,child:navigator!),
              ),
              home:pushed ? const Scaffold() : Scaffold(body:page),
            ),
          ));
          await tester.pumpAndSettle();
          if (pushed) {
            nav.currentState!.push<void>(MaterialPageRoute<void>(builder: (_) => page));
            await tester.pumpAndSettle();
            expect(nav.currentState!.canPop(), isTrue);
          }
        }
        Future<void> save(String scene) async {
          expect(tester.takeException(),isNull);
          final bound=key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image=bound.toImageSync(pixelRatio:2);
          try {
            await tester.runAsync(() async {
              final bytes=(await image.toByteData(format:ui.ImageByteFormat.png))!;
              final dir=Platform.environment['J20_CAPTURE_DIR']!;
              final name='${platform.name}-${brightness.name}-$scene.png';
              await File('$dir/$name').writeAsBytes(bytes.buffer.asUint8List());
            });
          } finally {image.dispose();}
        }
        Future<void> tap(Finder f) async {
          await tester.ensureVisible(f);
          await tester.pumpAndSettle();
          await tester.tap(f);
          await tester.pumpAndSettle();
        }
        for(final (name,page) in <(String,Widget)>[
          ('17-Настройки',const SettingsHomePage()),
          ('18-Оформление',const ThemePage()),
          ('19-Настройка-расписания',const ScheduleSettingsPage()),
          ('20-Настройка-пропусков',const AbsenceSettingsPage()),
          ('21-Поведение',const BehaviorSettingsPage()),
          ('22-Настройки-виджетов',const WidgetSettingsPage()),
          ('23-Уведомления',const AlertSettingsPage()),
          ('24-Звонки',const BellsPage()),
          ('25-Вид-главной',const HomeLayoutPage()),
          ('26-Задания',const TasksPage()),
          ('27-Календарь-пропусков',const AbsencesPage()),
        ]){
          await mount(page,pushed:page is! AbsencesPage); await save(name);
        }
        await tap(find.text('Журнал').last); await save('28-Журнал-пропусков');
        await mount(const GradesPage());
        await tap(find.text('Журнал').last); await save('29-Журнал-отметок');
        final ctrl=ScheduleController();
        await mount(SchedulePage(controller:ctrl)); await save('30-Расписание-дня');
        final slot=store.cachedSchedule('0000',day)!.slots[1];
        showLessonSheet(tester.element(find.byType(SchedulePage)),day,slot);
        await tester.pumpAndSettle();await save('31-Карточка-пары');
        await mount(const TeacherSchedulePage(),pushed:true);await save('32-Преподаватели');
        await mount(const TasksPage(),pushed:true);
        showTaskSheet(tester.element(find.byType(TasksPage)),edit:store.tasks.first);
        await tester.pumpAndSettle();await save('33-Редактор-задания');
        await mount(const AbsencesPage());
        showAbsenceForm(tester.element(find.byType(AbsencesPage)),edit:store.absences.first);
        await tester.pumpAndSettle();await save('34-Редактор-пропуска');
        store.setWeekView(true);
        await mount(SchedulePage(controller:ScheduleController()));
        expect(find.byType(WeekView),findsOneWidget);
        await save('35-Расписание-недели');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      });
    }
  }
}
