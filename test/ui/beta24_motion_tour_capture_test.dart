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
import 'package:journal/main.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'daily_folio_capture_test.dart' show Demo, pairs;

// Optional, real Flutter-engine frames from JournalApp (never a hand-made
// mockup). This provides temporal/visual evidence, not physical-device FPS.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final output = Platform.environment['JOURNAL_MOTION_TOUR'];
  final rate =
      int.tryParse(Platform.environment['JOURNAL_MOTION_TOUR_FPS'] ?? '') == 30
      ? 30
      : 60;
  final cadence = Duration(microseconds: (1000000 / rate).round());
  const frozen = String.fromEnvironment('JOURNAL_CLOCK');
  setUpAll(() async {
    if (output == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'beta.24 actual application motion tour ${platform.name} ${brightness.name}',
        (t) async {
          expect(frozen, '2026-12-22T08:08:00Z');
          debugDefaultTargetPlatformOverride = platform;
          t.view.physicalSize = platform == TargetPlatform.iOS
              ? const Size(402, 874)
              : const Size(432, 970);
          t.view.devicePixelRatio = 1;
          t.view.padding = platform == TargetPlatform.iOS
              ? const FakeViewPadding(top: 24, bottom: 12)
              : const FakeViewPadding(top: 24, bottom: 24);
          t.view.viewPadding = t.view.padding;
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            t.view.reset();
            Motion.level = 0;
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
            ..motion = 0;
          store.setThemeMode(brightness == Brightness.light ? 1 : 2);
          store.setBellProfile(
            kBellWeek,
            kBellPresets.firstWhere((b) => b.id == 'week1').profile,
          );
          final day = studyDay();
          for (final date in [day, addDays(day, 1), addDays(day, -1)]) {
            store.putSchedule(
              DaySchedule(
                date: date,
                group: '6312',
                fetchedAt: date,
                slots: pairs,
              ),
            );
          }
          store.saveGrade(
            Grade(
              id: 'tour-mark-a',
              subject: 'Бухгалтерский учёт',
              value: 9,
              date: day,
            ),
          );
          store.saveGrade(
            Grade(
              id: 'tour-mark-b',
              subject: 'Бухгалтерский учёт',
              value: 10,
              date: addDays(day, -1),
            ),
          );
          store.saveGrade(
            Grade(
              id: 'tour-mark-c',
              subject: 'Информатика',
              value: 8,
              date: day,
              kind: Grade.okrKind,
            ),
          );
          store.saveAbsence(
            Absence(
              id: 'tour-absence',
              date: day,
              lesson: 1,
              subject: 'Финансовая грамотность',
              hours: 2,
              excused: false,
            ),
          );
          store.saveTask(
            Task(
              id: 'tour-task',
              text: 'Подготовить оборотную ведомость',
              due: day,
              subject: 'Бухгалтерский учёт',
            ),
          );
          store.setGoal('Бухгалтерский учёт', 10);
          final key = GlobalKey();
          await t.pumpWidget(
            RepaintBoundary(
              key: key,
              child: JournalApp(store: store, repo: Demo(store)),
            ),
          );
          await t.pumpAndSettle();
          var sequence = 0;
          final root = Directory('$output/${platform.name}-${brightness.name}')
            ..createSync(recursive: true);
          Future<void> frame(String clip, int n) async {
            expect(t.takeException(), isNull, reason: '$clip:$n');
            final boundary =
                key.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            await t.runAsync(() async {
              final pic = await boundary.toImage(pixelRatio: 1.5);
              try {
                final bytes = (await pic.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                final dir = Directory('${root.path}/$clip')
                  ..createSync(recursive: true);
                await File('${dir.path}/${n.toString().padLeft(3, '0')}.png')
                    .writeAsBytes(bytes.buffer.asUint8List());
              } finally {
                pic.dispose();
              }
            });
          }

          Future<void> clip(
            String name,
            Future<void> Function() action, {
            int? samples,
          }) async {
            final label = '${(++sequence).toString().padLeft(2, '0')}-$name';
            await t.pumpAndSettle();
            await frame(label, 0);
            await action();
            await t.pump();
            final count = samples ?? (rate * .54).round();
            for (var f = 1; f <= count; f++) {
              await t.pump(cadence);
              await frame(label, f);
            }
            await t.pumpAndSettle();
            await frame(label, count + 1);
            expect(t.takeException(), isNull, reason: label);
          }

          Future<void> tap(Finder f) async {
            final target = f.hitTestable();
            expect(target, findsWidgets);
            await t.tap(target.first);
          }

          Future<void> tab(int i) =>
              tap(find.byType(NavigationDestination).at(i));
          Future<void> pop() async {
            final nav = t.state<NavigatorState>(find.byType(Navigator).first);
            expect(nav.canPop(), true);
            nav.pop();
          }

          await clip(
            'home-fold',
            () => tap(find.byTooltip('Свернуть карточку')),
          );
          await clip(
            'home-expand',
            () => tap(find.byTooltip('Развернуть карточку')),
          );
          await clip('tab-schedule', () => tab(1));
          await clip(
            'lesson-fold',
            () => tap(find.byKey(const ValueKey('pult-row-2'))),
          );
          await clip(
            'lesson-expand',
            () => tap(find.byKey(const ValueKey('pult-row-2'))),
          );
          await clip('schedule-menu', () => tap(find.byTooltip('Ещё')));
          expect(
            find.byKey(const ValueKey('schedule-action-deck')),
            findsOneWidget,
          );
          await clip('menu-close', pop);
          await clip('tab-grades', () => tab(2));
          await clip('grades-journal', () => tap(find.text('Журнал')));
          await clip('tab-absences', () => tab(3));
          await clip('absence-journal', () => tap(find.text('Журнал')));
          await clip('settings-open', () => tap(find.byTooltip('Настройки')));
          await clip('settings-appearance', () => tap(find.text('Оформление')));
          await clip('settings-back', pop);
          await clip('settings-close', pop);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pump();
          store.dispose();
        },
        skip: output == null,
      );
    }
  }
}
