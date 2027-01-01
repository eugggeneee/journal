import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/absences/absence_sheet.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/grades/grade_calculator_sheet.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/marks.dart';
import 'package:journal/ui/schedule/schedule_changes_sheet.dart';
import 'package:journal/ui/settings/bells_sheet.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:journal/ui/tasks/task_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _SheetService extends ScheduleService {
  @override
  Future<FetchResult> fetch(DateTime date, String group) async =>
      const FetchResult(FetchStatus.offline);
  @override
  Future<({List<String> groups, bool offline})> listGroups() async =>
      (groups: List.generate(56, (n) => '${6310 + n}'), offline: false);
}

void main() {
  for (final compact in [false, true]) {
    testWidgets(
      'Шторки приложения в двух положениях, узкий экран с крупным текстом = $compact',
      (t) async {
        t.view
          ..devicePixelRatio = 1
          ..physicalSize = compact
              ? const Size(320, 568)
              : const Size(402, 874);
        addTearDown(t.view.reset);
        t.platformDispatcher.textScaleFactorTestValue = compact ? 2 : 1;
        addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        addTearDown(store.dispose);
        store.settings
          ..group = '6312'
          ..onboarded = true
          ..autoRefresh = false
          ..haptics = false
          ..motion = compact ? 2 : 0;
        store.setThemeMode(compact ? 2 : 1);
        final date = DateTime(2026, 12, 22);
        const subject = 'Геометрия';
        store.saveGrade(Grade(id: '1', date: date, value: 8, subject: subject));
        const slot = LessonSlot(
          number: 2,
          entries: [LessonEntry(subject: subject, teacher: '', room: '201')],
        );
        final schedule = DaySchedule(
          group: '6312',
          date: date,
          fetchedAt: date,
          slots: const [slot],
          previousSlots: const [],
        );
        store.putSchedule(schedule);
        final repo = ScheduleRepo(store, service: _SheetService());
        await t.runAsync(() async {
          for (final (name, asset) in [
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
            ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
            (
              'JournalTimerDigits',
              'assets/fonts/JournalTimerDigits-Regular.ttf',
            ),
          ]) {
            await (FontLoader(name)..addFont(rootBundle.load(asset))).load();
          }
        });
        await t.pumpWidget(JournalApp(store: store, repo: repo));
        await t.pumpAndSettle();
        final openers = <String, void Function(BuildContext)>{
          'bells': (c) => showBellsSheet(c, date),
          'calendar': (c) => showDayPicker(c, date),
          'calculator': (c) => showGradeCalculator(c, subject: subject),
          'grade': (c) => showGradeSheet(c, date: date, subject: subject),
          'groups': (c) =>
              showGroupSheet(c, selected: '6312', onSelected: store.setGroup),
          'lesson': (c) => showLessonSheet(c, date, slot),
          'mark': (c) => showMarkSheet(c, date, lesson: 2),
          'presets': (c) => showRestDayMarkMenu(c, date),
          'changes': (c) => showScheduleChanges(c, schedule, store),
          'absence': (c) => showAbsenceSheet(c, date: date),
          'one': (c) => showLessonAbsence(c, date, slot),
          'whole': (c) => showWholeDayAbsence(c, date, [slot]),
          'form': (c) => showAbsenceForm(c, date: date),
          'task': (c) => showTaskSheet(c, lessonDate: date, subject: subject),
        };
        final handle = find.byKey(const ValueKey('journal-sheet-handle'));
        final sheet = find.byType(BottomSheet);
        final large = compact ? 560.0 : 866.0;
        for (final MapEntry(key: name, value: open) in openers.entries) {
          open(t.element(find.byType(NavigationBar)));
          await t.pumpAndSettle();
          expect(sheet, findsOneWidget, reason: name);
          expect(t.takeException(), isNull, reason: '$name-1-arrival');
          await t.tap(handle);
          await t.pumpAndSettle();
          expect(t.getSize(sheet).height, closeTo(large / 2, 1), reason: name);
          expect(t.takeException(), isNull, reason: '$name-2-medium');
          if (name == 'calendar') {
            expect(find.text('Сегодня').hitTestable(), findsOneWidget);
            expect(find.text('Готово').hitTestable(), findsOneWidget);
          }
          await t.drag(handle, Offset(0, -large * .48));
          await t.pumpAndSettle();
          expect(t.getSize(sheet).height, closeTo(large, 1), reason: name);
          expect(t.takeException(), isNull, reason: '$name-3-expanded');
          await t.binding.handlePopRoute();
          await t.pumpAndSettle();
          expect(sheet, findsNothing, reason: name);
          expect(t.takeException(), isNull, reason: name);
        }
        await t.pumpWidget(const SizedBox.shrink());
      },
    );
  }
}
