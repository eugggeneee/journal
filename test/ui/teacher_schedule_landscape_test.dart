import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _openTeacher = ValueKey('open-teacher-schedule');
const _weekStrip = ValueKey('schedule-week-strip');
const _chrome = ValueKey('schedule-chrome-header');
const _period = ValueKey('teacher-compact-period');
const _picker = ValueKey('teacher-picker');
const _alpha = LessonEntry(
  subject: 'История',
  room: '101',
  teacher: 'Альфа А. А.',
);
const _beta = LessonEntry(
  subject: 'Физика',
  room: '212',
  teacher: 'Бета Б. Б.',
);
final _date = DateTime(2030, 12, 9);

class _Service extends ScheduleService {
  @override
  Future<FetchResult> fetch(DateTime date, String group) async =>
      const FetchResult(
        FetchStatus.ok,
        slots: [
          LessonSlot(number: 1, entries: [_alpha]),
          LessonSlot(number: 2, entries: [_beta]),
        ],
      );

  @override
  Future<FetchResult> download(DateTime date) async => const FetchResult(
    FetchStatus.ok,
    page: ParsedPage(
      rows: [ParsedRow('6312', 1, _alpha), ParsedRow('6312', 2, _beta)],
      headerDates: {},
      hasText: true,
    ),
  );
}

void main() {
  late AppStore store;
  late ScheduleRepo repo;
  late ScheduleController controller;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
    repo = ScheduleRepo(store, service: _Service());
    controller = ScheduleController()..jumpTo(_date);
  });

  tearDown(() {
    controller.dispose();
    store.dispose();
  });

  Future<void> start(
    WidgetTester tester, {
    required Size size,
    Brightness brightness = Brightness.light,
    double scale = 1,
    bool side = false,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(store: store, repo: repo, child: navigator!),
        ),
        home: Scaffold(
          body: Row(
            children: [
              if (side) const SizedBox(width: 72),
              Expanded(child: SchedulePage(controller: controller)),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Finder selectedDay(DateTime date) => find.byWidgetPredicate(
    (w) => w is CalendarDate && w.selected && sameDay(w.date, date),
  );

  testWidgets(
    'a named teacher action opens directly; there is no duplicate menu item',
    (tester) async {
      await start(tester, size: const Size(390, 844));
      final button = find.byKey(_openTeacher);
      expect(button, findsOneWidget);
      expect(find.byTooltip('Преподаватели'), findsOneWidget);
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));

      await tester.tap(find.byTooltip('Ещё'));
      await tester.pumpAndSettle();
      final deck = find.byKey(const ValueKey('schedule-action-deck'));
      expect(deck, findsOneWidget);
      expect(
        find.descendant(of: deck, matching: find.text('Добавить отметку')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: deck,
          matching: find.text('Расписание преподавателя'),
        ),
        findsNothing,
      );
      Navigator.of(tester.element(button)).pop();
      await tester.pumpAndSettle();

      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(TeacherSchedulePage), findsOneWidget);
      expect(find.text('Расписание преподавателя'), findsOneWidget);
      expect(
        find.byKey(_period),
        findsNothing,
      ); // Portrait keeps its original filter.
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'phone rotation preserves selected week and compacts dates into one row',
    (tester) async {
      await start(
        tester,
        size: const Size(390, 844),
        brightness: Brightness.dark,
        side: true,
      );
      expect(selectedDay(_date), findsOneWidget);
      final strip = find.byKey(_weekStrip);
      final header = find.byKey(_chrome);
      expect(tester.getSize(strip).height, 76);
      expect(
        tester.getTopLeft(strip).dy,
        greaterThanOrEqualTo(tester.getBottomLeft(header).dy),
      );

      tester.view.physicalSize = const Size(844, 390);
      await tester.pumpAndSettle();
      expect(selectedDay(_date), findsOneWidget);
      expect(find.byType(CalendarDate), findsNWidgets(7));
      expect(tester.getSize(strip).height, 48);
      expect(tester.getTopLeft(strip).dy, tester.getTopLeft(header).dy);
      expect(tester.getSize(header).height, lessThanOrEqualTo(52));
      expect(find.byType(LessonDetails), findsNothing);
      expect(find.text('История').hitTestable(), findsOneWidget);

      final next = addDays(_date, 1);
      await tester.tap(
        find.byWidgetPredicate(
          (w) => w is CalendarDate && sameDay(w.date, next),
        ),
      );
      await tester.pumpAndSettle();
      expect(selectedDay(next), findsOneWidget);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(selectedDay(next), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'landscape teacher filters stay in the compact bar with large text',
    (tester) async {
      await start(
        tester,
        size: const Size(480, 320),
        brightness: Brightness.dark,
        scale: 2,
        side: true,
      );
      expect(selectedDay(_date), findsOneWidget);
      final button = find.byKey(_openTeacher);
      expect(button.hitTestable(), findsOneWidget);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.byType(TeacherSchedulePage), findsOneWidget);
      expect(tester.getSize(find.byType(AppBar)).height, 48);
      expect(find.byKey(_picker).hitTestable(), findsOneWidget);
      expect(find.byKey(_period).hitTestable(), findsOneWidget);
      expect(find.text('История').hitTestable(), findsWidgets);
      await tester.tap(find.byKey(_period));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Этот день'));
      await tester.pumpAndSettle();
      expect(find.byKey(_period), findsOneWidget);

      await tester.tap(find.byKey(_picker));
      await tester.pumpAndSettle();
      final beta = find.text('Бета Б. Б.');
      await tester.ensureVisible(beta);
      await tester.pumpAndSettle();
      expect(beta.hitTestable(), findsOneWidget);
      await tester.tap(beta);
      await tester.pumpAndSettle();
      expect(find.text('Физика').hitTestable(), findsWidgets);
      expect(find.text('История'), findsNothing);
      tester.view.physicalSize = const Size(390, 844);
      await tester.pumpAndSettle();
      expect(find.byKey(_period), findsNothing);
      expect(find.widgetWithText(FilledButton, 'Бета Б. Б.'), findsOneWidget);
      expect(find.text('Сегодня · ${shortDate(studyDay())}'), findsOneWidget);
      expect(find.text('Физика').hitTestable(), findsWidgets);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('iPad: день и период преподавателя остаются при повороте', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await start(tester, size: const Size(1180, 820), side: true);
    final strip = tester.getRect(find.byKey(_weekStrip));
    final chrome = tester.getRect(find.byKey(_chrome));
    expect(strip.height, 48);
    expect(strip.bottom, lessThanOrEqualTo(chrome.bottom));
    expect(controller.selected, _date);
    await tester.tap(find.byKey(_openTeacher));
    await tester.pumpAndSettle();
    expect(find.byType(TeacherSchedulePage), findsOneWidget);
    expect(find.byKey(_period).hitTestable(), findsOneWidget);
    expect(find.byKey(_picker).hitTestable(), findsOneWidget);
    await tester.tap(find.byKey(_period));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Эта неделя'));
    await tester.pumpAndSettle();
    expect(
      find.byTooltip(RegExp(r'Выбрать период · Эта неделя')),
      findsOneWidget,
    );
    tester.view.physicalSize = const Size(820, 1180);
    await tester.pumpAndSettle();
    expect(find.byKey(_period), findsNothing);
    expect(find.byKey(_picker).hitTestable(), findsOneWidget);
    expect(find.byType(TeacherSchedulePage), findsOneWidget);
    expect(find.textContaining('Эта неделя ·').hitTestable(), findsOneWidget);
    expect(controller.selected, _date);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Android tablet uses the same compact teacher bar as iPad', (
    tester,
  ) async {
    await start(tester, size: const Size(1024, 768), side: true);
    expect(find.byType(LessonDetails), findsNothing);
    expect(find.text('Преподаватели'), findsOneWidget);
    expect(tester.getSize(find.byKey(_weekStrip)).height, 48);
    await tester.tap(find.byKey(_openTeacher));
    await tester.pumpAndSettle();
    expect(find.byKey(_period).hitTestable(), findsOneWidget);
    expect(find.byKey(_picker).hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
