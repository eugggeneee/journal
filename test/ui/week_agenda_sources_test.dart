import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/visible_clock.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _mon = DateTime(2030, 12, 30); // Семь дней пересекают границу года.

class _Source extends ScheduleRepo {
  _Source(super.store);
  final calls = <(DateTime, bool)>[];
  final waiting = <DateTime, Completer<DayState>>{};
  bool hold = false;
  DayState? overrideMonday;
  String edition = 'A';
  DayState snapshot(DateTime date, {String? text, int number = 3}) => DayState(
    DayStatus.ok,
    schedule: DaySchedule(
      date: date,
      group: store.settings.group,
      fetchedAt: date,
      slots: [
        LessonSlot(
          number: number,
          entries: [
            LessonEntry(
              subject: text ?? '$edition/${ymd(date)}',
              room: '201',
              teacher: 'Педагог А',
            ),
            const LessonEntry(
              subject: 'Практикум',
              room: '302',
              teacher: 'Педагог Б',
            ),
          ],
        ),
      ],
    ),
  );
  @override
  Future<DayState> load(DateTime date, {bool force = false}) {
    calls.add((date, force));
    if (hold) return (waiting[date] ??= Completer<DayState>()).future;
    return Future.value(
      sameDay(date, _mon) && overrideMonday != null
          ? overrideMonday!
          : snapshot(date),
    );
  }
}

void main() {
  late AppStore store;
  late _Source repo;
  Future<void> prepare() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
    store.setAutoRefresh(false);
    repo = _Source(store);
  }

  Future<void> start(
    WidgetTester t,
    ValueNotifier<(DateTime, int)> point, {
    double width = 390,
    double scale = 1,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = Size(width, 874);
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        builder: (c, nav) => MediaQuery(
          data: MediaQuery.of(c).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(store: store, repo: repo, child: nav!),
        ),
        home: Scaffold(
          body: ValueListenableBuilder<(DateTime, int)>(
            valueListenable: point,
            builder: (c, v, _) => WeekView(
              selected: v.$1,
              refresh: v.$2,
              onShift: (_) {},
              onOpenDay: (_) {},
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> stop(WidgetTester t, ValueNotifier<(DateTime, int)> p) async {
    await t.pumpWidget(const SizedBox());
    p.dispose();
    store.dispose();
  }

  testWidgets(
    'неделя: причина отсутствия пар и сохранённые данные не подменяют друг друга',
    (t) async {
      await prepare();
      final point = ValueNotifier((_mon, 0));
      final blank = DaySchedule(
        date: _mon,
        group: '6312',
        fetchedAt: _mon,
        slots: [],
      );
      final cases = <(DayState, String)>[
        (DayState(DayStatus.ok, schedule: blank), 'Занятий нет'),
        (const DayState(DayStatus.dayOff), 'Выходной'),
        (
          const DayState(DayStatus.dayOff, reason: RestReason.possible),
          'Возможно, выходной',
        ),
        (const DayState(DayStatus.noGroup), 'Группа не найдена'),
        (const DayState(DayStatus.notPublished), 'Не опубликовано'),
        (const DayState(DayStatus.archiveUnavailable), 'Архив недоступен'),
        (const DayState(DayStatus.offline), 'Нет сети'),
        (const DayState(DayStatus.error), 'Ошибка загрузки'),
        (repo.snapshot(_mon, number: 0), 'Ошибка загрузки'),
      ];
      repo.overrideMonday = cases.first.$1;
      await start(t, point, width: 320, scale: 2);
      final lesson = find.byKey(ValueKey('week-lesson-${ymd(_mon)}-3'));
      for (final (i, option) in cases.indexed) {
        if (i != 0) {
          repo.overrideMonday = option.$1;
          point.value = (_mon, i);
          await t.pumpAndSettle();
        }
        expect(find.text(option.$2), findsOneWidget);
        for (final label in cases.map((o) => o.$2).toSet().difference({
          option.$2,
        })) {
          expect(
            find.text(label),
            findsNothing,
            reason: '${option.$2} ≠ $label',
          );
        }
        expect(lesson, findsNothing);
        expect(t.takeException(), isNull);
      }
      const note = 'Нет сети — показано сохранённое расписание';
      final cached = repo.snapshot(_mon, text: 'Кэшированная пара').schedule!;
      repo.overrideMonday = DayState(
        DayStatus.ok,
        schedule: cached,
        fromCache: true,
        note: note,
      );
      point.value = (_mon, cases.length);
      await t.pumpAndSettle();
      expect(find.text(note), findsOneWidget);
      expect(lesson, findsOneWidget);
      await t.ensureVisible(lesson);
      await t.tap(lesson);
      await t.pumpAndSettle();
      final detail = t.widget<LessonDetails>(find.byType(LessonDetails));
      expect(detail.date, _mon);
      expect(detail.slot, same(cached.slots.single));
      expect(detail.slot.entries.last.room, '302');
      expect(t.takeException(), isNull);
      await stop(t, point);
    },
  );
  testWidgets('неделя: неподтверждённый кэш не выдаётся за текущую пару', (
    t,
  ) async {
    await prepare();
    final point = ValueNotifier((_mon, 0));
    store.setBellProfile(
      kBellWeek,
      const BellProfile(slots: {3: BellSlot(start: 500, end: 600)}),
    );
    final snapshot = repo.snapshot(_mon);
    repo.overrideMonday = snapshot;
    await start(t, point);
    final clock = t.state(find.byType(WeekView)) as VisibleClock;
    clock.onVisibleClock(minskInstant(_mon, 530), resumed: true);
    await t.pumpAndSettle();
    final row = find.byKey(ValueKey('week-lesson-${ymd(_mon)}-3'));
    Finder live() => find.descendant(of: row, matching: find.text('Сейчас'));
    expect(live(), findsOneWidget);
    repo.overrideMonday = DayState(
      DayStatus.ok,
      schedule: snapshot.schedule!,
      fromCache: true,
      note: 'Нет сети — сохранённое расписание',
    );
    point.value = (_mon, 1);
    await t.pumpAndSettle();
    // didUpdateWidget resamples the wall clock, so replay the fixed study day.
    clock.onVisibleClock(minskInstant(_mon, 530), resumed: true);
    await t.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(live(), findsNothing);
    expect(find.text('Нет сети — сохранённое расписание'), findsOneWidget);
    expect(t.takeException(), isNull);
    await stop(t, point);
  });

  testWidgets(
    'год, полночь, принудительная проверка и устаревшие ответы: одна загрузка на дату',
    (t) async {
      await prepare();
      final point = ValueNotifier((_mon, 0));
      repo.hold = true;
      await start(t, point);
      expect(repo.calls, hasLength(7));
      expect(repo.calls.map((v) => v.$1), [
        for (var i = 0; i < 7; i++) addDays(_mon, i),
      ]);
      final pending = {...repo.waiting};
      repo.hold = false;
      repo.edition = 'Свежая';
      final next = addDays(_mon, 7);
      point.value = (next, 0);
      await t.pumpAndSettle();
      expect(repo.calls, hasLength(14));
      point.value = (addDays(next, 2), 0);
      await t.pumpAndSettle();
      expect(repo.calls, hasLength(14));
      for (final e in pending.entries) {
        e.value.complete(repo.snapshot(e.key, text: 'Нельзя показывать'));
      }
      await t.pumpAndSettle();
      expect(
        find.textContaining('Нельзя показывать', findRichText: true),
        findsNothing,
      );
      final fresh = find.byKey(ValueKey('week-lesson-${ymd(next)}-3'));
      expect(fresh, findsOneWidget);
      final state = t.state(find.byType(WeekView)) as VisibleClock<WeekView>;
      state.onVisibleClock(minskInstant(next, 1439), resumed: false);
      await t.pump();
      expect(
        find.bySemanticsLabel(
          RegExp('${RegExp.escape(longDate(next))}, Сегодня'),
        ),
        findsOneWidget,
      );
      final tue = addDays(next, 1);
      state.onVisibleClock(minskInstant(tue, 0), resumed: true);
      await t.pump();
      expect(
        find.bySemanticsLabel(
          RegExp('${RegExp.escape(longDate(tue))}, Сегодня'),
        ),
        findsOneWidget,
      );
      expect(
        find.bySemanticsLabel(
          RegExp('${RegExp.escape(longDate(next))}, Сегодня'),
        ),
        findsNothing,
      );
      expect(repo.calls, hasLength(14));
      point.value = (next, 1);
      await t.pumpAndSettle();
      expect(repo.calls, hasLength(21));
      expect(repo.calls.skip(14).every((v) => v.$2), isTrue);
      expect(t.takeException(), isNull);
      await stop(t, point);
    },
  );
}
