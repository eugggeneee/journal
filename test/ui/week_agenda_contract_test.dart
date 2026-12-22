import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Repo extends ScheduleRepo {
  _Repo(super.store);
  final waiting = <String, Completer<DayState>>{};
  bool waitOld = false;
  static const subject =
      'Информационные технологии в профессиональной деятельности';
  DayState data(DateTime day, String group) => DayState(
    DayStatus.ok,
    schedule: DaySchedule(
      date: day,
      group: group,
      fetchedAt: day,
      slots: [
        LessonSlot(
          number: 2,
          entries: [
            LessonEntry(
              subject: '$subject · $group',
              room: 'Лаборатория 10',
              teacher: 'А. А. Примеров',
            ),
            const LessonEntry(
              subject: 'Физика',
              room: '108',
              teacher: 'И. А. Примерова',
            ),
          ],
        ),
      ],
    ),
  );
  @override
  Future<DayState> load(DateTime day, {bool force = false}) {
    final group = store.settings.group, key = '$group|${ymd(day)}';
    if (waitOld && group == '1000')
      return (waiting[key] ??= Completer()).future;
    return Future.value(data(day, group));
  }
}

void main() {
  testWidgets(
    'смена группы: даже поздний ответ старой недели не подменяет новые пары',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.setGroup('1000');
      final repo = _Repo(store)..waitOld = true;
      final date = DateTime(2026, 12, 22);
      await tester.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: repo,
            child: Scaffold(
              body: WeekView(
                selected: date,
                refresh: 0,
                onShift: (_) {},
                onOpenDay: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(repo.waiting, hasLength(7));
      store.setGroup('2000');
      await tester.pumpAndSettle();
      expect(
        find.textContaining('${_Repo.subject} · 2000', findRichText: true),
        findsWidgets,
      );
      for (final e in repo.waiting.entries) {
        e.value.complete(repo.data(parseYmd(e.key.split('|').last)!, '1000'));
      }
      await tester.pumpAndSettle();
      expect(
        find.textContaining('${_Repo.subject} · 1000', findRichText: true),
        findsNothing,
      );
      expect(
        find.textContaining('${_Repo.subject} · 2000', findRichText: true),
        findsWidgets,
      );
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
  testWidgets('неделя не отбирает ручную прокрутку при поздней загрузке дней', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.setGroup('1000');
    final repo = _Repo(store)..waitOld = true;
    final sunday = DateTime(2026, 12, 27);
    tester.view.physicalSize = const Size(360, 370);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: StoreScope(
          store: store,
          repo: repo,
          child: Scaffold(
            body: WeekView(
              selected: sunday,
              refresh: 0,
              onShift: (_) {},
              onOpenDay: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final list = find.byKey(const ValueKey('weekly-agenda'));
    final scroll = tester.widget<SingleChildScrollView>(list).controller!;
    expect(scroll.offset, greaterThan(0));
    await tester.drag(list, const Offset(0, 1000));
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    for (final e in repo.waiting.entries) {
      e.value.complete(repo.data(parseYmd(e.key.split('|').last)!, '1000'));
    }
    await tester.pumpAndSettle();
    expect(scroll.offset, 0);
    expect(
      find.byKey(const ValueKey('week-date-2026-12-27')).hitTestable(),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
    store.dispose();
  });
  testWidgets(
    '320dp, 200%: неизвестные часы не выдумываются, подгруппы и заметка доступны',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.setGroup('6312');
      final day = DateTime(2026, 12, 22);
      final repo = _Repo(store);
      store.saveMark(
        DayMark(id: 'agenda-note', date: day, lesson: 2, label: 'Зачёт'),
      );
      tester.view.physicalSize = const Size(320, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('default', Brightness.dark),
          builder: (context, nav) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(2)),
            child: StoreScope(store: store, repo: repo, child: nav!),
          ),
          home: Scaffold(
            body: WeekView(
              selected: day,
              refresh: 0,
              onShift: (_) {},
              onOpenDay: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final cell = find.byKey(ValueKey('week-lesson-${ymd(day)}-2'));
      expect(
        find.descendant(
          of: cell,
          matching: find.textContaining('Время не указано'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cell, matching: find.textContaining('2 подгруппы')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: cell, matching: find.text('Зачёт')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: cell,
          matching: find.textContaining(
            'Физика · ауд. 108',
            findRichText: true,
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.ensureVisible(cell);
      await tester.tap(cell);
      await tester.pumpAndSettle();
      expect(find.byType(LessonDetails), findsOneWidget);
      expect(find.text('Физика'), findsWidgets);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
    },
  );
}
