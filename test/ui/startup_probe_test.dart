import 'dart:async';
import 'dart:convert';

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Probe extends ScheduleRepo {
  _Probe(super.store);
  final phases = <SchedulerPhase>[];
  int calls = 0;
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    calls++;
    return const DayState(DayStatus.dayOff);
  }

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {
    phases.add(SchedulerBinding.instance.schedulerPhase);
  }
}

class _CountedTask extends Task {
  _CountedTask(int index, DateTime day)
    : super(id: '$index', text: 'Задание $index', due: day);

  static int reads = 0;
  @override
  DateTime get due {
    reads++;
    return super.due;
  }
}

void main() {
  testWidgets('Главная не сортирует все 10 000 заданий до первого кадра', (
    t,
  ) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    store.settings
      ..onboarded = true
      ..group = '0000'
      ..autoRefresh = false;
    const count = 10000;
    final day = DateTime(2030, 1, 1);
    store.tasks.addAll(List.generate(count, (i) => _CountedTask(i, day)));
    _CountedTask.reads = 0;
    await t.pumpWidget(JournalApp(store: store, repo: _Probe(store)));
    final reads = _CountedTask.reads;
    expect(find.byType(NavigationBar), findsOneWidget);
    await t.pumpWidget(const SizedBox());
    store.dispose();
    // One date per record for counters, at most three comparisons
    // for the preview and a small allowance for visible task rows.
    expect(reads, lessThanOrEqualTo(8 * count + 100));
  });

  testWidgets('Запуск следует настройке движения сразу и не повторяется', (
    t,
  ) async {
    final ready = Completer<AppStore>();
    final disable = ValueNotifier(false);
    addTearDown(disable.dispose);
    await t.pumpWidget(
      ValueListenableBuilder(
        valueListenable: disable,
        builder: (_, value, child) => MediaQuery(
          data: MediaQueryData(disableAnimations: value),
          child: child!,
        ),
        child: JournalBootstrap(load: () => ready.future),
      ),
    );
    final icon = find.byKey(const ValueKey('startup-mark'));
    double scale() => t.widget<Transform>(icon).transform.entry(0, 0);
    expect(scale(), lessThan(1));
    await t.pump(const Duration(milliseconds: 50));
    expect(scale(), greaterThan(.88));
    disable.value = true;
    await t.pump();
    expect(scale(), 1);
    disable.value = false;
    await t.pump();
    expect(scale(), 1);
    expect(t.hasRunningAnimations, isFalse);
    await t.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Повторный запуск доступен с клавиатуры и не дублирует чтение', (
    t,
  ) async {
    final first = Completer<AppStore>();
    final second = Completer<AppStore>();
    var reads = 0;
    await t.pumpWidget(
      JournalBootstrap(load: () => ++reads == 1 ? first.future : second.future),
    );
    first.completeError(StateError('fixture'));
    await t.pumpAndSettle();
    final retry = find.bySemanticsLabel(RegExp('Повторить запуск'));
    expect(retry, findsOneWidget);
    expect(t.getSize(retry).shortestSide, greaterThanOrEqualTo(48));
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await t.sendKeyEvent(LogicalKeyboardKey.space);
    await t.pump();
    expect(reads, 2);
    expect(retry, findsNothing);
    expect(find.bySemanticsLabel('Загрузка Journal'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });

  for (final brightness in Brightness.values) {
    testWidgets('первый кадр без белой вспышки • $brightness', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      tester.binding.platformDispatcher.platformBrightnessTestValue =
          brightness;
      addTearDown(
        tester.binding.platformDispatcher.clearPlatformBrightnessTestValue,
      );
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final pending = Completer<AppStore>();
      await tester.pumpWidget(
        JournalBootstrap(load: () => pending.future, repoFor: _Probe.new),
      );
      final surface = find.byKey(const ValueKey('journal-startup-surface'));
      expect(
        tester.widget<ColoredBox>(surface).color,
        AppTheme.schemeFor('default', brightness).surface,
      );
      expect(find.byType(JournalApp), findsNothing);
      pending.complete(store);
      await tester.idle();
      await tester.pump();
      expect(find.byType(JournalApp), findsOneWidget);
      expect(surface, findsNothing);
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
      store.dispose();
      expect(tester.takeException(), isNull);
    });
  }

  for (final count in [0, 10000]) {
    testWidgets('предзагрузка после первого кадра • $count', (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final seed = await AppStore.load();
      seed.settings
        ..onboarded = true
        ..group = '0000'
        ..themeMode = 2
        ..autoRefresh = false;
      seed.tasks.addAll(
        List.generate(
          count,
          (i) => Task(id: '$i', text: 'Задание $i', due: DateTime(2030, 1, 1)),
        ),
      );
      SharedPreferences.setMockInitialValues({
        'data_v1': jsonEncode(seed.exportMap()),
        'release.checked': DateTime.now().millisecondsSinceEpoch,
      });
      seed.dispose();
      final watch = Stopwatch()..start();
      final store = await AppStore.load();
      final repo = _Probe(store);
      await tester.pumpWidget(JournalApp(store: store, repo: repo));
      watch.stop();
      // ignore: avoid_print
      print(
        'startup records=$count pump_us=${watch.elapsedMicroseconds} loads=${repo.calls} prefetch=${repo.phases}',
      );
      expect(store.tasks, hasLength(count));
      expect(
        tester.widget<MaterialApp>(find.byType(MaterialApp)).themeMode,
        ThemeMode.dark,
      );
      await tester.pumpAndSettle();
      expect(find.byType(NavigationBar), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      store.dispose();
      expect(repo.phases, [SchedulerPhase.postFrameCallbacks]);
    });
  }
}
