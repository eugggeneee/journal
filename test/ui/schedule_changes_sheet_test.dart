import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/lesson_card.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final date = DateTime(2030, 12, 9);
const changeButton = ValueKey('schedule-changes');

LessonSlot lesson(String room) => LessonSlot(
  number: 1,
  entries: [LessonEntry(subject: 'Математика', room: room, teacher: 'А. Бета')],
);

class _Service extends ScheduleService {
  List<LessonSlot> slots = [lesson('302')];

  @override
  Future<FetchResult> fetch(DateTime date, String group) async =>
      FetchResult(FetchStatus.ok, slots: slots);
}

void main() {
  testWidgets(
    'main page stays current; connected summary stays frozen and read-only',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup('6312');
      final service = _Service();
      final repo = ScheduleRepo(store, service: service);
      await tester.pumpWidget(
        StoreScope(
          store: store,
          repo: repo,
          child: MaterialApp(
            home: Scaffold(
              body: DayView(date: date, onJump: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dayEntry = find.byKey(const ValueKey('pult-subgroup-1-0'));
      Finder inEntry(String label) =>
          find.descendant(of: dayEntry, matching: find.text(label));
      expect(inEntry('ауд. 302'), findsOneWidget);
      expect(inEntry('А. Бета'), findsOneWidget);
      expect(find.byKey(changeButton), findsNothing);

      service.slots = [lesson('214')];
      await repo.load(date, force: true);
      await tester.pumpAndSettle();
      expect(inEntry('ауд. 214'), findsOneWidget);
      expect(inEntry('А. Бета'), findsOneWidget);
      expect(find.textContaining('Обновлено в '), findsOneWidget);
      expect(inEntry('ауд. 302'), findsNothing);
      await tester.tap(find.byKey(changeButton));
      await tester.pumpAndSettle();
      final summary = find.byKey(const ValueKey('schedule-change-1'));
      final roomDelta = find.descendant(
        of: summary,
        matching: find.text('302 → 214'),
      );
      expect(roomDelta, findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('schedule-change-list')),
          matching: find.text('1-я пара · кабинет'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: summary, matching: find.byType(LessonCard)),
        findsNothing,
      );
      await tester.longPress(summary);
      await tester.pumpAndSettle();
      expect(store.absences, isEmpty);

      service.slots = [lesson('330')];
      await repo.load(date, force: true);
      await tester.pumpAndSettle();
      expect(roomDelta, findsOneWidget);
      expect(find.text('214 → 330'), findsNothing);
      await tester.tap(find.text('Понятно'));
      await tester.pumpAndSettle();
      expect(inEntry('ауд. 330'), findsOneWidget);
      expect(inEntry('А. Бета'), findsOneWidget);
      expect(inEntry('ауд. 302'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('joined trigger is one operation across its visual segments', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 874);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    store.setGroup('6312');
    final service = _Service();
    final repo = ScheduleRepo(store, service: service);
    await repo.load(date, force: true);
    service.slots = [lesson('214')];
    await repo.load(date, force: true);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: repo,
        child: MaterialApp(
          theme: AppTheme.themeFor('auto', Brightness.light),
          home: Scaffold(
            body: DayView(date: date, onJump: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final trigger = find.byKey(changeButton);
    final hitBox = tester.getRect(trigger);
    expect(hitBox.height, greaterThanOrEqualTo(48));
    expect(hitBox.width, greaterThanOrEqualTo(48));
    final semantics = tester.ensureSemantics();
    try {
      await tester.pump();
      const announcement = 'Что изменилось: 1 пара';
      final announced = find.bySemanticsLabel(announcement);
      expect(announced, findsOneWidget);
      final data = tester.getSemantics(announced).getSemanticsData();
      expect(data.label, announcement);
      expect(data.flagsCollection.isButton, isTrue);
      expect(data.flagsCollection.isEnabled, Tristate.isTrue);
      expect(data.hasAction(SemanticsAction.tap), isTrue);
      // Exercise keyboard traversal, not implementation-specific Focus nodes.
      Tristate focus() => tester
          .getSemantics(announced)
          .getSemanticsData()
          .flagsCollection
          .isFocused;
      for (var i = 0; i < 20 && focus() != Tristate.isTrue; i++) {
        await tester.sendKeyEvent(LogicalKeyboardKey.tab);
        await tester.pump();
      }
      expect(focus(), Tristate.isTrue);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Понятно'), findsOneWidget);
      await tester.tap(find.text('Понятно'));
      await tester.pumpAndSettle();
      expect(find.text('Понятно'), findsNothing);
    } finally {
      semantics.dispose();
    }

    for (final x in [hitBox.left + 18, hitBox.right - 18]) {
      await tester.tapAt(Offset(x, hitBox.center.dy));
      await tester.pumpAndSettle();
      expect(find.text('Что изменилось'), findsWidgets);
      expect(find.text('Понятно'), findsOneWidget);
      await tester.tap(find.text('Понятно'));
      await tester.pumpAndSettle();
      expect(find.text('Понятно'), findsNothing);
    }
    expect(
      store.cachedSchedule('6312', date)!.slots.single.entries.single.room,
      '214',
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('multi-field and subgroup summaries keep both versions intact', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(402, 874);
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    store.setGroup('6312');
    LessonSlot slot(int number, List<(String, String, String)> rows) =>
        LessonSlot(
          number: number,
          entries: [
            for (final (subject, room, teacher) in rows)
              LessonEntry(subject: subject, room: room, teacher: teacher),
          ],
        );
    final service = _Service()
      ..slots = [
        slot(1, [('Математика', '302', 'А. Бета')]),
        slot(2, [('Физика', '101', 'О. Ом'), ('Химия', '102', 'М. Соль')]),
      ];
    final repo = ScheduleRepo(store, service: service);
    await repo.load(date, force: true);
    service.slots = [
      slot(1, [('Алгебра', '214', 'И. Гамма')]),
      slot(2, [('Химия', '101', 'М. Соль'), ('Физика', '102', 'О. Ом')]),
      slot(3, [('Информатика', '303', 'В. Код')]),
    ];
    await repo.load(date, force: true);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: repo,
        child: MaterialApp(
          theme: AppTheme.themeFor('auto', Brightness.light),
          home: Scaffold(
            body: DayView(date: date, onJump: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(changeButton));
    await tester.pumpAndSettle();
    Finder within(int number, String text) => find.descendant(
      of: find.byKey(ValueKey('schedule-change-$number')),
      matching: find.text(text),
    );
    for (final text in [
      'предмет: Математика → Алгебра',
      'кабинет: 302 → 214',
      'преподаватель: А. Бета → И. Гамма',
    ]) {
      expect(within(1, text), findsOneWidget);
    }
    expect(
      within(2, 'Было: Физика · ауд. 101 · О. Ом / Химия · ауд. 102 · М. Соль'),
      findsOneWidget,
    );
    expect(
      within(
        2,
        'Стало: Химия · ауд. 101 · М. Соль / Физика · ауд. 102 · О. Ом',
      ),
      findsOneWidget,
    );
    final added = within(3, 'Появилась в расписании');
    await tester.ensureVisible(added);
    await tester.pumpAndSettle();
    expect(added, findsOneWidget);
    expect(within(3, 'Информатика'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, brightness) in const [
    (Size(320, 480), Brightness.light),
    (Size(480, 320), Brightness.dark),
  ]) {
    testWidgets('all removed on compact empty day: $size $brightness', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup('6312');
      final service = _Service();
      final repo = ScheduleRepo(store, service: service);
      await repo.load(date, force: true);
      service.slots = const [];
      await repo.load(date, force: true);
      final controller = ScheduleController();
      await tester.pumpWidget(
        StoreScope(
          store: store,
          repo: repo,
          child: MaterialApp(
            theme: AppTheme.themeFor('auto', brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SchedulePage(controller: controller),
              bottomNavigationBar: const SizedBox(height: 56),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      expect(find.text('Занятий нет'), findsOneWidget);
      expect(find.byType(LessonCard), findsNothing);
      expect(find.byKey(changeButton), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(changeButton));
      await tester.pumpAndSettle();
      final removed = find.text('В расписании больше нет');
      await tester.ensureVisible(removed);
      await tester.pumpAndSettle();
      expect(removed, findsOneWidget);
      expect(find.text('1-я пара · убрана'), findsOneWidget);
      expect(find.byType(LessonCard), findsNothing);
      expect(find.text('Понятно'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
