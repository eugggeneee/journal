import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _TeacherScheduleService extends ScheduleService {
  _TeacherScheduleService() : super();

  @override
  Future<FetchResult> download(DateTime date) async => FetchResult(
    FetchStatus.ok,
    page: ParsedPage(
      rows: [
        ParsedRow(
          'ИС-31',
          1,
          LessonEntry(
            subject: 'Предмет Альфа',
            room: '101',
            teacher: 'Альфа А. А.',
          ),
        ),
        ParsedRow(
          'ИС-31',
          2,
          LessonEntry(
            subject: 'Предмет Бета',
            room: '102',
            teacher: 'Бета Б. Б.',
          ),
        ),
      ],
      headerDates: {},
      hasText: true,
    ),
  );
}

class _ReloadTeacherService extends _TeacherScheduleService {
  bool fail = false;

  @override
  Future<FetchResult> download(DateTime date) async =>
      fail ? const FetchResult(FetchStatus.offline) : super.download(date);
}

class _EmptyTeacherService extends ScheduleService {
  @override
  Future<FetchResult> download(DateTime date) async =>
      const FetchResult(FetchStatus.notPublished);
}

class _DifferentWeekService extends _TeacherScheduleService {
  @override
  Future<FetchResult> download(DateTime date) async => sameDay(date, studyDay())
      ? super.download(date)
      : const FetchResult(
          FetchStatus.ok,
          page: ParsedPage(
            rows: [
              ParsedRow(
                'ИС-31',
                1,
                LessonEntry(
                  subject: 'Предмет Альфа',
                  room: '101',
                  teacher: 'Альфа А. А.',
                ),
              ),
            ],
            headerDates: {},
            hasText: true,
          ),
        );
}

class _ControlledTeacherService extends _TeacherScheduleService {
  final dates = <DateTime>[];
  final waiting = <Completer<void>>[];
  int active = 0;
  int maximumActive = 0;

  @override
  Future<FetchResult> download(DateTime date) async {
    dates.add(date);
    final request = Completer<void>();
    waiting.add(request);
    active++;
    if (active > maximumActive) maximumActive = active;
    await request.future;
    active--;
    return super.download(date);
  }
}

void main() {
  late AppStore store;
  late ScheduleRepo repo;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
    repo = ScheduleRepo(store, service: _TeacherScheduleService());
  });

  Future<void> pumpPage(
    WidgetTester tester, {
    bool settle = true,
    DateTime Function() now = journalNow,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        home: StoreScope(
          store: store,
          repo: repo,
          child: TeacherSchedulePage(now: now),
        ),
      ),
    );
    if (settle) await tester.pumpAndSettle();
  }

  testWidgets(
    'два быстрых запроса преподавателя открывают только один список',
    (tester) async {
      await pumpPage(tester);
      final picker = find.byKey(const ValueKey('teacher-picker'));
      final press = tester.widget<FilledButton>(picker).onPressed!;
      press();
      press(); // Same frame, before the modal barrier can intercept input.
      await tester.pumpAndSettle();
      expect(find.text('Чьи занятия показывать'), findsOneWidget);
      await tester.tap(find.text('Бета Б. Б.').hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Чьи занятия показывать'), findsNothing);
      expect(
        find.widgetWithText(FilledButton, 'Бета Б. Б.').hitTestable(),
        findsOneWidget,
      );
      await tester.tap(picker);
      await tester.pumpAndSettle();
      expect(find.text('Чьи занятия показывать'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('два быстрых запроса периода не оставляют второй список', (
    tester,
  ) async {
    await pumpPage(tester);
    final picker = find.ancestor(
      of: find.byIcon(Icons.calendar_today_outlined),
      matching: find.byWidgetPredicate((w) => w is FilledButton),
    );
    final press = tester.widget<FilledButton>(picker).onPressed!;
    press();
    press();
    await tester.pumpAndSettle();
    expect(
      find.text('Какие дни показывать', skipOffstage: false),
      findsOneWidget,
    );
    await tester.tap(find.text('Этот день'));
    await tester.pumpAndSettle();
    expect(
      find.text('Какие дни показывать', skipOffstage: false),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('переключение преподавателя A → B → A сохраняет пары', (
    tester,
  ) async {
    const alpha = 'Альфа А. А.';
    const beta = 'Бета Б. Б.';

    await pumpPage(tester);
    expect(find.text('Предмет Альфа'), findsAtLeastNWidgets(1));
    expect(find.text('Предмет Бета'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, alpha));
    await tester.pumpAndSettle();
    await tester.tap(find.text(beta));
    await tester.pumpAndSettle();
    expect(find.text('Предмет Бета'), findsAtLeastNWidgets(1));
    expect(find.text('Пар не найдено'), findsNothing);
    expect(find.text('Предмет Альфа'), findsNothing);

    await tester.tap(find.widgetWithText(FilledButton, beta));
    await tester.pumpAndSettle();
    await tester.tap(find.text(alpha));
    await tester.pumpAndSettle();
    expect(find.text('Предмет Альфа'), findsAtLeastNWidgets(1));
    expect(find.text('Пар не найдено'), findsNothing);
    expect(find.text('Предмет Бета'), findsNothing);
  });

  testWidgets(
    'первый экран: только сегодня, свежая дата повторно не загружается',
    (tester) async {
      final service = _ControlledTeacherService();
      repo = ScheduleRepo(store, service: service);
      await pumpPage(tester, settle: false);
      await tester.pump();
      expect(service.dates, [studyDay()]);
      expect(find.widgetWithText(FilledButton, 'Загрузка…'), findsOneWidget);
      expect(find.text('Проверяем расписание…'), findsNothing);
      service.waiting.single.complete();
      await tester.pumpAndSettle();
      expect(find.text('Предмет Альфа'), findsOneWidget);
      expect(find.text('Сегодня · ${shortDate(studyDay())}'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await pumpPage(tester);
      expect(service.dates, hasLength(1));
      expect(find.text('Предмет Альфа'), findsOneWidget);
    },
  );

  testWidgets(
    'две очереди на неделю, быстрый возврат на сегодня игнорирует запоздалые ответы',
    (tester) async {
      final service = _ControlledTeacherService();
      repo = ScheduleRepo(store, service: service);
      await pumpPage(tester, settle: false);
      service.waiting.first.complete();
      await tester.pumpAndSettle();
      Future<void> period(String value) async {
        await tester.tap(find.byTooltip('Выбрать период'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
        await tester.tap(find.text(value).last);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 450));
      }

      await period('Эта неделя');
      expect(
        service.dates,
        hasLength(3),
      ); // today is already cached, not re-requested
      expect(service.maximumActive, 2);
      expect(find.widgetWithText(FilledButton, 'Загрузка…'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Альфа А. А.'), findsNothing);
      expect(
        find.text('Предмет Альфа'),
        findsOneWidget,
      ); // cached before network
      expect(
        tester
            .widget<FilledButton>(find.byKey(const ValueKey('teacher-picker')))
            .onPressed,
        isNotNull,
      );
      service.waiting[2].complete();
      await tester.pump();
      expect(service.dates, hasLength(4));
      await period('Этот день'); // no need to wait for unfinished week
      expect(find.text('Предмет Альфа'), findsOneWidget);
      expect(find.byType(LinearProgressIndicator), findsNothing);
      service.waiting[1].complete();
      service.waiting[3].complete();
      await tester.pump();
      expect(
        service.dates,
        hasLength(4),
      ); // stale worker did not launch more dates
      expect(service.active, 0);
      expect(find.widgetWithText(FilledButton, 'Альфа А. А.'), findsOneWidget);
      expect(find.text('Загрузка…'), findsNothing);
      expect(find.text('Предмет Альфа'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('смена недели не подменяет выбранного преподавателя другим', (
    tester,
  ) async {
    repo = ScheduleRepo(store, service: _DifferentWeekService());
    await pumpPage(tester);
    await tester.tap(find.byKey(const ValueKey('teacher-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Бета Б. Б.'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Выбрать период'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Следующая неделя'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Бета Б. Б.'), findsOneWidget);
    expect(find.text('Пар не найдено'), findsOneWidget);
    expect(find.text('Предмет Альфа'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('teacher-picker')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Альфа А. А.'));
    await tester.pumpAndSettle();
    expect(find.text('Предмет Альфа'), findsWidgets);
  });

  testWidgets(
    'минская полночь переключает сегодняшний день, но не ручную неделю',
    (tester) async {
      var now = DateTime.utc(2026, 12, 21, 20, 59, 59);
      await pumpPage(tester, now: () => now);
      expect(find.text('Сегодня · 21 декабря'), findsOneWidget);
      now = DateTime.utc(2026, 12, 21, 21);
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(find.text('Сегодня · 22 декабря'), findsOneWidget);
      await tester.tap(find.byTooltip('Выбрать период'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Следующая неделя'));
      await tester.pumpAndSettle();
      final period = find.text('Следующая неделя · 28 декабря – 3 января');
      expect(period, findsOneWidget);
      now = DateTime.utc(2026, 12, 22, 21);
      await tester.pump(const Duration(days: 1));
      await tester.pumpAndSettle();
      expect(period, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Календарь преподавателя выбирает учебную неделю на момент нажатия',
    (tester) async {
      var now = DateTime.utc(2026, 12, 20, 20, 59, 50);
      await pumpPage(tester, now: () => now);
      await tester.tap(find.byTooltip('Выбрать период'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Выбрать даты…'));
      await tester.pumpAndSettle();
      Finder todayCell(DateTime day) => find.byWidgetPredicate(
        (w) => w is CalendarDayCell && sameDay(w.date, day) && w.isToday,
      );
      expect(todayCell(DateTime(2026, 12, 20)), findsOneWidget);

      // Advance the supplied school clock without rebuilding the picker first.
      // The local phone's week and the week captured on sheet arrival are not oracles.
      now = DateTime.utc(2026, 12, 20, 21, 0, 5);
      await tester.tap(find.widgetWithText(ChoiceChip, 'Эта неделя'));
      await tester.pumpAndSettle();
      expect(todayCell(DateTime(2026, 12, 21)), findsOneWidget);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(find.text('Эта неделя · 21 декабря – 27 декабря'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (label, expected) in const [
    ('Этот день', 'Сегодня · 21 декабря'),
    ('Эта неделя', 'Эта неделя · 21 декабря – 27 декабря'),
    ('Следующая неделя', 'Следующая неделя · 28 декабря – 3 января'),
  ]) {
    testWidgets(
      'меню открыто с воскресенья: $label вычисляется на момент выбора',
      (tester) async {
        var now = DateTime.utc(2026, 12, 20, 20, 59, 50);
        await pumpPage(tester, now: () => now);
        expect(find.text('Сегодня · 20 декабря'), findsOneWidget);
        await tester.tap(find.byTooltip('Выбрать период'));
        await tester.pumpAndSettle();
        now = DateTime.utc(2026, 12, 20, 21, 0, 5);
        await tester.pump(const Duration(seconds: 15));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
        expect(find.text(expected), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('пустой период не просит выбрать недоступного преподавателя', (
    tester,
  ) async {
    repo = ScheduleRepo(store, service: _EmptyTeacherService());
    await pumpPage(tester);
    expect(find.text('Расписание не опубликовано'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Преподаватели'), findsOneWidget);
    expect(find.text('Загрузка…'), findsNothing);
    expect(find.text('Выберите преподавателя'), findsNothing);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const ValueKey('teacher-picker')))
          .onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'сбой первой загрузки не выглядит как подтверждённое отсутствие занятий',
    (tester) async {
      repo = ScheduleRepo(store, service: _ReloadTeacherService()..fail = true);
      await pumpPage(tester);
      expect(find.textContaining('Не удалось подтвердить дни'), findsOneWidget);
      expect(find.text('Преподаватели не найдены'), findsNothing);
      expect(find.text('Пар не найдено'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('при ошибке обновления те же занятия остаются на экране', (
    tester,
  ) async {
    final service = _ReloadTeacherService();
    repo = ScheduleRepo(store, service: service);
    await pumpPage(tester);
    expect(find.text('Предмет Альфа'), findsWidgets);

    service.fail = true;
    await tester.tap(find.byTooltip('Обновить'));
    await tester.pumpAndSettle();
    expect(find.text('Предмет Альфа'), findsWidgets);
    expect(find.textContaining('Сохранены предыдущие данные'), findsOneWidget);
    expect(find.text('Пар не найдено'), findsNothing);
  });
}
