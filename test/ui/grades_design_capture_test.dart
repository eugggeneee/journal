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
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/grades/subject_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const subjects = [
  'Бухгалтерский учёт',
  'Деловые коммуникации',
  'Информатика',
  'Основы экономики',
  'Правоведение',
  'Финансовая грамотность',
];

class _GradeDemo extends ScheduleRepo {
  _GradeDemo(super.store);
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async =>
      const DayState(DayStatus.notPublished);
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

class _CaptureBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

void main() {
  _CaptureBinding();
  final dir = Platform.environment['JOURNAL_GRADES_PREVIEW'];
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
  for (final theme in ['light', 'dark']) {
    testWidgets('Отметки prototype — $theme — actual Flutter render', (
      tester,
    ) async {
      Directory(dir!).createSync(recursive: true);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = const Size(402, 874)
        ..padding = const FakeViewPadding(top: 24, bottom: 12)
        ..viewPadding = const FakeViewPadding(top: 24, bottom: 12);
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        tester.view.reset();
      });
      SharedPreferences.setMockInitialValues({
        'release.checked': DateTime.now().millisecondsSinceEpoch,
      });
      final store = await AppStore.load();
      store.settings
        ..group = '0000'
        ..onboarded = true
        ..themeColor = 'default'
        ..autoRefresh = false
        ..haptics = false
        ..motion = 2;
      store.setThemeMode(theme == 'light' ? 1 : 2);
      final day = DateTime(2026, 12, 22);
      const values = [
        [7, 9, 8, 10, 9],
        [8, 9, 10, 9],
        [6, 8, 9, 10, 10],
        [9, 8, 7],
        [5, 7, 8, 9],
        [8, 10, 9, 10],
      ];
      for (var i = 0; i < subjects.length; i++) {
        for (var j = 0; j < values[i].length; j++) {
          store.saveGrade(
            Grade(
              id: 'preview-$i-$j',
              subject: subjects[i],
              value: values[i][j],
              date: addDays(day, -(values[i].length - 1 - j) * 6 - i),
              kind: j == values[i].length - 1 && i.isEven
                  ? Grade.okrKind
                  : j.isEven
                  ? 'Практическая'
                  : 'Ответ',
            ),
          );
        }
      }
      store.setGoal(subjects.first, 9);
      store.setGoal(subjects[1], 10);
      final key = GlobalKey();
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: JournalApp(store: store, repo: _GradeDemo(store)),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(NavigationDestination).at(2));
      await tester.pumpAndSettle();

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

      Finder scroll() => find.byType(CustomScrollView).hitTestable().first;
      Future<void> drag(double dy) async {
        await tester.drag(scroll(), Offset(0, dy));
        await tester.pumpAndSettle();
      }

      await capture('subjects-top');
      await drag(-420);
      await capture('subjects-list');
      await drag(650);
      await tester.tap(find.text('Журнал').hitTestable());
      await capture('journal-top');
      await drag(-560);
      await capture('journal-list');
      await drag(1000);
      await tester.tap(find.text('Предметы').hitTestable().first);
      await tester.pumpAndSettle();
      final firstSubject = find.text(subjects.first).hitTestable();
      if (firstSubject.evaluate().isEmpty) await drag(-300);
      await tester.tap(firstSubject.first);
      await capture('subject-detail');
      await drag(-420);
      await capture('subject-goal-history');
      Navigator.of(tester.element(find.byType(SubjectPage))).pop();
      await tester.pumpAndSettle();
      for (final grade in List<Grade>.of(store.grades)) {
        store.deleteGrade(grade.id);
      }
      await capture('empty');
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    }, skip: dir == null);
  }
}
