import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const history = LessonEntry(subject: 'История', room: '301', teacher: 'А');
const physics = LessonEntry(subject: 'Физика', room: '304', teacher: 'Б');
const pair = LessonSlot(number: 2, entries: [history, physics]);
final anchor = DateTime(2026, 12, 23);

class _Repo extends ScheduleRepo {
  _Repo(super.store, DateTime Function() clock) : super(clock: clock);
  DayState? overrideState;
  Completer<DayState>? pending;
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
  @override
  Future<DayState> load(DateTime day, {bool force = false}) async {
    if (pending case final c?) return c.future;
    final schedule = store.cachedSchedule(store.settings.group, day);
    return overrideState ??
        (schedule == null
            ? const DayState(DayStatus.notPublished)
            : DayState(DayStatus.ok, schedule: schedule, fromCache: true));
  }
}

void main() {
  testWidgets(
    'Shell clears both matte bars for the keyboard and restores them on dismiss',
    (t) async {
      final h = await _Harness.mount(t, 'grades');
      final bar = find.ancestor(
        of: find.byType(NavigationBar),
        matching: find.byType(MatteChrome),
      );
      CoreChromeScope chrome() =>
          t.widget<CoreChromeScope>(find.byType(CoreChromeScope));
      BackdropFilter filter() => t.widget<BackdropFilter>(
        find.descendant(of: bar, matching: find.byType(BackdropFilter)),
      );
      expect(chrome().topMode, TransparencyMode.soft);
      expect(chrome().bottomMode, TransparencyMode.soft);
      expect(filter().enabled, isTrue);
      t.view.viewInsets = const FakeViewPadding(bottom: 260);
      await t.pumpAndSettle();
      expect(chrome().topMode, TransparencyMode.off);
      expect(chrome().bottomMode, TransparencyMode.off);
      expect(chrome().bottomInset, 0);
      expect(filter().enabled, isFalse);
      t.view.viewInsets = const FakeViewPadding();
      await t.pumpAndSettle();
      expect(chrome().topMode, TransparencyMode.soft);
      expect(chrome().bottomMode, TransparencyMode.soft);
      expect(filter().enabled, isTrue);
      await h.finish();
    },
  );

  testWidgets(
    'seven Widget roots open actual destinations; absolute day/week survive cold start',
    (t) async {
      final h = await _Harness.mount(t, 'week/2026-12-27');
      expect(find.byType(WeekView), findsOneWidget);
      expect(h.selected, 1);
      expect(ymd(h.controller.selected), '2026-12-27');
      await h.open('schedule/2026-12-23');
      expect(find.byType(WeekView), findsNothing);
      expect(ymd(h.controller.selected), '2026-12-23');
      await h.open('changes/2026-12-23');
      expect(find.text('Что изменилось').hitTestable(), findsWidgets);
      await h.closeOverlay();
      await h.open('grades');
      expect(h.selected, 2);
      await h.open('absences');
      expect(h.selected, 3);
      await h.open('tasks');
      expect(find.byType(TasksPage), findsOneWidget);
      await h.closeOverlay();
      await h.open('now');
      final details = t.widget<LessonDetails>(find.byType(LessonDetails));
      expect(details.slot.number, 2);
      expect(details.slot.subjects, ['История', 'Физика']);
      await h.closeOverlay();
      await h.open('actions');
      expect(find.text('Действия с парой'), findsOneWidget);
      expect(find.text('Отметка').hitTestable(), findsOneWidget);
      expect(find.text('Пропуск').hitTestable(), findsOneWidget);
      expect(find.text('Пометка').hitTestable(), findsOneWidget);
      await h.finish();
    },
  );

  testWidgets(
    'all widget actions open existing forms; no automatic change even with existing absence',
    (t) async {
      final h = await _Harness.mount(t, 'addGrade');
      expect(find.text('Выберите предмет'), findsOneWidget);
      await t.tap(find.text('Физика').hitTestable());
      await t.pumpAndSettle();
      expect(find.text('Новая отметка'), findsOneWidget);
      expect(find.text('Физика').hitTestable(), findsWidgets);
      expect(h.store.grades, isEmpty);
      // Cold/warm route delivery never discards an unsaved app form.
      await h.open('absences');
      expect(find.text('Новая отметка'), findsOneWidget);
      await h.closeOverlay();
      await h.open('addAbsence');
      expect(find.text('История / Физика'), findsOneWidget);
      expect(h.store.absences, isEmpty);
      await h.closeOverlay();
      h.store.saveAbsence(
        Absence(id: 's', date: anchor, lesson: 2, subject: 'История', hours: 2),
      );
      await h.open('addAbsence');
      expect(find.text('Изменить пропуск'), findsOneWidget);
      expect(h.store.absences.single.id, 's');
      await h.closeOverlay();
      await h.open('addMark');
      expect(find.text('Новая пометка'), findsOneWidget);
      expect(h.store.marks, isEmpty);
      await h.finish();
    },
  );

  testWidgets(
    'wrong or stale group/replies, elapsed lesson, failed data do not create an action',
    (t) async {
      final h = await _Harness.mount(t, 'addGrade');
      expect(find.text('Выберите предмет'), findsOneWidget);
      h.now = minskInstant(anchor, 700);
      await t.tap(find.text('Физика').hitTestable());
      await t.pumpAndSettle();
      expect(find.text('Новая отметка'), findsNothing);
      expect(
        find.textContaining('Текущая пара не подтверждена'),
        findsOneWidget,
      );
      h.now = minskInstant(anchor, 630);
      final old = h.store.cachedSchedule('6312', anchor)!;
      h.repo.overrideState = DayState(
        DayStatus.ok,
        schedule: old,
        fromCache: true,
        note: 'Нет сети',
      );
      await h.open('addMark');
      expect(find.text('Новая пометка'), findsNothing);
      h.repo.overrideState = null;
      final c = h.repo.pending = Completer<DayState>();
      await h.notify('addAbsence');
      await t.pump();
      await t.pump();
      h.store.settings.group = '6399';
      c.complete(DayState(DayStatus.ok, schedule: old));
      await t.pumpAndSettle();
      expect(find.text('История / Физика'), findsNothing);
      expect(h.store.absences, isEmpty);
      expect(h.store.marks, isEmpty);
      expect(h.store.grades, isEmpty);
      await h.finish();
    },
  );

  testWidgets(
    'A delayed native route cannot override a newer manual selection',
    (t) async {
      final h = await _Harness.mount(t, 'grades');
      final native = h.delayNextOpen = Completer<void>();
      await h.notify('absences');
      await t.pump();
      await t.pump();
      expect(h.delayNextOpen, isNull);
      await t.tap(find.byType(NavigationDestination).first);
      await t.pump();
      expect(h.selected, 0);
      native.complete();
      await t.pumpAndSettle();
      expect(h.selected, 0);
      await h.open('absences');
      expect(h.selected, 3);
      await h.finish();
    },
  );

  testWidgets(
    'Returning to the same tab cannot revive a pending widget action',
    (t) async {
      final h = await _Harness.mount(t, 'grades');
      final old = h.store.cachedSchedule('6312', anchor)!;
      final reply = h.repo.pending = Completer<DayState>();
      await h.notify('addMark');
      await t.pump();
      await t.pump();
      for (final index in [3, 2]) {
        await t.tap(find.byType(NavigationDestination).at(index));
        await t.pump();
        await t.pump(const Duration(milliseconds: 48));
        expect(h.selected, index);
      }
      reply.complete(DayState(DayStatus.ok, schedule: old));
      await t.pumpAndSettle();
      expect(find.text('Новая пометка'), findsNothing);
      expect(h.navKey.currentState!.canPop(), isFalse);
      await h.open('addMark');
      expect(find.text('Новая пометка'), findsOneWidget);
      expect(h.store.marks, isEmpty);
      await h.finish();
    },
  );

  testWidgets(
    'late action after midnight is aborted and malformed links do not navigate',
    (t) async {
      final h = await _Harness.mount(t, 'grades');
      final old = h.store.cachedSchedule('6312', anchor)!;
      final c = h.repo.pending = Completer<DayState>();
      await h.notify('addMark');
      await t.pump();
      await t.pump();
      h.now = minskInstant(addDays(anchor, 1), 0);
      c.complete(DayState(DayStatus.ok, schedule: old));
      await t.pumpAndSettle();
      expect(find.text('Новая пометка'), findsNothing);
      await h.open('actions/2026-12-23');
      expect(h.selected, 2);
      expect(h.store.marks, isEmpty);
      await h.finish();
    },
  );
}

class _Harness {
  _Harness(this.t, this.store);
  final WidgetTester t;
  final AppStore store;
  late final _Repo repo = _Repo(store, () => now);
  DateTime now = minskInstant(anchor, 630);
  String? next;
  Completer<void>? delayNextOpen;
  final navKey = GlobalKey<NavigatorState>();
  int get selected =>
      t.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;
  ScheduleController get controller =>
      t.widget<SchedulePage>(find.byType(SchedulePage)).controller;
  static Future<_Harness> mount(WidgetTester t, String first) async {
    t.view.physicalSize = const Size(402, 874);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({
      'release.checked': journalNow().millisecondsSinceEpoch,
    });
    final store = await AppStore.load();
    final h = _Harness(t, store)..next = first;
    store.settings
      ..group = '6312'
      ..autoRefresh = false
      ..onboarded = true;
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          2: BellSlot(start: 620, end: 700, breakStart: 650, breakEnd: 660),
        },
      ),
    );
    store.putSchedule(
      DaySchedule(
        date: anchor,
        group: '6312',
        slots: [pair],
        previousSlots: const [],
        fetchedAt: h.now,
      ),
      memoryOnly: true,
    );
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(WidgetSync.channel, (c) async {
      if (c.method != 'open') return null;
      final r = h.next;
      h.next = null;
      final gate = h.delayNextOpen;
      h.delayNextOpen = null;
      if (gate != null) await gate.future;
      return r;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(WidgetSync.channel, null);
      store.dispose();
    });
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: h.navKey,
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: AppTheme.themeFor('standard', Brightness.light),
        builder: (_, child) =>
            StoreScope(store: store, repo: h.repo, child: child!),
        home: const Shell(),
      ),
    );
    await t.pumpAndSettle();
    return h;
  }

  Future<void> notify(String route) async {
    next = route;
    await t.binding.defaultBinaryMessenger.handlePlatformMessage(
      WidgetSync.channel.name,
      const StandardMethodCodec().encodeMethodCall(
        const MethodCall('routeAvailable'),
      ),
      (_) {},
    );
  }

  Future<void> open(String route) async {
    await notify(route);
    await t.pumpAndSettle();
  }

  Future<void> closeOverlay() async {
    navKey.currentState!.pop();
    await t.pumpAndSettle();
  }

  Future<void> finish() async {
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    await t.pump();
  }
}
