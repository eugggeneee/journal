import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import '../support/schedule_motion_recording.dart';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const subjects = [
  LessonSlot(
    number: 1,
    entries: [
      LessonEntry(
        subject: 'Финансовая грамотность',
        room: '205',
        teacher: 'А. А. Примерова',
      ),
    ],
  ),
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(
        subject: 'Бухгалтерский учёт',
        room: '301',
        teacher: 'О. И. Примерова',
      ),
      LessonEntry(
        subject: 'Информационные технологии',
        room: 'Лаборатория 2',
        teacher: 'П. Р. Примеров',
      ),
    ],
  ),
  LessonSlot(
    number: 3,
    entries: [
      LessonEntry(
        subject: 'Правоведение',
        room: '104',
        teacher: 'В. А. Примеров',
      ),
    ],
  ),
];

class _TeacherFixture extends ScheduleService {
  Completer<void>? hold;
  @override
  Future<FetchResult> download(DateTime date) async {
    if (hold case final gate?) await gate.future;
    return FetchResult(
      FetchStatus.ok,
      page: ParsedPage(
        rows: [
          const ParsedRow(
            '6312',
            1,
            LessonEntry(
              subject: 'Финансовая грамотность',
              room: '205',
              teacher: 'А. А. Примерова',
            ),
          ),
          const ParsedRow(
            '6314',
            2,
            LessonEntry(
              subject: 'Основы экономики',
              room: '301',
              teacher: 'А. А. Примерова',
            ),
          ),
          const ParsedRow(
            '6312',
            3,
            LessonEntry(
              subject: 'Правоведение',
              room: '104',
              teacher: 'В. А. Примеров',
            ),
          ),
        ],
        headerDates: {},
        hasText: true,
      ),
    );
  }
}

class _FixtureRepo extends ScheduleRepo {
  _FixtureRepo(AppStore store) : super(store, service: _TeacherFixture());
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    if (date.weekday == DateTime.sunday)
      return const DayState(DayStatus.dayOff);
    if (date.weekday == DateTime.saturday)
      return const DayState(DayStatus.notPublished);
    final daySlots = switch (date.weekday) {
      DateTime.monday => [subjects[0], subjects[2]],
      DateTime.thursday => [subjects[1]],
      DateTime.friday => [subjects[0], subjects[1]],
      _ => subjects,
    };
    return DayState(
      DayStatus.ok,
      schedule: DaySchedule(
        date: date,
        group: store.settings.group,
        fetchedAt: minskInstant(date, 8 * 60),
        slots: daySlots,
        previousSlots: [
          const LessonSlot(
            number: 1,
            entries: [
              LessonEntry(
                subject: 'Финансовая грамотность',
                room: '107',
                teacher: 'А. А. Примерова',
              ),
            ],
          ),
          subjects[1],
        ],
      ),
    );
  }
}

void main() {
  final dir = Platform.environment['JOURNAL_SCHEDULE_CAPTURES'];
  final motionDir = Platform.environment['JOURNAL_SCHEDULE_MOTION_DIR'];
  final platform = switch (Platform.environment['JOURNAL_SCHEDULE_PLATFORM']) {
    'android' => TargetPlatform.android,
    null || 'ios' => TargetPlatform.iOS,
    final unsupported => throw ArgumentError.value(
      unsupported,
      'JOURNAL_SCHEDULE_PLATFORM',
      'expected ios or android',
    ),
  };
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (dir == null && motionDir == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'расписание: день, сравнение версий, подгруппы и неделя · ${brightness.name}',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(402, 874);
        debugDefaultTargetPlatformOverride = platform;
        addTearDown(tester.view.reset);
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        store.setGroup('6312');
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((preset) => preset.id == 'week1').profile,
        );
        final repo = _FixtureRepo(store);
        final controller = ScheduleController();
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: StoreScope(
              store: store,
              repo: repo,
              child: MaterialApp(
                theme: AppTheme.themeFor('default', brightness),
                debugShowCheckedModeBanner: false,
                home: Scaffold(body: SchedulePage(controller: controller)),
              ),
            ),
          ),
        );
        controller.jumpTo(DateTime(2026, 12, 22));
        await tester.pumpAndSettle();
        if (motionDir != null) {
          expect(
            Theme.of(tester.element(find.byType(SchedulePage))).platform,
            platform,
          );
          await recordScheduleMotion(
            tester,
            key,
            motionDir,
            brightness,
            holdTeacher: () {
              final source = repo.service as _TeacherFixture;
              final gate = source.hold = Completer<void>();
              return () {
                source.hold = null;
                gate.complete();
              };
            },
          );
          await tester.pumpWidget(const SizedBox());
          await tester.pumpAndSettle();
          controller.dispose();
          await store.flushData();
          store.dispose();
          return;
        }

        Future<void> capture(String state) async {
          expect(tester.takeException(), isNull);
          if (dir == null) return;
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = boundary.toImageSync(pixelRatio: 2);
          try {
            await tester.runAsync(() async {
              final bytes = (await img.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File('$dir/${brightness.name}-$state.png')
                  .writeAsBytes(bytes.buffer.asUint8List());
            });
          } finally {
            img.dispose();
          }
        }

        final changes = find
            .byKey(const ValueKey('schedule-changes'))
            .hitTestable();
        expect(changes, findsOneWidget);
        await capture('day');
        await tester.tap(changes);
        await tester.pumpAndSettle();
        expect(find.text('107 → 205'), findsOneWidget);
        await capture('changes');
        await tester.tap(find.text('Понятно'));
        await tester.pumpAndSettle();
        final action = find.byKey(const ValueKey('pult-action-2'));
        if (action.evaluate().isEmpty) {
          final header = find.byKey(const ValueKey('pult-row-2'));
          await tester.ensureVisible(header);
          await tester.tap(header);
          await tester.pumpAndSettle();
        }
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pumpAndSettle();
        final info = find.byKey(const ValueKey('lesson-information-group'));
        expect(
          find.descendant(of: info, matching: find.text('Бухгалтерский учёт')),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: info,
            matching: find.text('Информационные технологии'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: info,
            matching: find.text('Лаборатория 2 · П. Р. Примеров'),
          ),
          findsOneWidget,
        );
        await capture('subgroups');
        Navigator.of(tester.element(find.byType(LessonDetails))).pop();
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('Ещё'));
        await tester.pumpAndSettle();
        await capture('menu');
        await tester.tap(find.text('Показать неделю'));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('weekly-agenda')), findsOneWidget);
        await capture('week');
        final cell = find.byKey(const ValueKey('week-lesson-2026-12-22-2'));
        await tester.ensureVisible(cell);
        await tester.tap(cell);
        await tester.pumpAndSettle();
        expect(find.byType(LessonDetails), findsOneWidget);
        await capture('week-detail');
        Navigator.of(tester.element(find.byType(LessonDetails))).pop();
        await tester.pumpAndSettle();

        await tester.tap(find.byKey(const ValueKey('open-teacher-schedule')));
        await tester.pumpAndSettle();
        expect(find.text('А. А. Примерова'), findsOneWidget);
        expect(find.text('Основы экономики'), findsOneWidget);
        await capture('teacher');
        final source = repo.service as _TeacherFixture;
        final gate = source.hold = Completer<void>();
        await tester.tap(find.byTooltip('Обновить'));
        await tester.pump(const Duration(milliseconds: 220));
        expect(find.widgetWithText(FilledButton, 'Загрузка…'), findsOneWidget);
        expect(find.text('Основы экономики'), findsOneWidget);
        await capture('teacher-loading');
        source.hold = null;
        gate.complete();
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(FilledButton, 'А. А. Примерова'),
          findsOneWidget,
        );
        await tester.tap(find.byKey(const ValueKey('teacher-picker')));
        await tester.pumpAndSettle();
        expect(find.text('В. А. Примеров'), findsOneWidget);
        await capture('teacher-picker');
        await tester.pumpWidget(const SizedBox());
        await tester.pumpAndSettle();
        controller.dispose();
        await store.flushData();
        store.dispose();
      },
    );
  }
}
