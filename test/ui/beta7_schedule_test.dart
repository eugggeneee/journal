import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/lesson_card.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _slots = [
  LessonSlot(
    number: 1,
    entries: [
      LessonEntry(subject: 'История', room: '101', teacher: 'А. А. Альфа'),
    ],
  ),
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(subject: 'Физика', room: '212', teacher: 'А. А. Бета'),
    ],
  ),
];

class _Repo extends ScheduleRepo {
  _Repo(super.store);
  DayStatus status = DayStatus.ok;
  bool cachedOffline = false;
  Completer<void>? wait;
  final refreshed = <DateTime>[];

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    if (force) refreshed.add(date);
    await wait?.future;
    if (status != DayStatus.ok) return DayState(status);
    return DayState(
      DayStatus.ok,
      fromCache: cachedOffline,
      note: cachedOffline ? 'Нет сети — показано сохранённое расписание' : null,
      schedule: DaySchedule(
        date: date,
        group: store.settings.group,
        slots: _slots,
        fetchedAt: date,
      ),
    );
  }
}

void main() {
  final date = DateTime(2026, 11, 18);
  late AppStore store;
  late _Repo repo;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
    const bells = BellProfile(
      slots: {
        1: BellSlot(start: 500, end: 590),
        2: BellSlot(start: 605, end: 695),
      },
    );
    for (final profile in [kBellWeek, kBellSat, kBellShort]) {
      store.setBellProfile(profile, bells);
    }
    repo = _Repo(store);
  });

  Future<void> screen(
    WidgetTester tester,
    Widget body, {
    Size size = const Size(390, 844),
    Brightness brightness = Brightness.light,
    double scale = 1,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(store: store, repo: repo, child: navigator!),
        ),
        home: Scaffold(body: body),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('ошибка, архива нет и неопубликованный день отличаются от кэша', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final (status, title) in [
        (DayStatus.dayOff, 'Выходной'),
        (DayStatus.notPublished, 'Ещё не готово'),
        (DayStatus.archiveUnavailable, 'Архив недоступен'),
        (DayStatus.noGroup, 'Выберите свою группу'),
        (DayStatus.offline, 'Не удалось загрузить'),
        (DayStatus.error, 'Не удалось загрузить'),
      ]) {
        repo.status = status;
        await screen(
          tester,
          DayView(
            key: ValueKey((status, brightness)),
            date: date,
            onJump: (_) {},
          ),
          size: const Size(320, 640),
          brightness: brightness,
          scale: 2,
        );
        expect(find.text(title), findsOneWidget);
        expect(find.byType(LessonCard), findsNothing);
        expect(tester.takeException(), isNull);
      }
      repo.status = DayStatus.ok;
      repo.cachedOffline = true;
      await screen(
        tester,
        DayView(
          key: ValueKey(('cached', brightness)),
          date: date,
          onJump: (_) {},
        ),
        brightness: brightness,
      );
      expect(find.text('Нет сети'), findsOneWidget);
      expect(find.text('История'), findsOneWidget);
      expect(find.text('Не удалось загрузить'), findsNothing);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('загрузка не выдаёт ожидание за отсутствие пар', (tester) async {
    final gate = repo.wait = Completer<void>();
    await screen(
      tester,
      DayView(date: date, onJump: (_) {}),
      brightness: Brightness.dark,
    );
    expect(find.text('Загружаем расписание дня…'), findsOneWidget);
    expect(find.text('Ещё не готово'), findsNothing);
    expect(find.byType(LessonCard), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Загружаем расписание дня…'), findsNothing);
    expect(find.byType(LessonCard), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'широкое расписание меняет детали без закрытия страницы и сохраняет пропуск',
    (tester) async {
      final controller = ScheduleController();
      await screen(
        tester,
        SchedulePage(controller: controller),
        size: const Size(1024, 800),
      );
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      final inline = find.byWidgetPredicate(
        (w) => w is LessonDetails && w.inline,
      );
      expect(inline, findsOneWidget);
      final second = find.descendant(
        of: find.byType(LessonCard),
        matching: find.text('Физика'),
      );
      await tester.tap(second.hitTestable());
      await tester.pumpAndSettle();
      expect(tester.widget<LessonDetails>(inline).slot.number, 2);
      expect(controller.selected, date);
      final cause = find.descendant(
        of: inline,
        matching: find.text('По уважительной'),
      );
      await tester.ensureVisible(cause);
      await tester.tap(cause);
      await tester.pumpAndSettle();
      expect(store.absenceFor(date, 2)?.excused, isTrue);
      final undo = find.descendant(
        of: inline,
        matching: find.text('Снять пропуск'),
      );
      await tester.ensureVisible(undo);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(store.absenceFor(date, 2), isNull);
      expect(find.byType(SchedulePage), findsOneWidget);
      expect(controller.selected, date);
      expect(inline, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'одинаковые звонки образуют сетку, а нажатие открывает действия пары',
    (tester) async {
      await screen(
        tester,
        WeekView(
          refresh: 0,
          selected: date,
          onShift: (_) {},
          onOpenDay: (_) {},
        ),
        size: const Size(1100, 800),
      );
      final history = find.text('История');
      expect(history, findsNWidgets(7));
      expect(
        tester.getTopLeft(history.first).dy,
        tester.getTopLeft(history.last).dy,
      );
      await tester.tap(history.first);
      await tester.pumpAndSettle();
      expect(find.text('Добавить отметку по предмету'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
