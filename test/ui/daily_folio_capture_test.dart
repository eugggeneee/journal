import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const pairs = [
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
        subject: 'Информатика',
        room: '212',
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
        teacher: 'А. А. Примерова',
      ),
    ],
  ),
  LessonSlot(
    number: 4,
    entries: [
      LessonEntry(
        subject: 'Основы экономики',
        room: '208',
        teacher: 'М. Г. Примерова',
      ),
    ],
  ),
];

class Demo extends ScheduleRepo {
  Demo(super.store);
  @override
  Future<DayState> load(DateTime d, {bool force = false}) async => DayState(
    DayStatus.ok,
    schedule: DaySchedule(date: d, group: '6312', fetchedAt: d, slots: pairs),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final dir = Platform.environment['JOURNAL_DAY_CAPTURES'];
  final android = Platform.environment['JOURNAL_DAY_PLATFORM'] == 'android';
  const clock = String.fromEnvironment('JOURNAL_CLOCK');
  setUpAll(() async {
    if (dir == null) return;
    for (final (family, p) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(p))).load();
    }
  });
  for (final theme in ['light', 'dark'])
    testWidgets(
      'production daily folio · $theme: real lesson states and actions',
      (tester) async {
        expect(
          clock,
          '2026-12-22T08:08:00Z',
          reason: 'Run this optional capture with the documented frozen Minsk time.',
        );
        Directory(dir!).createSync(recursive: true);
        debugDefaultTargetPlatformOverride = android
            ? TargetPlatform.android
            : TargetPlatform.iOS;
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = android
            ? const Size(432, 969.6)
            : const Size(402, 874);
        tester.view.padding = android
            ? const FakeViewPadding(top: 24, bottom: 24)
            : const FakeViewPadding(top: 24, bottom: 12);
        tester.view.viewPadding = tester.view.padding;
        addTearDown(() {
          debugDefaultTargetPlatformOverride = null;
          tester.view.reset();
        });
        SharedPreferences.setMockInitialValues({
          'release.checked': DateTime.now().millisecondsSinceEpoch,
        });
        final store = await AppStore.load();
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..themeColor = 'default'
          ..autoRefresh = false
          ..haptics = false
          ..motion = 2;
        store.setThemeMode(theme == 'light' ? 1 : 2);
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((b) => b.id == 'week1').profile,
        );
        final d = DateTime(2026, 12, 22);
        store.putSchedule(
          DaySchedule(
            date: d,
            group: '6312',
            fetchedAt: DateTime(2026, 12, 22, 10, 57),
            slots: pairs,
          ),
        );
        final key = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: JournalApp(store: store, repo: Demo(store)),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byType(NavigationDestination).at(1));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<NavigationBar>(find.byType(NavigationBar))
              .selectedIndex,
          1,
        );
        Future<void> capture(String name) async {
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: '$theme $name');
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          await tester.runAsync(() async {
            final pic = await boundary.toImage(pixelRatio: 2);
            final bytes = await pic.toByteData(format: ui.ImageByteFormat.png);
            await File('$dir/$theme-$name.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            pic.dispose();
          });
        }

        Finder row(int n) => find.byKey(ValueKey('pult-row-$n')).hitTestable();
        Finder action(int n) =>
            find.byKey(ValueKey('pult-action-$n')).hitTestable();
        expect(action(2), findsOneWidget);
        expect(find.textContaining('О. И. Примерова'), findsWidgets);
        expect(find.textContaining('П. Р. Примеров'), findsWidgets);
        await capture('current');
        for (final (name, start, focus) in [
          ('before-day', 12 * 60, 1),
          ('after-day', 6 * 60, 4),
        ]) {
          store.setBellProfile(
            kBellWeek,
            generateBells(
              BellPlan(
                firstStart: start,
                count: 4,
                pairMinutes: 45,
                breakMinutes: 5,
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(action(focus), findsOneWidget);
          expect(find.text('Идёт сейчас'), findsNothing);
          await capture(name);
        }
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((b) => b.id == 'week1').profile,
        );
        await tester.pumpAndSettle();
        expect(find.byType(DayTimeline), findsWidgets);
        store.saveMark(
          DayMark(id: 'folio-note', date: d, lesson: 2, label: 'Консультация'),
        );
        store.saveAbsence(
          Absence(
            id: 'folio-absence',
            date: d,
            lesson: 2,
            subject: 'Информатика',
            hours: 1,
            excused: true,
            note: 'Справка',
          ),
        );
        store.saveTask(
          Task(
            id: 'folio-task',
            text: 'Подготовить оборотную ведомость',
            due: d,
            date: d,
            lesson: 2,
            homework: true,
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Подготовить оборотную ведомость'), findsOneWidget);
        await capture('records');
        store.deleteTask('folio-task');
        store.deleteAbsence('folio-absence');
        store.deleteMark('folio-note');
        await tester.pumpAndSettle();
        await tester.tap(action(2));
        await tester.pumpAndSettle();
        expect(find.byType(LessonDetails), findsOneWidget);
        await capture('actions');
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
        await tester.ensureVisible(
          find.byKey(const ValueKey('pult-row-3')).first,
        );
        await tester.tap(row(3));
        await tester.pumpAndSettle();
        expect(action(3), findsOneWidget);
        expect(action(2), findsNothing);
        await capture('next');
        await tester.tap(row(3));
        await tester.pumpAndSettle();
        expect(action(3), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.ensureVisible(find.byKey(const ValueKey('pult-row-1')));
        await tester.tap(row(1));
        await tester.pumpAndSettle();
        expect(action(1), findsOneWidget);
        expect(find.text('Завершена'), findsWidgets);
        await capture('finished');
        store.setBellProfile(kBellWeek, const BellProfile());
        await tester.pumpAndSettle();
        expect(find.text('Время не указано'), findsWidgets);
        expect(find.text('Идёт сейчас'), findsNothing);
        await capture('no-bells');
        await tester.pumpWidget(const SizedBox());
        store.dispose();
      },
      skip: dir == null,
    );
}
