import 'dart:async';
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
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/kit/foundation/platform_transparency.dart';
import 'package:journal/ui/settings/theme_page.dart';
import 'package:journal/ui/settings/transparency_page.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_folio_capture_test.dart' show pairs;

class _MotionRepo extends ScheduleRepo {
  _MotionRepo(super.store);
  @override
  Future<DayState> load(DateTime d, {bool force = false}) async => DayState(
    DayStatus.ok,
    schedule: DaySchedule(date: d, group: '6312', fetchedAt: d, slots: pairs),
  );
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

/// The ordinary test renderer replaces physical shadows with elevation-sized
/// strokes to stabilize goldens. Visual proof must paint real shadows.
class _MotionCaptureBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

/// Optional frame capture at simulated 60 Hz. Not physical-device telemetry.
/// JOURNAL_MOTION_SHORT=1 trims idle waits and duplicate reverse actions.
void main() {
  final root = Platform.environment['JOURNAL_MOTION_CAPTURES'];
  final concise = Platform.environment['JOURNAL_MOTION_SHORT'] == '1';
  if (root == null) {
    TestWidgetsFlutterBinding.ensureInitialized();
  } else {
    _MotionCaptureBinding();
  }
  setUpAll(() async {
    if (root == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final (theme, platform) in [
    ('light', TargetPlatform.android),
    ('dark', TargetPlatform.iOS),
  ]) {
    testWidgets(
      'actual expressive motion frames $theme',
      (t) async {
        expect(
          const String.fromEnvironment('JOURNAL_CLOCK'),
          '2026-12-22T08:08:00Z',
        );
        final dir = Directory('$root/$theme')..createSync(recursive: true);
        debugDefaultTargetPlatformOverride = platform;
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(400, 860);
        t.view.padding = const FakeViewPadding(top: 32, bottom: 24);
        t.view.viewPadding = t.view.padding;
        final messenger = t.binding.defaultBinaryMessenger;
        if (platform == TargetPlatform.iOS) {
          messenger.setMockMethodCallHandler(
            PlatformTransparency.channel,
            (_) async => false,
          );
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
          ..motion = 0;
        store.setThemeMode(theme == 'light' ? 1 : 2);
        store.setTransparency(2);
        store.setBellProfile(
          kBellWeek,
          kBellPresets.firstWhere((b) => b.id == 'week1').profile,
        );
        store.putSchedule(
          DaySchedule(date: date, group: '6312', fetchedAt: date, slots: pairs),
        );
        for (final (i, slot) in pairs.indexed) {
          final subject = slot.entries.first.subject;
          store.saveGrade(
            Grade(
              id: 'grade-$i',
              subject: subject,
              value: 7 + i % 4,
              date: addDays(date, -i),
              kind: 'Ответ',
            ),
          );
          if (i < 3) {
            store.saveAbsence(
              Absence(
                id: 'absence-$i',
                subject: subject,
                date: addDays(date, -i - 1),
                lesson: i + 1,
                hours: 1,
                excused: i.isEven,
              ),
            );
          }
        }
        store.saveTask(
          Task(
            id: 'task-1',
            text: 'Подготовить оборотную ведомость',
            date: date,
            due: addDays(date, 1),
            lesson: 2,
            homework: true,
          ),
        );
        store.saveTask(
          Task(
            id: 'task-2',
            text: 'Повторить тему договора',
            date: date,
            due: addDays(date, 3),
            lesson: 3,
            homework: true,
          ),
        );
        final key = GlobalKey();
        await t.pumpWidget(
          RepaintBoundary(
            key: key,
            child: JournalApp(store: store, repo: _MotionRepo(store)),
          ),
        );
        await t.pumpAndSettle();
        int frame = 0;
        Future<void> snap() async {
          expect(t.takeException(), isNull);
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final img = boundary.toImageSync(pixelRatio: 1.5);
          await t.runAsync(() async {
            final data = await img.toByteData(format: ui.ImageByteFormat.png);
            await File(
              '${dir.path}/frame-${(frame++).toString().padLeft(5, '0')}.png',
            ).writeAsBytes(data!.buffer.asUint8List());
          });
          img.dispose();
        }

        Future<void> track(int frames) async {
          final count = concise && frames > 36 ? 36 : frames;
          for (var i = 0; i < count; i++) {
            await t.pump(const Duration(microseconds: 16667));
            await snap();
          }
        }

        Future<void> hold(int frames) async {
          if (frame == 0) await snap();
          final previous = File(
            '${dir.path}/frame-${(frame - 1).toString().padLeft(5, '0')}.png',
          );
          final count = concise ? (frames >= 20 ? 12 : 4) : frames;
          for (var i = 0; i < count; i++) {
            previous.copySync(
              '${dir.path}/frame-${(frame++).toString().padLeft(5, '0')}.png',
            );
          }
        }

        Future<void> settled() async {
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
        }

        Future<void> touch(
          Finder finder, {
          int press = 7,
          int release = 44,
        }) async {
          if (finder.hitTestable().evaluate().isEmpty) {
            await t.ensureVisible(finder.first);
            await settled();
          }
          final target = finder.hitTestable().first;
          expect(target, findsOneWidget);
          final gesture = await t.startGesture(t.getCenter(target));
          await track(concise && press > 5 ? 5 : press);
          await gesture.up();
          await track(release);
          await settled();
          await snap();
          await hold(9);
        }

        NavigatorState nav() =>
            t.state<NavigatorState>(find.byType(Navigator).first);
        Future<void> pop() async {
          nav().pop();
          await track(concise ? 30 : 36);
          await settled();
          await snap();
          await hold(8);
        }

        Future<void> tab(String label) async {
          await touch(
            find.widgetWithText(NavigationDestination, label),
            press: 5,
            release: 62,
          );
        }

        try {
          await snap();
          await hold(24);
          await touch(find.byTooltip('Свернуть карточку'), release: 55);
          await touch(find.byTooltip('Развернуть карточку'), release: 55);
          await tab('Расписание');
          await touch(find.byKey(const ValueKey('pult-row-3')), release: 50);
          await touch(find.byTooltip('Ещё'), release: 34);
          await touch(find.text('Показать неделю'), release: 46);
          if (!concise) {
            await touch(find.byTooltip('Ещё'), release: 35);
            await touch(find.text('Показать день'), release: 48);
          }
          await tab('Отметки');
          await touch(find.text('Журнал'), release: 48);
          if (!concise) {
            await touch(find.text('Предметы'), release: 48);
          }
          unawaited(
            showGradeSheet(
              nav().context,
              subject: pairs.first.entries.first.subject,
              date: date,
            ),
          );
          await track(40);
          await settled();
          await touch(find.text('10'), release: 42);
          await pop();
          await tab('Пропуски');
          await touch(find.text('Журнал'), release: 45);
          if (!concise) {
            await touch(find.text('Календарь'), release: 45);
          }
          await tab('Главная');
          unawaited(
            nav().push<void>(
              MaterialPageRoute(builder: (_) => const TasksPage()),
            ),
          );
          await track(54);
          await settled();
          await touch(
            find.bySemanticsLabel('Отметить выполненным'),
            release: 43,
          );
          await pop();
          // Let the real undo interval expire before entering settings.
          // Its idle pause is omitted; the visible dismissal is captured.
          await t.pump(const Duration(seconds: 5));
          await track(20);
          await settled();
          unawaited(
            nav().push<void>(
              MaterialPageRoute(builder: (_) => const ThemePage()),
            ),
          );
          await track(54);
          await settled();
          unawaited(
            nav().push<void>(
              MaterialPageRoute(builder: (_) => const TransparencyPage()),
            ),
          );
          await track(54);
          await settled();
          await touch(find.text('Мягкая'), release: 43);
          if (!concise) {
            await touch(find.text('Выразительная'), release: 43);
            await pop();
            await pop();
          }
          await hold(24);
        } finally {
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
        }
        expect(frame, greaterThan(concise ? 750 : 1000));
      },
      skip: root == null,
      timeout: const Timeout(Duration(minutes: 8)),
    );
  }
}
