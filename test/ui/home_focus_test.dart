import 'dart:async';
import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/ui/schedule/lesson_card.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/home/hero_emblem.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/kit/animation/visible_clock.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _task = 'Решить пример по математике';
const _tasksTab = ValueKey<String>('home-focus-tasks');
const _scheduleTab = ValueKey<String>('home-focus-schedule');
const _tasksPane = ValueKey<String>('home-focus-tasks-content');
const _schedulePane = ValueKey<String>('home-focus-schedule-content');
const _primary = ValueKey<String>('home-primary-pane');
const _overview = ValueKey<String>('home-overview-pane');
const _lesson = LessonSlot(
  number: 1,
  entries: [
    LessonEntry(subject: 'Математика', room: '201', teacher: 'А. Бета'),
  ],
);
const _bells = BellProfile(slots: {1: BellSlot(start: 0, end: 1439)});

class _FakeRepo extends ScheduleRepo {
  _FakeRepo(super.store, this.missing);
  final DayState missing;

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    final schedule = store.cachedSchedule('0000', date);
    return schedule == null
        ? missing
        : DayState(DayStatus.ok, schedule: schedule);
  }
}

class _ControlledRepo extends ScheduleRepo {
  _ControlledRepo(super.store, this.handler);
  final Future<DayState> Function(String, DateTime, bool) handler;
  final calls = <(String, DateTime, bool)>[];

  @override
  Future<DayState> load(DateTime date, {bool force = false}) {
    final group = store.settings.group;
    calls.add((group, date, force));
    return handler(group, date, force);
  }
}

class _MissingPageService extends ScheduleService {
  final dates = <DateTime>[];

  @override
  Future<FetchResult> fetch(DateTime date, String group) async {
    dates.add(date);
    return const FetchResult(FetchStatus.notPublished);
  }
}

Future<AppStore> _fixture({bool seedSchedule = true}) async {
  SharedPreferences.setMockInitialValues({});
  final store = await AppStore.load();
  store.setGroup('0000');
  store.setAutoRefresh(false);
  final day = today();
  for (final key in [kBellWeek, kBellSat]) {
    store.setBellProfile(key, _bells);
  }
  for (var delta = -7; seedSchedule && delta <= 7; delta++) {
    final date = addDays(day, delta);
    store.putSchedule(
      DaySchedule(
        date: date,
        group: '0000',
        slots: const [_lesson],
        fetchedAt: journalNow(),
      ),
      memoryOnly: true,
    );
  }
  store.saveTask(Task(id: 'demo-task', text: _task, due: addDays(day, 1)));
  store.saveGrade(
    Grade(id: 'demo-grade', date: day, subject: 'Алгебра', value: 9),
  );
  return store;
}

Future<void> _mount(
  WidgetTester tester,
  AppStore store, {
  Size size = const Size(402, 980),
  double textScale = 1,
  Brightness brightness = Brightness.light,
  TargetPlatform platform = TargetPlatform.android,
  FakeViewPadding safePadding = FakeViewPadding.zero,
  DayState missing = const DayState(DayStatus.notPublished),
  ScheduleRepo? repo,
  ValueChanged<int>? onTab,
  ValueChanged<DateTime>? onDay,
  DateTime Function()? clockNow,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  tester.view.padding = safePadding;
  tester.view.viewPadding = safePadding;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor(
        'default',
        brightness,
      ).copyWith(platform: platform),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
          disableAnimations: true,
        ),
        child: StoreScope(
          store: store,
          repo: repo ?? _FakeRepo(store, missing),
          child: navigator!,
        ),
      ),
      home: Scaffold(
        body: HomePage(
          onTab: onTab ?? (_) {},
          onDay: onDay ?? (_) {},
          clockNow: clockNow,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final pane = find.byKey(_overview).evaluate().isEmpty
        ? _primary
        : _overview;
    final scroller = find
        .descendant(of: find.byKey(pane), matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(target, 220, scrollable: scroller);
  }
  if (target.hitTestable().evaluate().isEmpty) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }
}

void _cache(
  AppStore store,
  DateTime date,
  List<LessonSlot> slots, {
  String group = '0000',
}) {
  store.putSchedule(
    DaySchedule(
      date: date,
      group: group,
      slots: slots,
      fetchedAt: journalNow(),
    ),
    memoryOnly: true,
  );
}

Future<void> _selectSchedule(WidgetTester tester) async {
  final tab = find.byKey(_scheduleTab);
  await _reveal(tester, tab);
  await tester.tap(tab);
  await tester.pumpAndSettle();
  expect(find.byKey(_schedulePane), findsOneWidget);
}

void main() {
  for (final (platform, size, insets) in const [
    (TargetPlatform.iOS, Size(402, 874), FakeViewPadding(top: 59, bottom: 34)),
    (TargetPlatform.android, Size(412, 915), FakeViewPadding(top: 26)),
    (TargetPlatform.iOS, Size(874, 402), FakeViewPadding(left: 59, right: 59)),
    (TargetPlatform.android, Size(915, 412), FakeViewPadding(top: 24)),
  ]) {
    testWidgets('pull from screen edge on ${platform.name}, $size', (
      tester,
    ) async {
      final store = await _fixture(seedSchedule: false);
      addTearDown(store.dispose);
      final request = Completer<DayState>();
      const state = DayState(DayStatus.notPublished);
      final repo = _ControlledRepo(
        store,
        (_, _, force) => force ? request.future : Future.value(state),
      );
      await _mount(
        tester,
        store,
        repo: repo,
        platform: platform,
        size: size,
        safePadding: insets,
      );

      final pane = find.byKey(_primary);
      final bounds = tester.getRect(pane);
      final gesture = await tester.startGesture(
        Offset(bounds.center.dx, bounds.top + insets.top + 100),
      );
      final spinner = find.descendant(
        of: pane,
        matching: find.byType(RefreshProgressIndicator),
      );
      final reveal = find
          .ancestor(of: spinner, matching: find.byType(SizeTransition))
          .first;
      var sawEdge = false;
      for (var i = 0; i < 36; i++) {
        await gesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
        if (spinner.evaluate().isEmpty) continue;
        final clip = tester.getRect(reveal);
        final circle = tester.getRect(spinner);
        // Inspect the actual animated clip, not just constructor parameters.
        expect(clip.top, bounds.top);
        expect(circle.center.dx, closeTo(bounds.center.dx, .01));
        if (circle.top < bounds.top && circle.bottom > bounds.top)
          sawEdge = true;
      }
      expect(
        sawEdge,
        isTrue,
        reason: 'Spinner must emerge from the screen edge',
      );
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(repo.calls.where((call) => call.$3), hasLength(1));
      expect(
        tester.getRect(spinner).top,
        closeTo(bounds.top + insets.top + 40, .1),
      );
      request.complete(state);
      await tester.pumpAndSettle();
      expect(spinner, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'статус на завтра сохраняет исходную поверхность и доступное действие: ${brightness.name}',
      (tester) async {
        final store = await _fixture(seedSchedule: false);
        addTearDown(store.dispose);
        _cache(store, studyDay(), const [_lesson]);
        await _mount(
          tester,
          store,
          size: const Size(320, 740),
          textScale: 2,
          brightness: brightness,
        );
        await _selectSchedule(tester);
        final panel = find.byKey(const ValueKey('home-schedule-empty'));
        final card = tester.widget<SegmentCard>(panel);
        final scheme = Theme.of(tester.element(panel)).colorScheme;
        expect(card.color, journalGroupRow(scheme));
        expect(
          card.borderRadius,
          BorderRadius.circular(JournalLayout.tileRadius),
        );
        expect(card.onTap, isNull);
        final eyebrow = find.descendant(
          of: panel,
          matching: find.text('Завтра · ${shortDate(addDays(studyDay(), 1))}'),
        );
        final heading = find.descendant(
          of: panel,
          matching: find.text('Ещё не готово'),
        );
        final action = find.descendant(
          of: panel,
          matching: find.byWidgetPredicate((w) => w is TextButton),
        );
        expect(
          tester.getRect(heading).top,
          greaterThan(tester.getRect(eyebrow).bottom),
        );
        await _reveal(tester, action);
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final theme in Brightness.values) {
    for (final reason in <RestReason?>[
      null,
      RestReason.deadline,
      RestReason.possible,
      RestReason.sunday,
    ]) {
      testWidgets(
        'выходной: точный статус и иллюстрация вместо числа, $reason, $theme',
        (tester) async {
          final store = await _fixture(seedSchedule: false);
          addTearDown(store.dispose);
          await _mount(
            tester,
            store,
            size: const Size(320, 740),
            textScale: 2,
            brightness: theme,
            missing: DayState(DayStatus.dayOff, reason: reason),
          );
          final reading = find.byKey(const ValueKey('home-rest-reading'));
          final emblem = find.descendant(
            of: reading,
            matching: find.byType(HomeHeroEmblem),
          );
          expect(emblem, findsOneWidget);
          expect(
            tester.widget<HomeHeroEmblem>(emblem).kind,
            reason == null
                ? HomeHeroEmblemKind.confirmedRest
                : HomeHeroEmblemKind.possibleRest,
          );
          expect(
            find.descendant(of: reading, matching: find.text('0')),
            findsNothing,
          );
          expect(
            find.bySemanticsLabel(RegExp(r'(^|\s)0 пар(\s|$)')),
            findsNothing,
          );
          expect(
            find.text('Занятий сегодня нет.'),
            reason == null ? findsOneWidget : findsNothing,
          );
          expect(
            find.text(reason == null ? 'Выходной' : 'Возможно, выходной'),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel('Занятий сегодня нет.'),
            reason == null ? findsOneWidget : findsNothing,
          );
          final fold = find.byTooltip('Свернуть карточку');
          await _reveal(tester, fold);
          await tester.tap(fold);
          await tester.pumpAndSettle();
          expect(find.byTooltip('Развернуть карточку'), findsOneWidget);
          expect(tester.takeException(), isNull);
        },
      );
    }
  }

  for (final (theme, folded) in [
    (Brightness.light, false),
    (Brightness.dark, true),
  ]) {
    testWidgets(
      'кнопка пометки выходного: 48 dp, контраст, добавление, замена и отмена · $theme',
      (tester) async {
        final store = await _fixture(seedSchedule: false);
        addTearDown(store.dispose);
        store.setDayCardFolded(folded);
        await _mount(
          tester,
          store,
          size: const Size(320, 740),
          textScale: 2,
          brightness: theme,
          missing: const DayState(DayStatus.dayOff),
        );
        final action = find.byKey(const ValueKey('home-rest-note-action'));
        Future<void> tap(Finder item) async {
          await tester.ensureVisible(item);
          await tester.pumpAndSettle();
          await tester.tap(item);
          await tester.pumpAndSettle();
        }

        final tile = tester.widget<GroupTile>(action);
        final grade = find.byKey(const ValueKey('home-quick-grade'));
        final label = find.descendant(
          of: action,
          matching: find.text('Пометка'),
        );
        expect(tile.index, 1);
        expect(tile.count, 2);
        expect(grade, findsOneWidget);
        expect(find.byKey(const ValueKey('home-quick-absence')), findsNothing);
        expect(
          find.descendant(
            of: action,
            matching: find.byIcon(Icons.edit_outlined),
          ),
          findsOneWidget,
        );
        expect(label, findsOneWidget);
        final bg = tile.color.computeLuminance();
        final fg = tester.widget<Text>(label).style!.color!.computeLuminance();
        expect(
          fg > bg ? (fg + .05) / (bg + .05) : (bg + .05) / (fg + .05),
          greaterThanOrEqualTo(4.5),
        );
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        await tap(action);
        await tap(find.text('ОКР').last);
        expect(store.markFor(studyDay(), 0)?.label, 'ОКР');
        expect(
          find.descendant(of: action, matching: find.text('Пометка')),
          findsOneWidget,
        );
        await tap(action);
        await tap(find.text('Зачёт').last);
        expect(store.markFor(studyDay(), 0)?.label, 'Зачёт');
        await tap(find.text('Отменить').last);
        expect(store.markFor(studyDay(), 0)?.label, 'ОКР');
        expect(store.settings.dayCardFolded, folded);
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final theme in Brightness.values) {
    testWidgets(
      'группа действий выходного единообразна и не перекрывает метрики · $theme',
      (tester) async {
        final store = await _fixture(seedSchedule: false);
        addTearDown(store.dispose);
        await _mount(
          tester,
          store,
          size: const Size(402, 874),
          brightness: theme,
          missing: const DayState(DayStatus.dayOff),
        );
        final grade = find.byKey(const ValueKey('home-quick-grade'));
        final note = find.byKey(const ValueKey('home-rest-note-action'));
        final group = tester
            .getRect(grade)
            .expandToInclude(tester.getRect(note));
        final first = tester.getRect(
          find.byKey(const ValueKey('metric-tile-0')),
        );
        final last = tester.getRect(
          find.byKey(const ValueKey('metric-tile-2')),
        );
        expect(group.left, closeTo(first.left, .01));
        expect(group.right, closeTo(last.right, .01));
        expect(group.top, greaterThanOrEqualTo(first.bottom + 8));
        expect(
          tester.getRect(note).left - tester.getRect(grade).right,
          closeTo(JournalLayout.groupGap, .01),
        );
        for (final (action, text) in [(grade, 'Отметка'), (note, 'Пометка')]) {
          final icon = find.descendant(of: action, matching: find.byType(Icon));
          final label = find.descendant(of: action, matching: find.text(text));
          expect(icon, findsOneWidget);
          expect(label, findsOneWidget);
          expect(
            tester.getRect(icon).bottom,
            lessThan(tester.getRect(label).top),
          );
          expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
          expect(tester.getSize(action).width, greaterThanOrEqualTo(48));
          expect(
            tester.getRect(action).contains(tester.getCenter(label)),
            isTrue,
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (status, title) in <(DayStatus?, String)>[
    (null, 'Загружаем расписание'),
    (DayStatus.offline, 'Нет интернета'),
    (DayStatus.error, 'Не удалось загрузить'),
    (DayStatus.archiveUnavailable, 'Архив недоступен'),
    (DayStatus.noGroup, 'Расписание не найдено'),
    (DayStatus.notPublished, 'Расписание пока отсутствует'),
  ]) {
    testWidgets(
      'статус сохраняет смысл, действия и реальное сворачивание: $title',
      (tester) async {
        final store = await _fixture(seedSchedule: false);
        addTearDown(store.dispose);
        final waiting = Completer<DayState>();
        final repo = _ControlledRepo(
          store,
          (_, d, _) => status == null && sameDay(d, studyDay())
              ? waiting.future
              : Future.value(DayState(status ?? DayStatus.notPublished)),
        );
        await _mount(
          tester,
          store,
          repo: repo,
          size: const Size(320, 740),
          textScale: 2,
        );
        // Sunday without a publication is a separate rest-day hero.
        // Exercise the unconfirmed weekday card on every day of the week.
        if (status == DayStatus.notPublished) {
          final home =
              tester.state(find.byType(HomePage)) as VisibleClock<HomePage>;
          home.onVisibleClock(DateTime.utc(2026, 12, 22, 8), resumed: true);
          await tester.pumpAndSettle();
        }
        final statusCard = find.byKey(const ValueKey('home-today-status'));
        final fold = find.byKey(const ValueKey('home-status-fold'));
        final expanded = tester.getSize(statusCard).height;
        // At 320dp / 200% this uses the timed-day compact density but an
        // accessible vertical reflow, not the tiny three-cell label fallback.
        final strip = find.byType(DayMetrics);
        void expectReadableMetrics() {
          for (final (i, label) in [
            'Средний балл',
            'Пропуски',
            'Задания',
          ].indexed) {
            final tile = find.byKey(ValueKey('metric-tile-$i'));
            final text = find.descendant(of: tile, matching: find.text(label));
            expect(text, findsOneWidget);
            expect(tester.getSize(tile).width, closeTo(288, .01));
            expect(
              find.descendant(of: tile, matching: find.byType(FittedBox)),
              findsNothing,
            );
            expect(
              find.descendant(of: tile, matching: find.byType(Text)),
              findsNWidgets(3),
            );
            final style = tester.widget<Text>(text).style!;
            final context = tester.element(text);
            expect(
              style.fontSize,
              Theme.of(context).textTheme.labelMedium!.fontSize,
            );
            final scaler = MediaQuery.textScalerOf(context);
            expect(
              scaler.scale(style.fontSize!),
              closeTo(style.fontSize! * 2, .01),
            );
          }
        }

        expect(tester.widget<DayMetrics>(strip).compact, isTrue);
        expectReadableMetrics();
        await _reveal(tester, fold);
        await tester.tap(fold);
        await tester.pumpAndSettle();
        expect(store.settings.dayCardFolded, isTrue);
        expect(
          find.descendant(of: statusCard, matching: find.text(title)),
          findsOneWidget,
        );
        expect(tester.getSize(statusCard).height, lessThan(expanded));
        expect(tester.widget<DayMetrics>(strip).compact, isFalse);
        expectReadableMetrics();
        if (status == DayStatus.offline || status == DayStatus.error) {
          expect(
            find.descendant(of: statusCard, matching: find.text('Повторить')),
            findsOneWidget,
          );
        }
        await _reveal(tester, fold);
        await tester.tap(fold);
        await tester.pumpAndSettle();
        expect(store.settings.dayCardFolded, isFalse);
        if (!waiting.isCompleted)
          waiting.complete(const DayState(DayStatus.notPublished));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }

  for (final (width, scale, theme) in [
    (402.0, 1.0, Brightness.light),
    (320.0, 2.0, Brightness.dark),
  ]) {
    testWidgets(
      'единый большой герой: фазы дня, звонки и возрастание текста $width',
      (tester) async {
        final store = await _fixture(seedSchedule: false);
        addTearDown(store.dispose);
        const timed = BellProfile(
          slots: {
            1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
            2: BellSlot(start: 610, end: 710),
          },
        );
        const lessons = [
          LessonSlot(
            number: 1,
            entries: [
              LessonEntry(
                subject: 'Бухгалтерский учёт',
                room: '401',
                teacher: 'А. Тестова',
              ),
            ],
          ),
          LessonSlot(
            number: 2,
            entries: [
              LessonEntry(
                subject: 'Экономика',
                room: '215',
                teacher: 'В. Иванов',
              ),
            ],
          ),
        ];
        for (final (minute, profile, heading, readout) in [
          (480, timed, 'Первая пара', null),
          (525, timed, 'Идёт сейчас', null),
          (550, timed, 'Перерыв внутри пары', null),
          (605, timed, 'Перерыв 10 мин', null),
          (720, timed, 'Пары закончились', '11:50'),
          (720, const BellProfile(slots: {}), 'Без времени звонков', '2'),
          (
            720,
            const BellProfile(slots: {1: BellSlot(start: 500, end: 600)}),
            'Без времени звонков',
            '2',
          ),
        ]) {
          await tester.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeFor('default', theme),
              builder: (ctx, child) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: child!,
              ),
              home: Scaffold(
                body: Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(
                    width: width,
                    child: SingleChildScrollView(
                      child: DayCard(
                        viewportHeight: 874,
                        now: DateTime(2026, 12, 22, 0, minute),
                        slots: lessons,
                        profile: profile,
                        store: store,
                        header: (_, _) => const Text('Вторник, 22 декабря'),
                        onOpenDay: () {},
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(find.text(heading), findsOneWidget);
          final metric = find.byKey(const ValueKey('home-summary-reading'));
          expect(metric, readout == null ? findsNothing : findsOneWidget);
          if (heading == 'Пары закончились') {
            expect(find.text('Итог дня · 2 пары'), findsOneWidget);
            expect(find.textContaining('Последний звонок'), findsOneWidget);
            expect(find.textContaining('Начало в 08:20'), findsOneWidget);
            expect(find.text('Ход дня'), findsNothing);
          } else {
            expect(find.text('Последний звонок'), findsNothing);
          }
          if (readout != null) {
            final emblem = find.descendant(
              of: metric,
              matching: find.byType(HomeHeroEmblem),
            );
            expect(emblem, findsOneWidget);
            expect(
              tester.widget<HomeHeroEmblem>(emblem).kind,
              heading == 'Пары закончились'
                  ? HomeHeroEmblemKind.finished
                  : HomeHeroEmblemKind.noBells,
            );
            if (heading == 'Пары закончились') {
              expect(
                find.descendant(
                  of: metric,
                  matching: find.textContaining(readout),
                ),
                findsOneWidget,
              );
            } else {
              expect(
                find.descendant(
                  of: metric,
                  matching: find.textContaining('2 пары'),
                ),
                findsOneWidget,
              );
              expect(find.byType(DayBar), findsNothing);
            }
            expect(
              find.byKey(const ValueKey('home-timer-clock')),
              findsNothing,
            );
          } else {
            expect(
              find.byKey(const ValueKey('home-timer-clock')),
              findsOneWidget,
            );
          }
          expect(tester.takeException(), isNull);
        }
      },
    );
  }

  for (final (label, state, publishedEmpty, message) in const [
    (
      'нет публикации',
      DayState(DayStatus.notPublished),
      false,
      'Расписание не опубликовано',
    ),
    (
      'предположительный выходной',
      DayState(DayStatus.dayOff, reason: RestReason.possible),
      false,
      'Возможно, выходной',
    ),
    (
      'воскресенье без подтверждения',
      DayState(DayStatus.dayOff, reason: RestReason.sunday),
      false,
      'Нет подтверждённого расписания',
    ),
    ('выходной подтверждён', DayState(DayStatus.dayOff), false, 'Выходной'),
    (
      'пустая публикация',
      DayState(DayStatus.notPublished),
      true,
      'Занятий нет',
    ),
    (
      'группа не найдена',
      DayState(DayStatus.noGroup),
      false,
      'Расписание не найдено',
    ),
    ('офлайн', DayState(DayStatus.offline), false, 'Нет интернета'),
    (
      'ошибка источника',
      DayState(DayStatus.error, note: 'Сайт не подтвердил дату расписания'),
      false,
      'Сайт не подтвердил дату расписания',
    ),
    (
      'архив',
      DayState(DayStatus.archiveUnavailable),
      false,
      'Архив недоступен',
    ),
  ]) {
    testWidgets(
      'завтра: $label, одна карточка, без подстановки соседних дней',
      (tester) async {
        final store = await _fixture(seedSchedule: false);
        addTearDown(store.dispose);
        final day = studyDay(), tomorrow = addDays(day, 1);
        if (publishedEmpty) _cache(store, tomorrow, const []);
        _cache(store, day, const [_lesson]);
        _cache(store, addDays(day, 2), const [_lesson]);
        _cache(store, tomorrow, const [_lesson], group: '4321');
        final opened = <DateTime>[];
        await _mount(
          tester,
          store,
          size: const Size(320, 740),
          textScale: 2,
          missing: state,
          onDay: opened.add,
        );
        await _selectSchedule(tester);
        final empty = find.byKey(const ValueKey('home-schedule-empty'));
        expect(empty, findsOneWidget);
        expect(
          find.descendant(of: empty, matching: find.text(message)),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: empty,
            matching: find.text('Завтра · ${shortDate(tomorrow)}'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(
            of: find.byKey(_schedulePane),
            matching: find.byType(LessonCard),
          ),
          findsNothing,
        );
        expect(
          find.byKey(const ValueKey('home-schedule-open-day')),
          findsNothing,
        );
        expect(opened, isEmpty);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'завтрашние пары и действия открывают правильную дату на 320dp / 200%',
    (tester) async {
      final store = await _fixture(seedSchedule: false);
      addTearDown(store.dispose);
      final day = studyDay(), tomorrow = addDays(day, 1);
      const second = LessonSlot(
        number: 3,
        entries: [
          LessonEntry(subject: 'История', room: '301', teacher: 'А. Вера'),
        ],
      );
      _cache(store, day, const [
        LessonSlot(
          number: 6,
          entries: [
            LessonEntry(subject: 'Только сегодня', room: '', teacher: ''),
          ],
        ),
      ]);
      _cache(store, tomorrow, const [second, _lesson]);
      _cache(store, addDays(day, 2), const [
        LessonSlot(
          number: 7,
          entries: [
            LessonEntry(subject: 'Только послезавтра', room: '', teacher: ''),
          ],
        ),
      ]);
      final opened = <DateTime>[];
      await _mount(
        tester,
        store,
        size: const Size(320, 740),
        textScale: 2,
        onDay: opened.add,
      );
      await _selectSchedule(tester);
      final pane = find.byKey(_schedulePane);
      final cards = tester
          .widgetList<LessonCard>(
            find.descendant(of: pane, matching: find.byType(LessonCard)),
          )
          .toList();
      expect(cards.map((c) => c.slot.number), [1, 3]);
      expect(
        cards.every((c) => c.date == tomorrow && c.minute == null && !c.next),
        isTrue,
      );
      expect(
        find.descendant(of: pane, matching: find.text('Только сегодня')),
        findsNothing,
      );
      expect(
        find.descendant(of: pane, matching: find.text('Только послезавтра')),
        findsNothing,
      );
      final three = find.byKey(const ValueKey('home-schedule-lesson-3'));
      final target = find.descendant(of: three, matching: find.text('История'));
      await _reveal(tester, target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      final detail = tester.widget<LessonDetails>(find.byType(LessonDetails));
      expect(detail.slot.number, 3);
      expect(detail.date, tomorrow);
      tester.state<NavigatorState>(find.byType(Navigator).first).pop();
      await tester.pumpAndSettle();
      final open = find.byKey(const ValueKey('home-schedule-open-day'));
      await _reveal(tester, open);
      await tester.tap(open);
      await tester.pumpAndSettle();
      expect(opened, [tomorrow]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('незавершённая загрузка, смена группы и поздний ответ', (
    tester,
  ) async {
    final store = await _fixture(seedSchedule: false);
    addTearDown(store.dispose);
    final day = studyDay(), target = addDays(day, 1);
    final old = Completer<DayState>();
    final fresh = DaySchedule(
      date: target,
      group: '4321',
      slots: const [_lesson],
      fetchedAt: journalNow(),
    );
    final repo = _ControlledRepo(store, (group, date, force) async {
      if (date != target) return const DayState(DayStatus.noGroup);
      if (group == '0000') return old.future;
      return DayState(DayStatus.ok, schedule: fresh);
    });
    await _mount(tester, store, repo: repo);
    await _selectSchedule(tester);
    final empty = find.byKey(const ValueKey('home-schedule-empty'));
    expect(
      find.descendant(
        of: empty,
        matching: find.text('Загружаем расписание дня…'),
      ),
      findsOneWidget,
    );
    expect(repo.calls, [('0000', day, false), ('0000', target, false)]);
    store.setGroup('4321');
    await tester.pumpAndSettle();
    old.complete(const DayState(DayStatus.offline));
    await tester.pumpAndSettle();
    final only = tester.widget<LessonCard>(
      find.descendant(
        of: find.byKey(_schedulePane),
        matching: find.byType(LessonCard),
      ),
    );
    expect(only.date, target);
    expect(
      find.descendant(
        of: find.byKey(_schedulePane),
        matching: find.text('Нет интернета'),
      ),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'повтор загрузки и предупреждение о сохранённой копии на завтра',
    (tester) async {
      final store = await _fixture(seedSchedule: false);
      addTearDown(store.dispose);
      final day = studyDay(), target = addDays(day, 1);
      final saved = DaySchedule(
        date: target,
        group: '0000',
        slots: const [_lesson],
        fetchedAt: journalNow(),
      );
      final repo = _ControlledRepo(store, (group, date, force) async {
        if (date == target && force) {
          return DayState(
            DayStatus.ok,
            schedule: saved,
            fromCache: true,
            note: 'Нет сети — показано сохранённое расписание',
          );
        }
        return const DayState(DayStatus.offline);
      });
      await _mount(tester, store, repo: repo);
      await _selectSchedule(tester);
      final retry = find.descendant(
        of: find.byKey(_schedulePane),
        matching: find.text('Повторить'),
      );
      await _reveal(tester, retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(repo.calls.last, ('0000', target, true));
      expect(
        find.descendant(
          of: find.byKey(_schedulePane),
          matching: find.text('Нет сети — показано сохранённое расписание'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('home-schedule-day')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'после полуночи Минска завтра переходит на следующий календарный день',
    (tester) async {
      final store = await _fixture(seedSchedule: false);
      addTearDown(store.dispose);
      final day = DateTime(2026, 12, 29),
          tomorrow = addDays(day, 1),
          following = addDays(day, 2);
      var instant = minskInstant(
        day,
        1439,
      ).add(const Duration(seconds: 59, milliseconds: 950));
      var samples = 0;
      final repo = _ControlledRepo(
        store,
        (group, date, force) async => DayState(
          DayStatus.ok,
          schedule: DaySchedule(
            date: date,
            group: group,
            slots: const [_lesson],
            fetchedAt: instant,
          ),
        ),
      );
      await _mount(
        tester,
        store,
        repo: repo,
        clockNow: () {
          samples++;
          return instant;
        },
      );
      await _selectSchedule(tester);
      final home =
          tester.state(find.byType(HomePage)) as VisibleClock<HomePage>;
      expect(home.visibleClockActive, isTrue);
      final cards = find.descendant(
        of: find.byKey(_schedulePane),
        matching: find.byType(LessonCard),
      );
      expect(tester.widget<LessonCard>(cards).date, tomorrow);
      expect(repo.calls.last, ('0000', tomorrow, false));

      // The visible timer must read the same advancing clock as the fixture;
      // injecting one callback alone can be overwritten by the next real poll.
      final beforeMidnight = samples;
      instant = minskInstant(tomorrow, 0);
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pumpAndSettle();
      expect(samples, greaterThan(beforeMidnight));
      expect(tester.widget<LessonCard>(cards).date, following);
      expect(repo.calls.last, ('0000', following, false));

      // A subsequent ordinary poll must retain the new calendar day.
      final afterMidnight = samples;
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(samples, greaterThan(afterMidnight));
      expect(tester.widget<LessonCard>(cards).date, following);
      expect(repo.calls.last, ('0000', following, false));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'реальный репозиторий: подтверждённая 404 до 13:30 и после границы публикации',
    (tester) async {
      final store = await _fixture(seedSchedule: false);
      addTearDown(store.dispose);
      store.setAutoRefresh(true);
      final day = DateTime(2026, 12, 22), target = addDays(day, 1);
      var instant = minskInstant(day, 10 * 60 + 50);
      final service = _MissingPageService();
      final repo = ScheduleRepo(store, service: service, clock: () => instant);
      await _mount(tester, store, repo: repo);
      final home =
          tester.state(find.byType(HomePage)) as VisibleClock<HomePage>;
      home.onVisibleClock(instant, resumed: false);
      await tester.pumpAndSettle();
      await _selectSchedule(tester);
      final empty = find.byKey(const ValueKey('home-schedule-empty'));
      Finder inEmpty(String text) =>
          find.descendant(of: empty, matching: find.text(text));
      expect(service.dates.last, target);
      expect(inEmpty('Ещё не готово'), findsOneWidget);
      expect(inEmpty('Выходной'), findsNothing);
      instant = minskInstant(day, 16 * 60);
      final retry = inEmpty('Проверить снова');
      await _reveal(tester, retry);
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(service.dates.last, target);
      expect(inEmpty('Возможно, выходной'), findsOneWidget);
      expect(inEmpty('Выходной'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final brightness in Brightness.values) {
    testWidgets('recent home grades use the grades palette · $brightness', (
      tester,
    ) async {
      final store = await _fixture();
      addTearDown(store.dispose);
      store.deleteGrade('demo-grade');
      final day = today();
      const marks = [2, 5, 10];
      for (final (index, value) in marks.indexed) {
        store.saveGrade(
          Grade(
            id: 'palette-$value',
            date: addDays(day, -index),
            subject: 'Алгебра',
            value: value,
          ),
        );
      }
      await _mount(tester, store, brightness: brightness);
      await _reveal(tester, find.text('Последние отметки'));
      final fills = <Color>{};
      for (final value in marks) {
        final finder = find.byKey(ValueKey('home-recent-color-palette-$value'));
        expect(finder, findsOneWidget);
        final actual = tester.widget<Ink>(finder).decoration! as BoxDecoration;
        final expected = gradeTone(tester.element(finder), value);
        expect(actual.color, expected.bg);
        final number = tester.widget<Text>(
          find.descendant(of: finder, matching: find.text('$value')),
        );
        expect(number.style?.color, expected.fg);
        fills.add(actual.color!);
      }
      expect(fills, hasLength(marks.length));
    });
  }

  testWidgets(
    'focus swaps only overview: hero and task/day actions stay real',
    (tester) async {
      final store = await _fixture();
      addTearDown(store.dispose);
      final dates = <DateTime>[];
      final tabs = <int>[];
      await _mount(tester, store, onDay: dates.add, onTab: tabs.add);
      final hero = find.byType(DayCard);
      final heroElement = tester.element(hero);
      final heroSize = tester.getSize(hero);

      await _reveal(tester, find.byKey(_tasksTab));
      expect(find.byKey(_tasksPane), findsOneWidget);
      expect(find.byKey(_schedulePane), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('home-tasks-group')),
          matching: find.text(_task),
        ),
        findsOneWidget,
      );
      expect(find.text('Эта неделя'), findsNothing);

      await tester.tap(find.byKey(_scheduleTab));
      await tester.pumpAndSettle();
      expect(find.byKey(_schedulePane), findsOneWidget);
      expect(find.byKey(_tasksPane), findsNothing);
      expect(find.text(_task), findsNothing);
      expect(find.byKey(const ValueKey('home-schedule-day')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-week-group')), findsNothing);
      expect(
        find.descendant(
          of: find.byKey(_schedulePane),
          matching: find.byType(LessonCard),
        ),
        findsOneWidget,
      );
      expect(tester.element(hero), same(heroElement));
      expect(tester.getSize(hero), heroSize);

      final openDay = find.byKey(const ValueKey('home-schedule-open-day'));
      await _reveal(tester, openDay);
      await tester.tap(openDay);
      await tester.pumpAndSettle();
      expect(dates, [addDays(studyDay(), 1)]);
      expect(tabs, isEmpty);

      await _reveal(tester, find.byKey(_tasksTab));
      await tester.tap(find.byKey(_tasksTab));
      await tester.pumpAndSettle();
      final taskRow = find.byKey(const ValueKey('home-task-demo-task'));
      await _reveal(tester, taskRow);
      await tester.tap(taskRow);
      await tester.pumpAndSettle();
      expect(find.text(_task), findsWidgets);
      expect(
        tester.state<NavigatorState>(find.byType(Navigator).first).canPop(),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('switching a scrolled overview keeps the selector anchored', (
    tester,
  ) async {
    final store = await _fixture();
    addTearDown(store.dispose);
    final day = today();
    for (var i = 0; i < 2; i++) {
      store.saveTask(
        Task(
          id: 'long-task-$i',
          text:
              'Учебное задание $i: решить задачи по новой теме, проверить ответы и оформить результат',
          due: addDays(day, 1 + i),
        ),
      );
      store.saveGrade(
        Grade(
          id: 'extra-grade-$i',
          date: addDays(day, -1 - i),
          subject: 'Информатика',
          value: 8,
        ),
      );
    }
    await _mount(tester, store, size: const Size(402, 874));
    final tasks = find.byKey(_tasksTab);
    final schedule = find.byKey(_scheduleTab);
    await _reveal(tester, tasks);
    await Scrollable.ensureVisible(tester.element(tasks), alignment: .29);
    await tester.pumpAndSettle();
    final scroller = find
        .descendant(of: find.byKey(_primary), matching: find.byType(Scrollable))
        .first;
    final position = tester.state<ScrollableState>(scroller).position;
    final beforeScroll = position.pixels;
    final beforeTop = tester.getTopLeft(tasks).dy;
    expect(beforeScroll, greaterThan(0));
    expect(schedule.hitTestable(), findsOneWidget);

    await tester.tap(schedule);
    await tester.pumpAndSettle();
    expect(find.byKey(_schedulePane), findsOneWidget);
    expect(position.pixels, closeTo(beforeScroll, .01));
    expect(tester.getTopLeft(tasks).dy, closeTo(beforeTop, .01));
    expect(tester.takeException(), isNull);
  });

  testWidgets('hidden panes disappear; previous focus survives a fallback', (
    tester,
  ) async {
    final store = await _fixture();
    addTearDown(store.dispose);
    await _mount(tester, store);
    final tasks = find.byKey(_tasksTab);
    final schedule = find.byKey(_scheduleTab);
    await _reveal(tester, schedule);
    await tester.tap(schedule);
    await tester.pumpAndSettle();
    expect(find.byKey(_schedulePane), findsOneWidget);

    store.setHomeLayout(kHomeBlocks, kHomeScheduleBlocks.toList());
    await tester.pumpAndSettle();
    expect(tasks, findsNothing);
    expect(schedule, findsNothing);
    expect(find.byKey(_tasksPane), findsOneWidget);
    expect(find.byKey(_schedulePane), findsNothing);
    expect(find.text('Эта неделя'), findsNothing);

    store.setHomeLayout(kHomeBlocks, []);
    await tester.pumpAndSettle();
    await _reveal(tester, schedule);
    expect(find.byKey(_schedulePane), findsOneWidget);
    expect(find.byKey(_tasksPane), findsNothing);

    store.setHomeLayout(kHomeBlocks, kHomeBlocks);
    await tester.pumpAndSettle();
    expect(tasks, findsNothing);
    expect(schedule, findsNothing);
    expect(find.byKey(_tasksPane), findsNothing);
    expect(find.byKey(_schedulePane), findsNothing);
    expect(find.byType(DayCard), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final (size, scale, brightness) in const [
    (Size(320, 540), 2.0, Brightness.dark),
    (Size(960, 600), 1.0, Brightness.light),
  ]) {
    testWidgets('focus labels and hit areas fit $size ×$scale', (tester) async {
      final store = await _fixture();
      addTearDown(store.dispose);
      await _mount(
        tester,
        store,
        size: size,
        textScale: scale,
        brightness: brightness,
      );
      final tasks = find.byKey(_tasksTab);
      final schedule = find.byKey(_scheduleTab);
      await _reveal(tester, tasks);
      final semantics = tester.ensureSemantics();
      try {
        await tester.pump();
        expect(tester.getSize(tasks).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(schedule).height, greaterThanOrEqualTo(48));
        final pane = find.byKey(_overview).evaluate().isEmpty
            ? _primary
            : _overview;
        final paneBounds = tester.getRect(find.byKey(pane));
        final tasksBounds = tester.getRect(tasks);
        final scheduleBounds = tester.getRect(schedule);
        final groupBounds = tasksBounds.expandToInclude(scheduleBounds);
        expect(
          groupBounds.left,
          closeTo(paneBounds.left + JournalLayout.inset, .01),
          reason: 'No outer track or inset on the left',
        );
        expect(
          groupBounds.right,
          closeTo(paneBounds.right - JournalLayout.inset, .01),
          reason: 'No outer track or inset on the right',
        );
        final gap = size.width < 600
            ? scheduleBounds.top - tasksBounds.bottom
            : scheduleBounds.left - tasksBounds.right;
        expect(gap, closeTo(JournalLayout.groupGap, .01));

        void expectOption(Finder option, String label, {required bool active}) {
          expect(
            find.descendant(of: option, matching: find.byType(Icon)),
            findsOneWidget,
          );
          expect(
            find.ancestor(
              of: option,
              matching: find.byWidgetPredicate(
                (widget) => widget is ExpressiveSwitch,
              ),
            ),
            findsOneWidget,
          );
          final textFinder = find.descendant(
            of: option,
            matching: find.text(label),
          );
          expect(textFinder, findsOneWidget);
          final data = tester.getSemantics(option).getSemanticsData();
          expect(data.flagsCollection.isEnabled, Tristate.isTrue);
          expect(data.hasAction(SemanticsAction.tap), isTrue);
          final theme = Theme.of(tester.element(option));
          final colors = theme.colorScheme;
          final decorated =
              tester
                      .widget<Container>(
                        find
                            .descendant(
                              of: option,
                              matching: find.byWidgetPredicate(
                                (widget) =>
                                    widget is Container &&
                                    widget.decoration is BoxDecoration,
                              ),
                            )
                            .first,
                      )
                      .decoration!
                  as BoxDecoration;
          expect(
            decorated.color,
            active ? navigationTone(colors).bg : colors.surfaceContainer,
          );
          expect(decorated.border, isNull);
          final style = DefaultTextStyle.of(tester.element(textFinder)).style;
          expect(style.fontSize, theme.textTheme.labelLarge?.fontSize);
          expect(
            style.color,
            active ? navigationTone(colors).fg : colors.onSurfaceVariant,
          );
        }

        expectOption(tasks, 'Задания', active: true);
        expectOption(schedule, 'Расписание', active: false);
        expect(
          tester
              .getSemantics(tasks)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(
          tester.getSemantics(tasks).getSemanticsData().label,
          contains('Задания'),
        );
        expect(
          tester.getSemantics(schedule).getSemanticsData().label,
          contains('Расписание'),
        );
        if (size.width > 600) {
          Tristate focus() => tester
              .getSemantics(schedule)
              .getSemanticsData()
              .flagsCollection
              .isFocused;
          for (var i = 0; i < 24 && focus() != Tristate.isTrue; i++) {
            await tester.sendKeyEvent(LogicalKeyboardKey.tab);
            await tester.pump();
          }
          expect(focus(), Tristate.isTrue);
          await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        } else {
          await tester.tap(schedule);
        }
        await tester.pumpAndSettle();
        expect(
          tester
              .getSemantics(schedule)
              .getSemanticsData()
              .flagsCollection
              .isSelected,
          Tristate.isTrue,
        );
        expect(find.byKey(_schedulePane), findsOneWidget);
        expect(find.byKey(_tasksPane), findsNothing);
        expectOption(tasks, 'Задания', active: false);
        expectOption(schedule, 'Расписание', active: true);
        expect(tester.takeException(), isNull);
      } finally {
        semantics.dispose();
      }
    });
  }
}
