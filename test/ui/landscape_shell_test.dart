import 'dart:ui' show Tristate;

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LandscapeRepo extends ScheduleRepo {
  _LandscapeRepo(super.store);

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async =>
      DayState(DayStatus.ok, schedule: _schedule(date));

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

DaySchedule _schedule(DateTime date) => DaySchedule(
  date: date,
  group: '0000',
  slots: [
    for (final (number, name) in [
      (1, 'Математика'),
      (2, 'ТоварПродТов'),
      (3, 'ЭкономикаОрган'),
      (4, 'Информатика'),
    ])
      LessonSlot(
        number: number,
        entries: [
          LessonEntry(subject: name, room: '214', teacher: 'А. С. Миронова'),
        ],
      ),
  ],
  fetchedAt: journalNow(),
);

Finder _key(String name) => find.byKey(ValueKey(name));

Future<AppStore> _mount(
  WidgetTester tester, {
  required TargetPlatform platform,
  required bool dark,
  required double scale,
  required FakeViewPadding padding,
  bool records = true,
}) async {
  debugDefaultTargetPlatformOverride = platform;
  // ignore: invalid_use_of_visible_for_testing_member
  SharedPreferences.setMockInitialValues({
    'data_v1': '{"app":"journal","version":3,"settings":{"followThemeIcon":false},"grades":[],"absences":[],"marks":[],"tasks":[]}',
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(853, 393);
  tester.view.padding = padding;
  tester.view.viewPadding = padding;
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
    debugDefaultTargetPlatformOverride = null;
  });
  final store = await AppStore.load();
  addTearDown(store.dispose);
  store.settings
    ..group = '0000'
    ..onboarded = true
    ..themeColor = 'default'
    ..themeMode = dark ? 2 : 1
    ..autoRefresh = false
    ..haptics = false
    ..motion = 2;
  final day = today();
  store.putSchedule(_schedule(day));
  if (records) {
    for (var i = 0; i < 10; i++) {
      store.saveGrade(
        Grade(id: 'grade-$i', date: day, subject: 'Математика', value: i + 1),
      );
    }
    store.saveAbsence(
      Absence(
        id: 'absent',
        date: day,
        lesson: 3,
        subject: 'ЭкономикаОрган',
        hours: 2,
      ),
    );
  }
  await tester.pumpWidget(
    JournalApp(store: store, repo: _LandscapeRepo(store)),
  );
  await tester.pumpAndSettle();
  return store;
}

void main() {
  testWidgets('телефонная альбомная панель учитывает выступы с обеих сторон', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await _mount(
      tester,
      platform: TargetPlatform.iOS,
      dark: true,
      scale: 1,
      padding: const FakeViewPadding(left: 44, right: 36, bottom: 20),
    );
    final rail = tester.getRect(_key('compact-phone-rail'));
    expect(rail.left, 44);
    expect(rail.width, 56);
    expect(rail.bottom, 373);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.bySemanticsLabel('Расписание'), findsOneWidget);
    expect(tester.getRect(_key('home-primary-pane')).left, rail.right);
    expect(tester.getRect(_key('home-overview-pane')).right, 817);

    for (var index = 0; index < 4; index++) {
      final destination = _key('compact-phone-rail-$index');
      expect(tester.getSize(destination), const Size(56, 48));
      await tester.tap(destination);
      await tester.pumpAndSettle();
      expect(
        tester
            .getSemantics(destination)
            .getSemanticsData()
            .flagsCollection
            .isSelected,
        Tristate.isTrue,
      );
      expect(tester.takeException(), isNull);
    }
    expect(_key('absence-landscape-overview'), findsOneWidget);
    expect(_key('fab-absence'), findsNothing);
    final addAbsence = _key('landscape-add-absence');
    expect(tester.getSize(addAbsence).height, greaterThanOrEqualTo(48));
    await tester.tap(addAbsence);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();

    // Flip the safe area and then rotate. Neither should reset the tab.
    tester.view.padding = const FakeViewPadding(right: 44, bottom: 22);
    tester.view.viewPadding = tester.view.padding;
    await tester.pumpAndSettle();
    expect(tester.getRect(_key('compact-phone-rail')).left, 0);
    tester.view.physicalSize = const Size(393, 853);
    tester.view.padding = const FakeViewPadding(top: 44, bottom: 28);
    tester.view.viewPadding = tester.view.padding;
    await tester.pumpAndSettle();
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
      3,
    );
    expect(_key('fab-absence'), findsOneWidget);
    expect(addAbsence, findsNothing);

    tester.view.physicalSize = const Size(1024, 768);
    await tester.pumpAndSettle();
    expect(_key('compact-phone-rail'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.byType(NavigationRail), findsNothing);
    expect(
      tester
          .getSemantics(_key('compact-phone-rail-3'))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(_key('landscape-add-absence'), findsOneWidget);
    expect(_key('fab-absence'), findsNothing);
    expect(tester.takeException(), isNull);
    semantics.dispose();
  });

  testWidgets(
    'крупный шрифт: компактное добавление не перекрывает пол-экрана',
    (tester) async {
      await _mount(
        tester,
        platform: TargetPlatform.android,
        dark: true,
        scale: 2,
        padding: const FakeViewPadding(),
      );
      tester.view.physicalSize = const Size(320, 568);
      await tester.pumpAndSettle();
      for (final (tab, id, label, action) in [
        (2, 'fab-grade', 'Отметка', 'Добавить отметку'),
        (3, 'fab-absence', 'Пропуск', 'Добавить пропуск'),
      ]) {
        await tester.tap(find.byType(NavigationDestination).at(tab));
        await tester.pumpAndSettle();
        final fab = _key(id);
        expect(tester.getSize(fab), const Size(56, 56));
        expect(find.byTooltip(action), findsOneWidget);
        expect(fab.hitTestable(), findsOneWidget);
        await tester.tap(fab);
        await tester.pumpAndSettle();
        expect(find.byType(BottomSheet), findsOneWidget);
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
        tester.platformDispatcher.textScaleFactorTestValue = 1;
        await tester.pumpAndSettle();
        expect(
          find.descendant(of: fab, matching: find.text(label)),
          findsOneWidget,
        );
        expect(tester.getSize(fab).width, greaterThan(56));
        tester.platformDispatcher.textScaleFactorTestValue = 2;
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    },
  );

  for (final (platform, dark) in [
    (TargetPlatform.iOS, false),
    (TargetPlatform.android, true),
  ]) {
    testWidgets('same routes, lesson actions and four tabs on phone and tablet '
        '${platform.name}', (tester) async {
      final store = await _mount(
        tester,
        platform: platform,
        dark: dark,
        scale: 1,
        padding: const FakeViewPadding(),
      );
      for (final size in [
        const Size(393, 853),
        const Size(540, 853), // narrow iPad/Android split window
        const Size(820, 1180),
        const Size(1180, 820),
        const Size(1280, 800),
      ]) {
        tester.view.physicalSize = size;
        tester.view.padding = const FakeViewPadding(top: 24, bottom: 20);
        tester.view.viewPadding = tester.view.padding;
        await tester.pumpAndSettle();
        final landscape = size.width > size.height;
        Finder destination(int index) => landscape
            ? _key('compact-phone-rail-$index')
            : find.byType(NavigationDestination).at(index);
        expect(find.byType(NavigationRail), findsNothing);
        if (landscape) {
          expect(find.byType(NavigationBar), findsNothing);
          expect(tester.getSize(_key('compact-phone-rail')).width, 168);
          expect(
            find.descendant(
              of: _key('compact-phone-rail'),
              matching: find.text('Расписание'),
            ),
            findsOneWidget,
          );
          final iconStarts = <double>{};
          final labelStarts = <double>{};
          for (var index = 0; index < 4; index++) {
            final row = destination(index);
            expect(row.hitTestable(), findsOneWidget);
            iconStarts.add(
              tester
                  .getTopLeft(
                    find.descendant(of: row, matching: find.byType(Icon)),
                  )
                  .dx,
            );
            labelStarts.add(
              tester
                  .getTopLeft(
                    find.descendant(of: row, matching: find.byType(Text)),
                  )
                  .dx,
            );
          }
          expect(iconStarts, hasLength(1));
          expect(labelStarts, hasLength(1));
          await tester.tap(destination(0));
          await tester.pumpAndSettle();
          final primary = tester.getRect(_key('home-primary-pane'));
          final secondary = tester.getRect(_key('home-overview-pane'));
          expect(primary.right + 1, closeTo(secondary.left, .01));
          expect(primary.top, secondary.top);
          expect(primary.left, greaterThanOrEqualTo(168));
          expect(
            secondary.right - primary.left,
            closeTo(size.width - 168, .01),
          );
        } else {
          expect(find.byType(NavigationDestination), findsNWidgets(4));
          expect(_key('compact-phone-rail'), findsNothing);
          expect(
            tester.getSize(find.byType(NavigationBar)).width,
            lessThanOrEqualTo(840),
          );
        }
        Finder modal() => find.byType(LessonDetails);
        await tester.tap(destination(1));
        await tester.pumpAndSettle();
        expect(find.byTooltip('Календарь'), findsOneWidget);
        expect(_key('open-teacher-schedule'), findsOneWidget);
        expect(find.byTooltip('Ещё'), findsOneWidget);
        if (landscape) {
          final strip = tester.getRect(_key('schedule-week-strip'));
          final header = tester.getRect(_key('schedule-chrome-header'));
          expect(strip.height, 48);
          expect(strip.bottom, lessThanOrEqualTo(header.bottom));
        }
        expect(modal(), findsNothing, reason: 'no preopened lesson at $size');
        final actions = find.byTooltip('Действия пары').hitTestable();
        if (actions.evaluate().isEmpty) {
          final row = find
              .byWidgetPredicate(
                (w) =>
                    w is InkWell &&
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith('pult-row-'),
              )
              .hitTestable()
              .first;
          await tester.tap(row);
          await tester.pumpAndSettle();
        }
        expect(actions, findsOneWidget);
        await tester.tap(actions);
        await tester.pumpAndSettle();
        expect(modal(), findsOneWidget);
        expect(
          find.text('Добавить отметку по предмету').hitTestable(),
          findsOneWidget,
        );
        tester.state<NavigatorState>(find.byType(Navigator).first).pop();
        await tester.pumpAndSettle();
        expect(modal(), findsNothing);

        await tester.tap(destination(2));
        await tester.pumpAndSettle();
        expect(
          _key(landscape ? 'landscape-add-grade' : 'fab-grade').hitTestable(),
          findsOneWidget,
        );
        expect(
          _key('grades-landscape-summary'),
          landscape ? findsOneWidget : findsNothing,
        );
        await tester.tap(destination(3));
        await tester.pumpAndSettle();
        expect(
          _key(landscape ? 'landscape-add-absence' : 'fab-absence')
              .hitTestable(),
          findsOneWidget,
        );
        expect(
          _key('absence-landscape-overview'),
          landscape ? findsOneWidget : findsNothing,
        );
        expect(store.grades, hasLength(10));
        expect(store.absences, hasLength(1));
        expect(tester.takeException(), isNull, reason: 'layout at $size');
      }
    });
  }

  testWidgets('200 процентов: Android, разделы и калькулятор с клавиатурой', (
    tester,
  ) async {
    await _mount(
      tester,
      platform: TargetPlatform.android,
      dark: false,
      scale: 2,
      padding: const FakeViewPadding(left: 18, right: 24, bottom: 22),
    );
    expect(_key('home-overview-pane'), findsNothing);
    expect(tester.getRect(_key('home-primary-pane')).left, 74);
    expect(tester.getRect(_key('home-primary-pane')).right, 829);
    await tester.tap(_key('compact-phone-rail-2'));
    await tester.pumpAndSettle();
    expect(find.text('Средний балл'), findsOneWidget);
    await tester.tap(find.byTooltip('Калькулятор среднего балла'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(TextField), findsWidgets);
    final target = _key('grade-calculator-target');
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    await tester.showKeyboard(target);
    await tester.pump();

    tester.view.viewInsets = const FakeViewPadding(bottom: 270);
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(
      tester
          .widget<EditableText>(find.byType(EditableText).first)
          .focusNode
          .hasFocus,
      isTrue,
    );
    expect(tester.takeException(), isNull);
    tester.view.viewInsets = const FakeViewPadding();
    await tester.pumpAndSettle();
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await tester.tap(_key('compact-phone-rail-3'));
    await tester.pumpAndSettle();
    expect(_key('absence-landscape-overview'), findsNothing);
    expect(find.text('Календарь'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'iPad 200%: боковая панель остаётся, содержимое в одной колонке',
    (tester) async {
      await _mount(
        tester,
        platform: TargetPlatform.iOS,
        dark: true,
        scale: 2,
        padding: const FakeViewPadding(top: 24, bottom: 20),
      );
      tester.view.physicalSize = const Size(1180, 820);
      await tester.pumpAndSettle();
      expect(_key('compact-phone-rail'), findsOneWidget);
      expect(_key('home-overview-pane'), findsNothing);
      await tester.tap(_key('compact-phone-rail-3'));
      await tester.pumpAndSettle();
      expect(_key('absence-landscape-overview'), findsNothing);
      expect(_key('landscape-add-absence').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      tester.view.physicalSize = const Size(500, 480);
      await tester.pumpAndSettle();
      expect(_key('compact-phone-rail'), findsNothing);
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('пустые записи используют ширину, кнопки остаются рабочими', (
    tester,
  ) async {
    await _mount(
      tester,
      platform: TargetPlatform.iOS,
      dark: false,
      scale: 1,
      padding: const FakeViewPadding(right: 44, bottom: 20),
      records: false,
    );
    await tester.tap(_key('compact-phone-rail-2'));
    await tester.pumpAndSettle();
    expect(_key('empty-records-landscape'), findsOneWidget);
    await tester.tap(find.text('Добавить отметку'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);
    tester.state<NavigatorState>(find.byType(Navigator).first).pop();
    await tester.pumpAndSettle();
    await tester.tap(_key('compact-phone-rail-3'));
    await tester.pumpAndSettle();
    expect(_key('empty-records-landscape'), findsOneWidget);
    await tester.tap(find.text('Подробнее о семестре'));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets(
    'открытая форма сохраняет ввод и фокус при поворотах в обе стороны',
    (tester) async {
      await _mount(
        tester,
        platform: TargetPlatform.iOS,
        dark: true,
        scale: 1,
        padding: const FakeViewPadding(left: 44, right: 36, bottom: 20),
      );
      await tester.tap(_key('compact-phone-rail-2'));
      await tester.pumpAndSettle();
      final target = _key('grade-calculator-target');
      Future<void> portrait() async {
        tester.view.physicalSize = const Size(393, 853);
        tester.view.padding = const FakeViewPadding(top: 44, bottom: 28);
        tester.view.viewPadding = tester.view.padding;
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      Future<void> landscape() async {
        tester.view.physicalSize = const Size(853, 393);
        tester.view.padding = const FakeViewPadding(right: 44, bottom: 20);
        tester.view.viewPadding = tester.view.padding;
        tester.view.viewInsets = const FakeViewPadding(bottom: 186);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }

      Future<EditableText> enter() async {
        await tester.tap(find.byTooltip('Калькулятор среднего балла'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(target);
        await tester.enterText(target, '8,75');
        await tester.pumpAndSettle();
        return tester.widget<EditableText>(
          find.descendant(of: target, matching: find.byType(EditableText)),
        );
      }

      EditableText current() => tester.widget<EditableText>(
        find.descendant(of: target, matching: find.byType(EditableText)),
      );
      final fromDialog = await enter();
      expect(find.byType(Dialog), findsOneWidget);
      await portrait();
      expect(find.byType(Dialog), findsOneWidget);
      expect(current().controller.text, '8,75');
      expect(current().focusNode, same(fromDialog.focusNode));
      expect(current().focusNode.hasFocus, isTrue);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      tester.view.viewInsets = const FakeViewPadding();
      await tester.pumpAndSettle();

      final fromSheet = await enter();
      expect(find.byType(BottomSheet), findsOneWidget);
      await landscape();
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(current().controller.text, '8,75');
      expect(current().focusNode, same(fromSheet.focusNode));
      expect(current().focusNode.hasFocus, isTrue);
    },
  );
}
