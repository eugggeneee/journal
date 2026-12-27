import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/check_coordinator.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/notification_sync.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CheckStub extends ScheduleCheckCoordinator {
  _CheckStub(AppStore store, DateTime Function() clock)
    : super(store, clock: clock);
  List<DateTime> queried = [];
  List<CheckRecord> shown = [];
  int reads = 0;
  bool failRead = false;
  int manualRuns = 0;

  @override
  Future<List<CheckEvent>> history() async => [];

  @override
  Future<String> report() async => throw StateError('unavailable');

  @override
  Future<List<CheckRecord>> records({Iterable<DateTime>? days}) async {
    queried = days?.toList() ?? [];
    reads++;
    if (failRead) throw StateError('unavailable');
    return shown;
  }

  @override
  Future<void> run({bool manual = false}) async {
    if (manual) {
      manualRuns++;
      failRead = false;
    }
  }
}

class _SyncStub extends NotificationSync {
  _SyncStub(AppStore store, this.stub) : super(store);
  final _CheckStub stub;
  int requests = 0;
  @override
  ScheduleCheckCoordinator get checks => stub;

  @override
  Future<bool> request({bool exact = false}) async {
    requests++;
    return false;
  }
}

void main() {
  testWidgets('Ошибка копирования статистики оставляет историю открытой', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.settings.group = '0000';
    store.settings.onboarded = true;
    final sync = _SyncStub(
      store,
      _CheckStub(store, () => DateTime.utc(2026, 12, 19, 8)),
    );
    addTearDown(store.dispose);
    addTearDown(sync.dispose);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        alerts: sync,
        child: const MaterialApp(home: AlertSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('История расписания'), 140);
    await tester.tap(find.text('История расписания'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Скопировать статистику проверок'));
    await tester.pumpAndSettle();
    expect(find.text('Не удалось скопировать статистику'), findsOneWidget);
    expect(find.text('Публикаций и замен пока нет'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('При запрете доставки очередь отделена от плана Journal', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.settings.group = '0000';
    store.settings.onboarded = true;
    store.setAlerts(lessons: true);
    final sync = _SyncStub(
      store,
      _CheckStub(store, () => DateTime.utc(2026, 12, 19, 8)),
    )..status = AlertStatus.blocked;
    addTearDown(store.dispose);
    addTearDown(sync.dispose);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        alerts: sync,
        child: const MaterialApp(home: AlertSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    // Кнопки одной группы строятся вместе. Прокручиваем до зоны касания,
    // а не только до появления Text в дереве.
    await tester.scrollUntilVisible(
      find.text('Предстоящие напоминания').hitTestable(),
      140,
    );
    await tester.tap(find.text('Предстоящие напоминания'));
    await tester.pumpAndSettle();
    expect(find.text('План Journal · время телефона'), findsOneWidget);
    expect(
      find.textContaining('Система не разрешила доставку'),
      findsOneWidget,
    );
    sync.status = AlertStatus.ready;
    sync.checked();
    await tester.pumpAndSettle();
    expect(find.textContaining('Система не разрешила доставку'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Отдельные даты, актуальность и запрос разрешения независимы', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(412, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.settings.group = '0000';
    store.settings.onboarded = true;
    final checks = _CheckStub(store, () => DateTime.utc(2026, 12, 17, 8));
    final sync = _SyncStub(store, checks);
    addTearDown(store.dispose);
    addTearDown(sync.dispose);
    await tester.pumpWidget(
      StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        alerts: sync,
        child: const MaterialApp(home: AlertSettingsPage()),
      ),
    );
    await tester.pumpAndSettle();
    expect(checks.queried.map(ymd), [
      '2026-12-17',
      '2026-12-18',
      '2026-12-19',
      '2026-12-21',
    ]);
    expect(find.text('Ещё не проверяли'), findsNWidgets(4));
    final reads = checks.reads;
    sync.open('tasks');
    await tester.pumpAndSettle();
    expect(checks.reads, reads, reason: 'Несвязанное событие не читает SQLite');
    await tester.tap(find.text('Автопроверка расписания'));
    await tester.pumpAndSettle();
    expect(store.checkSchedule, isTrue);
    expect(sync.requests, 0);
    checks.shown = [
      (
        day: DateTime(2026, 12, 18),
        attempt: DateTime.utc(2026, 12, 17, 8, 40),
        success: DateTime.utc(2026, 12, 17, 8, 25),
        status: 'Нет связи',
      ),
    ];
    sync.checked();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('watch-date-2026-12-18')), findsOneWidget);
    expect(find.textContaining('Попытка: 17 декабря в 11:40'), findsOneWidget);
    expect(
      find.textContaining('Подтверждено: 17 декабря в 11:25'),
      findsOneWidget,
    );
    expect(find.text('Ещё не проверяли'), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'В субботу проверяются суббота и понедельник; сбой чтения и повтор видны',
    (tester) async {
      tester.view.physicalSize = const Size(412, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.settings.group = '0000';
      store.settings.onboarded = true;
      final checks = _CheckStub(store, () => DateTime.utc(2026, 12, 19, 8));
      checks.failRead = true;
      final sync = _SyncStub(store, checks);
      addTearDown(store.dispose);
      addTearDown(sync.dispose);
      await tester.pumpWidget(
        StoreScope(
          store: store,
          repo: ScheduleRepo(store),
          alerts: sync,
          child: const MaterialApp(home: AlertSettingsPage()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Не удалось прочитать статус'), findsOneWidget);
      expect(checks.queried.map(ymd), ['2026-12-19', '2026-12-21']);
      await tester.tap(find.text('Проверить расписание'));
      await tester.pumpAndSettle();
      expect(checks.manualRuns, 1);
      expect(find.text('Ещё не проверяли'), findsNWidgets(2));
      expect(tester.takeException(), isNull);
    },
  );
}
