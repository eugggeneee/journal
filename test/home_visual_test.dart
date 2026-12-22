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
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _task = 'Решить пример по математике';
const _tasksTab = ValueKey<String>('home-focus-tasks');
const _scheduleTab = ValueKey<String>('home-focus-schedule');
const _tasksPane = ValueKey<String>('home-focus-tasks-content');
const _schedulePane = ValueKey<String>('home-focus-schedule-content');
const _primary = ValueKey<String>('home-primary-pane');
const _overview = ValueKey<String>('home-overview-pane');
const _lesson = LessonSlot(
  number: 1,
  entries: [
    LessonEntry(subject: 'Математика', room: '201', teacher: 'А. Бета'),
  ],
);
const _bells = BellProfile(slots: {
  1: BellSlot(start: 510, end: 600),
  2: BellSlot(start: 610, end: 700),
  3: BellSlot(start: 720, end: 810),
});

class _FakeRepo extends ScheduleRepo {
  _FakeRepo(super.store);

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    final schedule = store.cachedSchedule('0000', date);
    return schedule == null
        ? const DayState(DayStatus.notPublished)
        : DayState(DayStatus.ok, schedule: schedule);
  }
}

Future<AppStore> _fixture({bool hasSchedule=true}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('0000');
  store.setAutoRefresh(false);
  final day = today();
  for (final key in [kBellWeek, kBellSat]) {
    store.setBellProfile(key, _bells);
  }
  for (var delta = -7; hasSchedule && delta <= 7; delta++) {
    final date = addDays(day, delta);
    store.putSchedule(
      DaySchedule(
        date: date,
        group: '0000',
        slots: const [_lesson,
          LessonSlot(number:2, entries:[LessonEntry(subject:'Информатика',room:'214',teacher:'А. Бета')]),
          LessonSlot(number:3, entries:[LessonEntry(subject:'Экономика',room:'205',teacher:'М. Гамма')]),
        ],
        fetchedAt: journalNow(),
      ),
      memoryOnly: true,
    );
  }
  store.saveTask(Task(id: 'demo-task', text: _task, due: addDays(day, 1)));
  store.saveTask(Task(id:'demo-task-2',text:'Подготовить отчёт по информатике',due:addDays(day,2)));
  store.saveTask(Task(id:'demo-task-3',text:'Повторить тему по экономике',due:addDays(day,3)));
  store.saveGrade(Grade(id:'demo-grade-2',date:addDays(day,-1),subject:'Информатика',value:8,kind:'ОКР'));
  store.saveGrade(Grade(id:'demo-grade-3',date:addDays(day,-2),subject:'Экономика',value:10));
  store.saveGrade(
    Grade(id: 'demo-grade', date: day, subject: 'Алгебра', value: 9),
  );
  return store;
}

Future<void> _mount(
  WidgetTester tester,
  AppStore store, {
  Size size = const Size(402, 980),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  GlobalKey? captureKey,
  ValueChanged<int>? onTab,
  ValueChanged<DateTime>? onDay,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(key:captureKey, child:MaterialApp(
      debugShowCheckedModeBanner:false,
      theme: AppTheme.themeFor(
        'default',
        brightness,
      ),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: StoreScope(
          store: store,
          repo: _FakeRepo(store),
          child: navigator!,
        ),
      ),
      home: Scaffold(
        body: HomePage(onTab: onTab ?? (_) {}, onDay: onDay ?? (_) {}),
      ),
    )),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final pane = find.byKey(_overview).evaluate().isEmpty
        ? _primary
        : _overview;
    final scroller = find
        .descendant(of: find.byKey(pane), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(target, 220, scrollable: scroller);
  }
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
}


void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for(final (family,path) in [('RobotoFlex','assets/fonts/RobotoFlex.ttf'),('JournalTimerDigits','assets/fonts/JournalTimerDigits-Regular.ttf'),('MaterialIcons','fonts/MaterialIcons-Regular.otf')]){
      final f=FontLoader(family)..addFont(rootBundle.load(path));await f.load();
    }
  });
  for(final p in [TargetPlatform.iOS,TargetPlatform.android]){
    for(final b in Brightness.values){
      testWidgets('Home capture $p $b',(tester)async{
        debugDefaultTargetPlatformOverride=p;
        addTearDown(()=>debugDefaultTargetPlatformOverride=null);
        final store=await _fixture();addTearDown(store.dispose);
        final captureKey=GlobalKey();
        await _mount(tester,store,captureKey:captureKey,brightness:b,
          size:p==TargetPlatform.iOS?const Size(402,874):const Size(432,970));
        await _reveal(tester,find.byKey(_tasksTab));
        await Scrollable.ensureVisible(tester.element(find.byKey(_tasksTab)),alignment:.16);
        await tester.pumpAndSettle();
        Future<void> save(String scene)async{
          expect(tester.takeException(),isNull);
          final bound=captureKey.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image=bound.toImageSync(pixelRatio:2);
          try{await tester.runAsync(()async{
            final bytes=(await image.toByteData(format:ui.ImageByteFormat.png))!;
            final dir=Platform.environment['J20_CAPTURE_DIR']!;
            await File('$dir/${p.name}-${b.name}-$scene.png').writeAsBytes(bytes.buffer.asUint8List());
          });}finally{image.dispose();}
        }
        await save('14-Главная-Задания');
        await tester.tap(find.byKey(_scheduleTab));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-schedule-lesson-1')),findsOneWidget);
        expect(find.byKey(const ValueKey('home-schedule-day')),findsOneWidget);
        await save('15-Главная-Расписание');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        final empty=await _fixture(hasSchedule:false);addTearDown(empty.dispose);
        await _mount(tester,empty,captureKey:captureKey,brightness:b,
          size:p==TargetPlatform.iOS?const Size(402,874):const Size(432,970));
        await _reveal(tester,find.byKey(_scheduleTab));
        await Scrollable.ensureVisible(tester.element(find.byKey(_scheduleTab)),alignment:.16);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(_scheduleTab));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('home-schedule-empty')),findsOneWidget);
        expect(find.descendant(of:find.byKey(const ValueKey('home-schedule-empty')),matching:find.text('Расписания пока нет')),findsOneWidget);
        expect(find.byKey(const ValueKey('home-schedule-day')),findsNothing);
        await save('36-Главная-Без-расписания');
        await tester.pumpWidget(const SizedBox.shrink());
      });
    }
  }
}
