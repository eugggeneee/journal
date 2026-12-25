import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/bells.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/kit/foundation/platform_transparency.dart';
import 'package:journal/ui/kit/inputs/settings_tiles.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/settings/transparency_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_folio_capture_test.dart' show pairs;

const _subjects = [
  'Финансовая грамотность',
  'Бухгалтерский учёт',
  'Информатика',
  'Правоведение',
  'Основы экономики',
  'Деловые коммуникации',
  'Статистика',
  'История Беларуси',
];

const _allPairs = [
  ...pairs,
  LessonSlot(
    number: 5,
    entries: [
      LessonEntry(
        subject: 'Деловые коммуникации',
        room: '208',
        teacher: 'А. А. Примерова',
      ),
    ],
  ),
  LessonSlot(
    number: 6,
    entries: [
      LessonEntry(
        subject: 'Статистика',
        room: '101',
        teacher: 'М. Г. Примерова',
      ),
    ],
  ),
  LessonSlot(
    number: 7,
    entries: [
      LessonEntry(
        subject: 'История Беларуси',
        room: '307',
        teacher: 'П. Р. Примеров',
      ),
    ],
  ),
];

class _CaptureRepo extends ScheduleRepo {
  _CaptureRepo(super.store);

  @override
  Future<DayState> load(DateTime d, {bool force = false}) async => DayState(
    DayStatus.ok,
    schedule: DaySchedule(
      date: d,
      group: '6312',
      fetchedAt: journalNow(),
      slots: _allPairs,
    ),
  );
}

/// Captures must not use the test binding's elevation-sized shadow strokes.
class _ChromeCaptureBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

/// Optional actual Flutter renderer capture (not physical OS screenshots).
/// JOURNAL_CHROME_CAPTURE=/tmp/chrome flutter test
/// --dart-define=JOURNAL_CLOCK=2026-12-22T08:08:00Z
/// test/ui/chrome_capture_test.dart
void main() {
  final dir = Platform.environment['JOURNAL_CHROME_CAPTURE'];
  if (dir == null) {
    TestWidgetsFlutterBinding.ensureInitialized();
  } else {
    _ChromeCaptureBinding();
  }
  setUpAll(() async {
    if (dir == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final theme in ['light', 'dark']) {
      testWidgets('capture core chrome ${platform.name} $theme', (t) async {
        const clock = String.fromEnvironment('JOURNAL_CLOCK');
        expect(clock, '2026-12-22T08:08:00Z');
        final directory = Directory(dir!)..createSync(recursive: true);
        debugDefaultTargetPlatformOverride = platform;
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = platform == TargetPlatform.iOS
            ? const Size(402, 874)
            : const Size(432, 970);
        t.view.padding = platform == TargetPlatform.iOS
            ? const FakeViewPadding(top: 24, bottom: 12)
            : const FakeViewPadding(top: 24, bottom: 24);
        t.view.viewPadding = t.view.padding;
        final messenger = t.binding.defaultBinaryMessenger;
        if (platform == TargetPlatform.iOS) {
          messenger.setMockMethodCallHandler(PlatformTransparency.channel, (
            call,
          ) async {
            expect(call.method, 'get');
            return false;
          });
        }
        addTearDown(() {
          messenger.setMockMethodCallHandler(
            PlatformTransparency.channel,
            null,
          );
          debugDefaultTargetPlatformOverride = null;
          t.view.reset();
        });

        SharedPreferences.setMockInitialValues({
          'release.checked': DateTime.now().millisecondsSinceEpoch,
        });
        final store = await AppStore.load();
        final date = DateTime(2026, 12, 22);
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..themeColor = 'default'
          ..autoRefresh = false
          ..haptics = false
          ..motion = 2;
        store.setThemeMode(theme == 'light' ? 1 : 2);
        store.setTransparency(1);
        store.setTransparencyTopBars(true);
        store.setTransparencyBottomNav(true);
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((b) => b.id == 'week1').profile,
        );
        store.putSchedule(
          DaySchedule(
            date: date,
            group: '6312',
            fetchedAt: DateTime(2026, 12, 22, 10, 57),
            slots: _allPairs,
          ),
        );
        for (var i = 0; i < _subjects.length; i++) {
          store.saveGrade(
            Grade(
              id: 'grade-$i',
              subject: _subjects[i],
              value: 6 + i % 5,
              date: addDays(date, -i),
              kind: i.isEven ? 'Ответ' : Grade.okrKind,
            ),
          );
          store.saveGrade(
            Grade(
              id: 'second-$i',
              subject: _subjects[i],
              value: 8 + i % 3,
              date: addDays(date, -10 - i),
              kind: 'Практическая работа',
            ),
          );
          if (i < 6) {
            store.saveAbsence(
              Absence(
                id: 'absence-$i',
                date: addDays(date, -i - 1),
                lesson: i + 1,
                subject: _subjects[i],
                hours: i.isEven ? 2 : 1,
                excused: i.isEven,
                note: i.isEven ? 'По справке' : '',
              ),
            );
          }
        }
        store.saveTask(
          Task(
            id: 'task-1',
            text: 'Подготовить оборотную ведомость',
            due: addDays(date, 1),
            date: date,
            lesson: 2,
            homework: true,
          ),
        );
        store.saveTask(
          Task(
            id: 'task-2',
            text: 'Повторить тему договора',
            due: addDays(date, 3),
            date: date,
            lesson: 3,
            homework: true,
          ),
        );

        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: JournalApp(store: store, repo: _CaptureRepo(store)),
          ),
        );

        Future<void> settle() async {
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        }

        Future<void> capture(String name) async {
          await settle();
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final filters = find.byWidgetPredicate(
            (w) => w is BackdropFilter && w.enabled,
          );
          if (name == 'day-expressive' || name == 'day-soft') {
            final dayChrome = t.widgetList<MatteChrome>(
              find.byType(MatteChrome),
            );
            expect(
              dayChrome.where((w) => w.mode != TransparencyMode.off).length,
              greaterThanOrEqualTo(2),
            );
            expect(filters, findsWidgets);
          }
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 2);
            final bytes = await image.toByteData(
              format: ui.ImageByteFormat.png,
            );
            await File('${directory.path}/${platform.name}-$theme-$name.png')
                .writeAsBytes(bytes!.buffer.asUint8List());
            image.dispose();
          });
        }

        Future<void> tab(int index) async {
          await t.tap(find.byType(NavigationDestination).at(index));
          await settle();
          expect(
            t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
            index,
          );
        }

        ScrollPosition scrollPosition(Finder page) {
          final states = t.stateList<ScrollableState>(
            find.descendant(of: page, matching: find.byType(Scrollable)),
          );
          final vertical =
              states.where((s) {
                final p = s.position;
                return p.hasContentDimensions &&
                    (p.axisDirection == AxisDirection.down ||
                        p.axisDirection == AxisDirection.up);
              }).toList()..sort(
                (a, b) => b.position.maxScrollExtent.compareTo(
                  a.position.maxScrollExtent,
                ),
              );
          expect(vertical, isNotEmpty);
          return vertical.first.position;
        }

        Future<void> scroll(Finder page, double requested) async {
          final position = scrollPosition(page);
          position.jumpTo(
            requested
                .clamp(position.minScrollExtent, position.maxScrollExtent)
                .toDouble(),
          );
          await settle();
        }

        await settle();
        await capture('home');
        await scroll(find.byType(HomePage), 220);
        await capture('home-scrolled');

        await tab(1);
        await capture('day');
        await t.tap(find.byTooltip('Ещё').hitTestable().first);
        await settle();
        await capture('day-quick-actions');
        await t.tap(find.byTooltip('Закрыть').hitTestable().first);
        await settle();
        final day = find.byWidgetPredicate((w) => w is DayView && w.visible);
        await scroll(day, 180);
        expect(scrollPosition(day).pixels, greaterThan(0));
        await capture('day-soft');
        store.setTransparency(2);
        await capture('day-expressive');
        store.setTransparency(0);
        await capture('day-solid');
        store.setTransparency(1);
        await settle();

        store.setWeekView(true);
        await settle();
        await capture('week');
        await scroll(find.byType(WeekView), 320);
        await capture('week-scrolled');
        store.setWeekView(false);
        await settle();

        await tab(2);
        await capture('grades');
        await scroll(find.byType(GradesPage), 180);
        await capture('grades-scrolled');
        await scroll(find.byType(GradesPage), 0);
        await t.tap(find.text('Журнал').hitTestable().first);
        await settle();
        await capture('grades-journal');

        await tab(3);
        await capture('absences');
        await scroll(find.byType(AbsencesPage), 180);
        await capture('absences-scrolled');
        await scroll(find.byType(AbsencesPage), 0);
        await t.tap(find.text('Журнал').hitTestable().first);
        await settle();
        await capture('absences-journal');

        await t.tap(find.byTooltip('Настройки').hitTestable().first);
        await settle();
        await capture('settings');
        await t.tap(find.text('Оформление').hitTestable().first);
        await settle();
        await capture('appearance');
        final transparency = find.descendant(
          of: find.byType(SettingsTile),
          matching: find.text('Прозрачность'),
        );
        if (transparency.evaluate().isEmpty) {
          await t.scrollUntilVisible(transparency, 150);
        }
        await t.ensureVisible(transparency);
        await settle();
        await t.tap(transparency.hitTestable().first);
        await settle();
        expect(find.byType(TransparencyPage), findsOneWidget);
        for (final mode in [0, 1, 2]) {
          store.setTransparency(mode);
          await settle();
          await capture('transparency-$mode');
        }
        await scroll(find.byType(TransparencyPage), 220);
        await capture('transparency-options');

        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
        store.dispose();
      }, skip: dir == null);
    }
  }
}
