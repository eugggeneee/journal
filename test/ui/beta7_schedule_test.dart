import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/schedule_date_heading.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:journal/ui/kit/components/widgets.dart' show JournalGroupRow;
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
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
  bool empty = false;
  List<LessonSlot> slots = _slots;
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
        slots: empty ? const [] : slots,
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
    Widget? bottomNavigationBar,
    TransparencyMode topChromeMode = TransparencyMode.off,
    bool highContrast = false,
    bool accessibleNavigation = false,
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
            highContrast: highContrast,
            accessibleNavigation: accessibleNavigation,
          ),
          child: StoreScope(store: store, repo: repo, child: navigator!),
        ),
        home: Scaffold(
          body: CoreChromeScope(
            topMode: topChromeMode,
            bottomMode: TransparencyMode.off,
            bottomInset: 0,
            child: body,
          ),
          bottomNavigationBar: bottomNavigationBar,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('матовая шапка расписания работает только над прокруткой', (
    tester,
  ) async {
    repo.slots = [
      for (var i = 1; i <= 7; i++)
        LessonSlot(
          number: i,
          entries: [
            LessonEntry(subject: 'Предмет $i', room: '101', teacher: 'А. А.'),
          ],
        ),
    ];
    final controller = ScheduleController();
    final chrome = find.byType(MatteChrome);
    final divider = find.byType(CalendarDateDivider);
    for (final brightness in Brightness.values) {
      await screen(
        tester,
        SchedulePage(key: ValueKey(brightness), controller: controller),
        size: const Size(390, 568),
        brightness: brightness,
        topChromeMode: TransparencyMode.expressive,
      );
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      final day = find.byWidgetPredicate(
        (widget) => widget is DayView && widget.visible,
      );
      final list = find.descendant(of: day, matching: find.byType(ListView));
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)),
      );
      final pinned = tester.getRect(divider);
      expect(tester.widget<MatteChrome>(chrome).mode, TransparencyMode.off);
      expect(tester.widget<DayView>(day).topChromeInset, greaterThan(0));
      expect(tester.getTopLeft(list).dy, lessThan(pinned.bottom));
      expect(scrollable.position.maxScrollExtent, greaterThan(100));
      await tester.dragFrom(
        Offset(195, pinned.bottom + 160),
        const Offset(0, -120),
      );
      await tester.pumpAndSettle();
      expect(scrollable.position.pixels, greaterThan(0));
      expect(
        tester.widget<MatteChrome>(chrome).mode,
        TransparencyMode.expressive,
      );
      expect(tester.getRect(divider), pinned);
      expect(find.byTooltip('Ещё').hitTestable(), findsOneWidget);
      scrollable.position.jumpTo(0);
      await tester.pumpAndSettle();
      expect(tester.widget<MatteChrome>(chrome).mode, TransparencyMode.off);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('неподвижные дни и доступность не требуют прозрачности', (
    tester,
  ) async {
    final controller = ScheduleController();
    for (final (status, contrast, accessible) in [
      (DayStatus.dayOff, false, false),
      (DayStatus.ok, true, false),
      (DayStatus.ok, false, true),
    ]) {
      repo.status = status;
      await screen(
        tester,
        SchedulePage(
          key: ValueKey((status, contrast, accessible)),
          controller: controller,
        ),
        size: const Size(320, 568),
        scale: 2,
        topChromeMode: TransparencyMode.expressive,
        highContrast: contrast,
        accessibleNavigation: accessible,
      );
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      expect(
        tester.widget<MatteChrome>(find.byType(MatteChrome)).mode,
        TransparencyMode.off,
      );
      if (status == DayStatus.dayOff) {
        expect(
          tester
              .getTopLeft(find.byKey(const ValueKey('fixed-schedule-panel')))
              .dy,
          tester.getBottomLeft(find.byType(CalendarDateDivider)).dy,
        );
      } else {
        expect(tester.widget<DayView>(find.byType(DayView)).topChromeInset, 0);
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('Позднее расписание заменяет выходной на открытом экране', (
    tester,
  ) async {
    repo.status = DayStatus.notPublished;
    await screen(tester, DayView(date: date, onJump: (_) {}));
    expect(find.text('Ещё не готово'), findsOneWidget);
    final group = store.settings.group;
    final start = DateTime.utc(2026, 11, 17, 10, 30);
    store.recordPublicationCheck(group, date, start);
    await tester.pumpAndSettle();
    expect(find.text('Возможно, выходной'), findsOneWidget);
    final title = find.byKey(const ValueKey('schedule-state-title'));
    final y = tester.getTopLeft(title).dy;
    store.recordPublicationCheck(group, date, DateTime.utc(2026, 11, 17, 13));
    await tester.pumpAndSettle();
    expect(find.text('Возможно, выходной'), findsOneWidget);
    expect(find.text('Выходной'), findsNothing);
    expect(tester.getTopLeft(title).dy, y);
    store.putSchedule(
      DaySchedule(
        date: date,
        group: group,
        slots: _slots,
        fetchedAt: DateTime.utc(2026, 11, 17, 15),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Выходной'), findsNothing);
    expect(find.text('Возможно, выходной'), findsNothing);
    expect(find.text('История'), findsWidgets);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('pult-row-1')),
        matching: find.byType(JournalGroupRow),
      ),
      findsNothing,
      reason: 'Connected lessons must not introduce another painted outer row.',
    );
    expect(store.missingPublication(group, date), isNull);
  });

  testWidgets('ошибка, архива нет и неопубликованный день отличаются от кэша', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final (status, title) in [
        (DayStatus.dayOff, 'Выходной'),
        (DayStatus.notPublished, 'Ещё не готово'),
        (DayStatus.archiveUnavailable, 'Архив недоступен'),
        (DayStatus.noGroup, 'Выберите свою группу'),
        (DayStatus.offline, 'Нет интернета'),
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
        expect(find.byType(DayTimeline), findsNothing);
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

  testWidgets(
    'состояния дня занимают весь участок между лентой и навигацией, без скролла',
    (tester) async {
      const viewport = ValueKey('fixed-schedule-viewport');
      const card = ValueKey('fixed-schedule-panel');
      const nav = ValueKey('test-bottom-nav');
      final controller = ScheduleController();
      for (final (size, scale, brightness) in [
        (const Size(390, 844), 1.0, Brightness.dark),
        (const Size(320, 480), 2.0, Brightness.light),
        (const Size(480, 320), 2.0, Brightness.dark),
      ]) {
        for (final (status, action) in [
          (DayStatus.dayOff, 'Добавить пометку'),
          (DayStatus.noGroup, 'Выбрать группу'),
          (DayStatus.notPublished, 'Проверить снова'),
          (DayStatus.archiveUnavailable, 'Подробности дня'),
          (DayStatus.offline, 'Повторить'),
          (DayStatus.error, 'Повторить'),
        ]) {
          repo.status = status;
          await screen(
            tester,
            SchedulePage(key: ValueKey((status, size)), controller: controller),
            size: size,
            scale: scale,
            brightness: brightness,
            bottomNavigationBar: const SizedBox(key: nav, height: 56),
          );
          final view = find.byKey(viewport);
          final panel = find.byKey(card);
          expect(view, findsOneWidget);
          expect(panel, findsOneWidget);
          expect(
            tester.getTopLeft(panel).dy,
            tester.getBottomLeft(find.byType(CalendarDateDivider)).dy,
          );
          expect(
            tester.getBottomLeft(panel).dy,
            tester.getTopLeft(find.byKey(nav)).dy,
          );
          final fixedPosition = tester
              .state<ScrollableState>(
                find.descendant(of: view, matching: find.byType(Scrollable)),
              )
              .position;
          expect(fixedPosition.maxScrollExtent, 0);
          await tester.drag(panel, const Offset(0, -180));
          await tester.pumpAndSettle();
          expect(fixedPosition.pixels, 0);
          final expected = status == DayStatus.archiveUnavailable && scale == 1
              ? 'Старое расписание не сохранено на устройстве, а сайт его больше не публикует.'
              : action;
          final control = find.byKey(
            ValueKey(
              expected == 'Подробности дня'
                  ? 'schedule-state-details'
                  : 'schedule-state-primary',
            ),
          );
          expect(
            find.text(expected).hitTestable().evaluate().isNotEmpty ||
                control.hitTestable().evaluate().isNotEmpty,
            isTrue,
            reason: '$status at $size and text ×$scale',
          );
          expect(tester.takeException(), isNull);
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'выходной не дублирует заголовок; пометка и следующий день доступны без скролла',
    (tester) async {
      repo.status = DayStatus.dayOff;
      final nextDate = date.add(const Duration(days: 1));
      store.putSchedule(
        DaySchedule(
          date: nextDate,
          group: store.settings.group,
          slots: _slots,
          fetchedAt: date,
        ),
      );
      store.saveMark(
        DayMark(
          id: 'day-note',
          date: date,
          lesson: 0,
          label: 'Не забыть конспект',
        ),
      );
      DateTime? opened;
      await screen(
        tester,
        DayView(date: date, onJump: (d) => opened = d),
        size: const Size(320, 480),
        scale: 2,
        brightness: Brightness.dark,
      );
      expect(find.text('Выходной').hitTestable(), findsOneWidget);
      expect(find.text('Данные расписания дня'), findsNothing);
      final details = find.byKey(const ValueKey('schedule-state-details'));
      expect(details.hitTestable(), findsOneWidget);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('Не забыть конспект'), findsOneWidget);
      final later = find.descendant(
        of: find.byType(SheetScaffold),
        matching: find.textContaining('Дальше:'),
      );
      await tester.ensureVisible(later);
      await tester.tap(later);
      await tester.pumpAndSettle();
      expect(opened, nextDate);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'потянуть для обновления и листать даты можно на закреплённой карточке',
    (tester) async {
      repo.status = DayStatus.dayOff;
      final controller = ScheduleController();
      await screen(tester, SchedulePage(controller: controller));
      final before = controller.selected;
      final panel = find.byKey(const ValueKey('fixed-schedule-panel'));
      await tester.drag(panel, const Offset(0, 325));
      await tester.pumpAndSettle();
      expect(repo.refreshed, contains(before));
      await tester.drag(panel, const Offset(-290, 0));
      await tester.pumpAndSettle();
      expect(controller.selected, before.add(const Duration(days: 1)));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'дата и её геометрия совпадают у всех состояний и заполненного дня',
    (tester) async {
      final controller = ScheduleController();
      final heading = find.descendant(
        of: find.byType(ScheduleDateHeading),
        matching: find.byType(Text),
      );
      for (final (size, scale) in [
        (const Size(402, 874), 1.0),
        (const Size(320, 568), 2.0),
        (const Size(480, 320), 2.0),
        (const Size(820, 1180), 1.0),
        (const Size(1180, 820), 2.0),
      ]) {
        for (final brightness in Brightness.values) {
          Rect? baseline;
          final anchors = <String, double>{};
          TextStyle? style;
          for (final (status, empty) in [
            (DayStatus.ok, false),
            (DayStatus.ok, true),
            (DayStatus.dayOff, true),
            (DayStatus.notPublished, true),
            (DayStatus.noGroup, true),
            (DayStatus.archiveUnavailable, true),
            (DayStatus.offline, true),
            (DayStatus.error, true),
          ]) {
            repo.status = status;
            repo.empty = empty;
            await screen(
              tester,
              SchedulePage(
                key: ValueKey((status, empty, size, brightness)),
                controller: controller,
              ),
              size: size,
              scale: scale,
              brightness: brightness,
              bottomNavigationBar: const SizedBox(height: 56),
            );
            final text = tester.widget<Text>(heading);
            final rect = tester.getRect(heading);
            if (!empty) {
              baseline = rect;
              style = text.style;
            } else {
              expect(
                rect,
                baseline,
                reason: '$status at $size with ×$scale text',
              );
              expect(text.style, style);
              for (final item in ['art', 'title', 'actions']) {
                final target = find.byKey(ValueKey('schedule-state-$item'));
                if (target.evaluate().isEmpty && item != 'title') continue;
                final y = tester.getTopLeft(target).dy;
                expect(
                  y,
                  anchors.putIfAbsent(item, () => y),
                  reason: '$item • $status at $size with ×$scale text',
                );
              }
              expect(
                find.byKey(const ValueKey('fixed-schedule-panel')),
                findsOneWidget,
              );
              if (scale == 1) {
                expect(
                  find.byKey(const ValueKey('schedule-solar-fan')),
                  findsOneWidget,
                );
              }
            }
            expect(tester.takeException(), isNull);
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('декор уступает место кнопкам 48 dp на коротком экране', (
    tester,
  ) async {
    repo.status = DayStatus.dayOff;
    final controller = ScheduleController();
    store.putSchedule(
      DaySchedule(
        date: DateTime(2026, 11, 19),
        group: store.settings.group,
        slots: _slots,
        fetchedAt: date,
      ),
    );
    for (final (size, scale, showFan) in [
      (const Size(402, 874), 1.0, true),
      (const Size(320, 480), 2.0, false),
      (const Size(480, 320), 2.0, false),
    ]) {
      await screen(
        tester,
        SchedulePage(controller: controller),
        size: size,
        scale: scale,
        brightness: Brightness.dark,
        bottomNavigationBar: const SizedBox(height: 56),
      );
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('schedule-solar-fan')),
        showFan ? findsOneWidget : findsNothing,
      );
      final area = tester.getRect(
        find.byKey(const ValueKey('schedule-state-actions')),
      );
      final left = tester.getRect(
        find.byKey(const ValueKey('schedule-state-primary')),
      );
      final right = tester.getRect(
        find.byKey(const ValueKey('schedule-state-details')),
      );
      expect((left.left + right.right) / 2, closeTo(area.center.dx, .5));
      for (final key in ['schedule-state-primary', 'schedule-state-details']) {
        final button = find.byKey(ValueKey(key));
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getSize(button).width, greaterThanOrEqualTo(48));
        expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      }
      if (showFan) {
        for (final label in ['Добавить пометку', 'Подробнее']) {
          final visible = find.text(label).hitTestable();
          expect(visible, findsOneWidget);
          expect(
            tester
                .renderObject<RenderParagraph>(
                  find.descendant(of: visible, matching: find.byType(RichText)),
                )
                .didExceedMaxLines,
            isFalse,
          );
        }
      }
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox());
    controller.dispose();
  });

  testWidgets('загрузка не выдаёт ожидание за отсутствие пар', (tester) async {
    final gate = repo.wait = Completer<void>();
    await screen(
      tester,
      DayView(date: date, onJump: (_) {}),
      brightness: Brightness.dark,
    );
    expect(find.text('Загружаем расписание дня…'), findsOneWidget);
    expect(find.byType(ScheduleDateHeading), findsOneWidget);
    expect(find.byKey(const ValueKey('schedule-solar-fan')), findsOneWidget);
    expect(find.text('Ещё не готово'), findsNothing);
    expect(find.byType(DayTimeline), findsNothing);
    gate.complete();
    await tester.pumpAndSettle();
    expect(find.text('Загружаем расписание дня…'), findsNothing);
    expect(find.byKey(const ValueKey('pult-row-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('pult-row-2')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'широкое расписание открывает ту же форму пары и сохраняет пропуск',
    (tester) async {
      final controller = ScheduleController();
      await screen(
        tester,
        SchedulePage(controller: controller),
        size: const Size(1024, 800),
      );
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      final details = find.byType(LessonDetails);
      expect(details, findsNothing);
      final second = find.byKey(const ValueKey('pult-row-2'));
      final action = find.byKey(const ValueKey('pult-action-2'));
      if (action.evaluate().isEmpty) {
        await tester.tap(second);
        await tester.pumpAndSettle();
      }
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(tester.widget<LessonDetails>(details).slot.number, 2);
      expect(controller.selected, date);
      final cause = find.descendant(
        of: details,
        matching: find.text('По уважительной'),
      );
      await tester.ensureVisible(cause);
      await tester.tap(cause);
      await tester.pumpAndSettle();
      expect(store.absenceFor(date, 2)?.excused, isTrue);
      final undo = find.descendant(
        of: details,
        matching: find.text('Снять пропуск'),
      );
      await tester.ensureVisible(undo);
      await tester.tap(undo);
      await tester.pumpAndSettle();
      expect(store.absenceFor(date, 2), isNull);
      expect(details, findsNothing);
      expect(find.byType(SchedulePage), findsOneWidget);
      expect(controller.selected, date);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets(
    'лента раскрывает выбранный день; строка открывает действия пары',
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
      final history = find.byKey(ValueKey('week-lesson-${ymd(date)}-1'));
      expect(history, findsOneWidget);
      await tester.ensureVisible(history);
      await tester.tap(history);
      await tester.pumpAndSettle();
      expect(find.text('Добавить отметку по предмету'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
