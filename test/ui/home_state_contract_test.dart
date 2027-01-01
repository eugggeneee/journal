import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/day_rules.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/home/hero_emblem.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/kit/animation/visible_clock.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _day = DateTime(
  2026,
  12,
  22,
); // Always a published weekday, not a Sunday.
const _group = '6312';
const _bells = BellProfile(
  slots: {
    1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
    2: BellSlot(start: 610, end: 710),
  },
);
const _lessons = [
  LessonSlot(
    number: 1,
    entries: [
      LessonEntry(subject: 'История', room: '401', teacher: 'А. Тестова'),
    ],
  ),
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(subject: 'Экономика', room: '215', teacher: 'Б. Иванов'),
    ],
  ),
];
const _capture = ValueKey('home-state-contract-capture');
const _grade = ValueKey('home-quick-grade');
const _note = ValueKey('home-rest-note-action');
const _absence = ValueKey('home-quick-absence');

class _GroupService extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async =>
      (groups: [_group, '6333'], offline: false);
}

class _Repo extends ScheduleRepo {
  _Repo(super.store, this.response) : super(service: _GroupService());
  final Future<DayState> Function(String, DateTime, bool) response;
  final calls = <(String, DateTime, bool)>[];

  @override
  Future<DayState> load(DateTime date, {bool force = false}) {
    final group = store.settings.group;
    calls.add((group, date, force));
    return response(group, date, force);
  }
}

DayState _published(String group, DateTime date, List<LessonSlot> slots) =>
    DayState(
      DayStatus.ok,
      schedule: DaySchedule(
        date: date,
        group: group,
        slots: slots,
        fetchedAt: journalNow(),
      ),
    );

Future<AppStore> _fixture({String group = _group, bool shell = false}) async {
  SharedPreferences.setMockInitialValues({
    if (shell) 'release.checked': journalNow().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = group
    ..autoRefresh = false
    ..followThemeIcon = false
    ..haptics = false;
  for (final id in [kBellWeek, kBellSat]) {
    store.setBellProfile(id, _bells);
  }
  final todayLocal = today();
  for (final (id, value, kind) in [
    ('current-1', 6, ''),
    ('current-2', 10, ''),
    ('okr', 6, Grade.okrKind),
  ]) {
    store.saveGrade(
      Grade(
        id: id,
        subject: 'Алгебра',
        value: value,
        date: todayLocal,
        kind: kind,
      ),
    );
  }
  store.saveAbsence(
    Absence(
      id: 'unexcused',
      date: todayLocal,
      lesson: 1,
      subject: 'Алгебра',
      hours: 2,
    ),
  );
  store.saveAbsence(
    Absence(
      id: 'excused',
      date: todayLocal,
      lesson: 2,
      subject: 'Алгебра',
      hours: 2,
      excused: true,
    ),
  );
  store.saveTask(Task(id: 'open', text: 'Читать', due: addDays(todayLocal, 1)));
  store.saveTask(Task(id: 'done', text: 'Готово', due: todayLocal, done: true));
  return store;
}

Future<void> _mount(
  WidgetTester t,
  AppStore store,
  _Repo repo, {
  Size size = const Size(402, 874),
  double scale = 1,
  Brightness theme = Brightness.light,
  int minute = 400,
  bool highContrast = false,
  bool manualClock = false,
  DateTime Function()? clockNow,
  void Function(int)? onTab,
  bool realShell = false,
  double topInset = 59,
  double bottomInset = 34,
}) async {
  final initialNow = minskInstant(_day, minute);
  // A deliberately inactive clock does not repaint on the async load. Its
  // explicit initial event below must cross a day boundary, like the original
  // manual fixture, but without depending on the runner's wall-clock date.
  final seededNow = manualClock
      ? minskInstant(addDays(_day, -1), minute)
      : initialNow;
  t.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..padding = FakeViewPadding(top: topInset, bottom: bottomInset)
    ..viewPadding = FakeViewPadding(top: topInset, bottom: bottomInset);
  addTearDown(t.view.reset);
  await t.pumpWidget(
    RepaintBoundary(
      key: _capture,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.themeFor(
          'default',
          theme,
        ).copyWith(platform: TargetPlatform.iOS),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
            highContrast: highContrast,
          ),
          child: StoreScope(store: store, repo: repo, child: navigator!),
        ),
        home: realShell
            ? const Shell()
            : Scaffold(
                body: CoreChromeScope(
                  topMode: TransparencyMode.expressive,
                  bottomMode: TransparencyMode.soft,
                  bottomInset: 96,
                  child: TickerMode(
                    enabled: !manualClock,
                    child: HomePage(
                      onTab: onTab ?? (_) {},
                      onDay: (_) {},
                      // The visible clock keeps polling even in reduced
                      // motion. A one-shot onVisibleClock below cannot freeze
                      // its time source across a fold or a wall-clock minute.
                      clockNow: clockNow ?? () => seededNow,
                    ),
                  ),
                ),
              ),
      ),
    ),
  );
  // Control the real HomePage clock, not a mock replacement of the hero.
  final home = t.state(find.byType(HomePage)) as VisibleClock<HomePage>;
  home.onVisibleClock(initialNow, resumed: true);
  await t.pumpAndSettle();
}

/// Optional visual evidence from the exact layout under test. These are
/// Flutter HomePage renders, not native-system screenshots (the test shell
/// reserves OS safe insets but has no operating-system icons or navigation).
Future<void> _captureFrame(WidgetTester t, String label) async {
  final path = Platform.environment['JOURNAL_HOME_MATRIX_CAPTURE'];
  if (path == null) return;
  if (Platform.environment['JOURNAL_ARTWORK_HOME_MATRIX'] == '1' &&
      t.view.physicalSize.width < 400) {
    return; // still tested at 320dp / 200%; separate gallery uses 402dp.
  }
  final pane = find.byKey(const ValueKey('home-primary-pane'));
  final scroll = t
      .widget<CustomScrollView>(
        find
            .descendant(of: pane, matching: find.byType(CustomScrollView))
            .first,
      )
      .controller!;
  scroll.jumpTo(0);
  await t.pumpAndSettle();
  await t.runAsync(() async {
    final picture = await t
        .renderObject<RenderRepaintBoundary>(find.byKey(_capture))
        .toImage(pixelRatio: 1);
    try {
      final bytes = (await picture.toByteData(format: ui.ImageByteFormat.png))!;
      Directory(path).createSync(recursive: true);
      File('$path/$label.png').writeAsBytesSync(bytes.buffer.asUint8List());
    } finally {
      picture.dispose();
    }
  });
}

Future<void> _stop(WidgetTester t, AppStore store) async {
  await t.pumpWidget(const SizedBox.shrink());
  await t.pumpAndSettle();
  await store.flushData();
  store.dispose();
}

Future<void> _tap(WidgetTester t, Finder target) async {
  if (target.hitTestable().evaluate().isEmpty) {
    await Scrollable.ensureVisible(t.element(target), alignment: .5);
  }
  await t.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
  expect(t.getSize(target).height, greaterThanOrEqualTo(48));
  expect(t.getSize(target).width, greaterThanOrEqualTo(48));
  if (t.widget(target) is IconButton) {
    final actual = t.getRect(target);
    // The asymmetric outer hit region is part of the button: a tap a
    // single dp inside its left edge must really toggle the card.
    await t.tapAt(Offset(actual.left + 1, actual.center.dy));
  } else {
    await t.tap(target);
  }
  await t.pumpAndSettle();
}

Finder _tile(int i) => find.byKey(ValueKey('metric-tile-$i'));

// Tooltip's painted Material is smaller than the surrounding real input
// padding. Test the actual native button, not its 40dp visual glyph plate.
Finder _fold(bool folded) => find.byWidgetPredicate(
  (w) =>
      w is IconButton &&
      w.tooltip == (folded ? 'Развернуть карточку' : 'Свернуть карточку'),
);

void _wholeWords(WidgetTester t, Finder text) {
  expect(text, findsOneWidget);
  final content = t.widget<Text>(text).data!;
  final paragraph = t.renderObject<RenderParagraph>(text);
  for (final word in RegExp(r'[^\s]+').allMatches(content)) {
    final boxes = paragraph.getBoxesForSelection(
      TextSelection(baseOffset: word.start, extentOffset: word.end),
    );
    expect(boxes, isNotEmpty, reason: 'Missing word: ${word.group(0)}');
    expect(
      boxes.map((b) => b.top.round()).toSet(),
      hasLength(1),
      reason: 'Broken word at accessibility scale: ${word.group(0)}',
    );
  }
}

void _metrics(WidgetTester t, {required bool folded, required bool dense}) {
  final surface = find.byType(HeroSurface);
  final metrics = find.byType(DayMetrics);
  expect(metrics, findsOneWidget);
  expect(t.widget<DayMetrics>(metrics).compact, dense);
  final scale = MediaQuery.textScalerOf(t.element(metrics)).scale(1);
  // Do not ask the production rowHeight() for the expected height: an
  // accidental change to the chosen 86dp contract must fail this test.
  final height = dense
      ? (32 * scale).clamp(52.0, 76.0)
      : (86 * scale).clamp(86.0, 172.0);
  final bounds = t.getRect(surface);
  final adaptive = scale == 2 && bounds.width == 320;
  for (var i = 0; i < 3; i++) {
    final tile = _tile(i);
    expect(tile, findsOneWidget);
    expect(
      find.descendant(of: surface, matching: tile),
      folded ? findsNothing : findsOneWidget,
    );
    final rect = t.getRect(tile);
    expect(rect.width, greaterThanOrEqualTo(48));
    if (adaptive) {
      expect(rect.width, closeTo(bounds.width - 32, .01));
      expect(rect.height, greaterThan(110));
      expect(
        find.descendant(of: tile, matching: find.byType(FittedBox)),
        findsNothing,
      );
      if (i > 0) {
        expect(rect.top - t.getRect(_tile(i - 1)).bottom, closeTo(4, .01));
      }
    } else {
      expect(rect.height, closeTo(height, .01));
      if (i > 0) {
        expect(rect.left - t.getRect(_tile(i - 1)).right, closeTo(4, .01));
      }
    }
    final ornament = find.descendant(
      of: tile,
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is HomeMetricDetail,
      ),
    );
    expect(ornament, dense ? findsNothing : findsOneWidget);
    final label = ['Средний балл', 'Пропуски', 'Задания'][i];
    final footer = ['3 отметки', 'из 10 ч', 'завтра 1'][i];
    final value = ['≈ 7,00', '2 ч', '1'][i];
    expect(
      find.descendant(
        of: tile,
        matching: find.byWidgetPredicate(
          (w) =>
              w is Semantics && w.properties.label == '$label, $value, $footer',
        ),
      ),
      findsOneWidget,
    );
    if (!dense || adaptive) {
      expect(
        find.descendant(of: tile, matching: find.text(label)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: tile, matching: find.text(footer)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: tile, matching: find.text(value)),
      findsOneWidget,
    );
    if (adaptive) {
      final theme = Theme.of(t.element(tile)).textTheme;
      for (final (content, baseSize) in [
        (label, theme.labelMedium!.fontSize!),
        (value, theme.headlineSmall!.fontSize!),
        (footer, theme.bodySmall!.fontSize!),
      ]) {
        final finder = find.descendant(of: tile, matching: find.text(content));
        _wholeWords(t, finder);
        final paragraph = t.renderObject<RenderParagraph>(finder);
        expect(
          paragraph.textScaler.scale(baseSize),
          closeTo(baseSize * 2, .01),
        );
        expect(t.widget<Text>(finder).style!.fontSize, baseSize);
        expect(t.getRect(tile).contains(t.getRect(finder).center), isTrue);
      }
    }
  }
  final row = t.getRect(_tile(0)).expandToInclude(t.getRect(_tile(2)));
  expect(row.left, closeTo(bounds.left + 16, .01));
  expect(row.right, closeTo(bounds.right - 16, .01));
  if (folded) {
    expect(row.top - bounds.bottom, closeTo(12, .01));
  } else {
    expect(bounds.bottom, greaterThanOrEqualTo(row.bottom));
  }
}

void main() {
  final artworkMatrix =
      Platform.environment['JOURNAL_ARTWORK_HOME_MATRIX'] == '1';
  final variations = artworkMatrix
      ? List.generate(JournalArtwork.variants, (i) => i)
      : const [0];
  setUp(() => JournalArtwork.debugVariantOverride = 0);
  tearDown(() => JournalArtwork.debugVariantOverride = null);
  setUpAll(() async {
    for (final (name, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(name)..addFont(rootBundle.load(path))).load();
    }
  });

  // Exercise every absence-of-schedule reason, not just the two reported
  // screenshots. Success with an empty confirmed publication must be rest;
  // mismatched group/date and duplicate slots must not become fake lessons.
  for (final (name, state, emblem, heading) in const [
    ('loading', null, HomeHeroEmblemKind.loading, 'Загружаем расписание'),
    (
      'waiting',
      DayState(DayStatus.notPublished),
      HomeHeroEmblemKind.waiting,
      'Расписание пока отсутствует',
    ),
    (
      'no-group',
      DayState(DayStatus.noGroup),
      HomeHeroEmblemKind.group,
      'Расписание не найдено',
    ),
    (
      'offline',
      DayState(DayStatus.offline),
      HomeHeroEmblemKind.offline,
      'Нет интернета',
    ),
    (
      'error',
      DayState(DayStatus.error),
      HomeHeroEmblemKind.error,
      'Не удалось загрузить',
    ),
    (
      'archive',
      DayState(DayStatus.archiveUnavailable),
      HomeHeroEmblemKind.archive,
      'Архив недоступен',
    ),
    (
      'confirmed-rest',
      DayState(DayStatus.dayOff),
      HomeHeroEmblemKind.confirmedRest,
      'Выходной',
    ),
    (
      'published-empty',
      DayState(DayStatus.ok),
      HomeHeroEmblemKind.confirmedRest,
      'Выходной',
    ),
    (
      'possible-rest',
      DayState(DayStatus.dayOff, reason: RestReason.possible),
      HomeHeroEmblemKind.possibleRest,
      'Возможно, выходной',
    ),
    (
      'deadline-rest',
      DayState(DayStatus.dayOff, reason: RestReason.deadline),
      HomeHeroEmblemKind.possibleRest,
      'Возможно, выходной',
    ),
    (
      'saturday-rest',
      DayState(DayStatus.dayOff, reason: RestReason.saturdayNoLessons),
      HomeHeroEmblemKind.possibleRest,
      'Возможно, выходной',
    ),
    (
      'sunday-rest',
      DayState(DayStatus.dayOff, reason: RestReason.sunday),
      HomeHeroEmblemKind.possibleRest,
      'Возможно, выходной',
    ),
    (
      'wrong-group',
      DayState(DayStatus.ok),
      HomeHeroEmblemKind.error,
      'Не удалось загрузить',
    ),
    (
      'wrong-date',
      DayState(DayStatus.ok),
      HomeHeroEmblemKind.error,
      'Не удалось загрузить',
    ),
    (
      'duplicate-slots',
      DayState(DayStatus.ok),
      HomeHeroEmblemKind.error,
      'Не удалось загрузить',
    ),
  ]) {
    for (final (size, scale, theme) in [
      (const Size(402, 874), 1.0, Brightness.dark),
      (const Size(402, 874), 1.0, Brightness.light),
      (const Size(320, 740), 2.0, Brightness.dark),
      (const Size(320, 740), 2.0, Brightness.light),
    ]) {
      for (final variant in variations) {
        testWidgets('единый герой: $name, $size, $scale, $theme, арт=$variant', (
          t,
        ) async {
          JournalArtwork.debugVariantOverride = variant;
          final store = await _fixture();
          final pending = Completer<DayState>();
          final tabs = <int>[];
          final repo = _Repo(store, (group, date, force) {
            return switch (name) {
              'loading' => pending.future,
              'published-empty' => Future.value(_published(group, date, [])),
              'wrong-group' => Future.value(_published('6333', date, _lessons)),
              'wrong-date' => Future.value(
                _published(group, addDays(date, 1), _lessons),
              ),
              'duplicate-slots' => Future.value(
                _published(group, date, [_lessons.first, _lessons.first]),
              ),
              _ => Future.value(state!),
            };
          });
          await _mount(
            t,
            store,
            repo,
            size: size,
            scale: scale,
            theme: theme,
            onTab: tabs.add,
          );
          final surface = find.byType(HeroSurface);
          final headerDate = find.byKey(const ValueKey('home-header-date'));
          expect(t.widget<Text>(headerDate).data, longDate(_day));
          expect(surface, findsOneWidget);
          expect(t.getRect(surface).topLeft, Offset.zero);
          expect(t.getSize(surface).width, size.width);
          expect(find.byType(MatteChrome), findsNothing);
          expect(find.byType(BackdropFilter), findsNothing);
          expect(
            find.descendant(of: surface, matching: find.text(heading)),
            findsOneWidget,
          );
          if (scale == 2) {
            _wholeWords(
              t,
              find.descendant(of: surface, matching: find.text(heading)),
            );
            for (final caption in [
              'Расписание на сегодня',
              'Сохранённое расписание',
            ]) {
              final finder = find.descendant(
                of: surface,
                matching: find.text(caption),
              );
              if (finder.evaluate().isNotEmpty) _wholeWords(t, finder);
            }
          }
          final art = find.descendant(
            of: surface,
            matching: find.byType(HomeHeroEmblem),
          );
          expect(art, findsOneWidget);
          expect(t.widget<HomeHeroEmblem>(art).kind, emblem);
          if (scale == 1) {
            // The approved unconfirmed-day focal sign is no longer a miniature.
            expect(t.getSize(art).height, greaterThanOrEqualTo(120));
            final date = find.byKey(const ValueKey('home-header-date'));
            expect(
              t.renderObject<RenderParagraph>(date).didExceedMaxLines,
              isFalse,
            );
            expect(
              t
                  .renderObject<RenderParagraph>(date)
                  .getBoxesForSelection(
                    TextSelection(
                      baseOffset: 0,
                      extentOffset: longDate(_day).length,
                    ),
                  ),
              hasLength(1),
              reason: 'Date fits the real font in the normal-width header',
            );
          }
          expect(find.byType(DayBar), findsNothing);
          expect(find.byKey(const ValueKey('home-timer-clock')), findsNothing);
          expect(find.text('0 пар'), findsNothing);
          final pairedActions =
              name == 'no-group' ||
              emblem == HomeHeroEmblemKind.confirmedRest ||
              emblem == HomeHeroEmblemKind.possibleRest;
          expect(
            find.byKey(_grade),
            pairedActions ? findsOneWidget : findsNothing,
          );
          expect(
            find.byKey(_note),
            pairedActions ? findsOneWidget : findsNothing,
          );
          expect(find.byTooltip('Добавить отметку'), findsNothing);
          expect(find.byKey(_absence), findsNothing);
          _metrics(t, folded: false, dense: scale > 1);
          final originalHeight = t.getSize(surface).height;
          expect(
            find.byKey(const ValueKey('home-hero-artwork')),
            variant == 0 ? findsNothing : findsOneWidget,
          );
          final prefix = artworkMatrix ? 'art-${variant + 1}-' : '';
          final label =
              '$prefix$name-${theme.name}-${size.width.toInt()}x${size.height.toInt()}-${scale.toInt()}x';
          await _captureFrame(t, '$label-expanded');

          // Same status, no hidden duplicate card or progress on collapse.
          await _tap(t, _fold(false));
          expect(store.settings.dayCardFolded, isTrue);
          expect(
            find.descendant(of: surface, matching: find.text(heading)),
            findsOneWidget,
          );
          expect(art, findsNothing);
          if (scale == 2) {
            _wholeWords(
              t,
              find.descendant(of: surface, matching: find.text(heading)),
            );
          }
          expect(t.getSize(surface).height, lessThan(originalHeight));
          expect(find.byType(DayBar), findsNothing);
          expect(
            find.byKey(_grade),
            pairedActions ? findsOneWidget : findsNothing,
          );
          expect(
            find.byKey(_note),
            pairedActions ? findsOneWidget : findsNothing,
          );
          expect(find.byTooltip('Добавить отметку'), findsNothing);
          _metrics(t, folded: true, dense: false);
          expect(
            find.byKey(const ValueKey('home-hero-artwork')),
            variant == 0 ? findsNothing : findsOneWidget,
          );
          await _captureFrame(t, '$label-folded');

          if (scale == 1 && theme == Brightness.dark) {
            // Check real tab dispatch on the same live metrics, rather than a
            // visual clone or frozen fixture.
            await _tap(t, _tile(0));
            await _tap(t, _tile(1));
            expect(tabs, [2, 3]);
            if (name == 'no-group') {
              await _tap(t, find.byKey(_grade));
              expect(find.text('Новая отметка'), findsOneWidget);
              t.state<NavigatorState>(find.byType(Navigator).first).pop();
              await t.pumpAndSettle();
            }
          }
          final pollWhileFolded =
              name == 'wrong-date' || name == 'duplicate-slots';
          final requestCount = repo.calls.length;
          if (pollWhileFolded) {
            final home =
                t.state(find.byType(HomePage)) as VisibleClock<HomePage>;
            expect(home.visibleClockActive, isTrue);
            // Cross the real poll's five-second ceiling. An invalid reply
            // must not become a different day's hero during a fold cycle.
            await t.pump(const Duration(seconds: 6));
            await t.pumpAndSettle();
          }
          await _tap(t, _fold(true));
          expect(store.settings.dayCardFolded, isFalse);
          _metrics(t, folded: false, dense: scale > 1);
          expect(t.getSize(surface).height, closeTo(originalHeight, .01));
          expect(t.widget<Text>(headerDate).data, longDate(_day));
          if (pollWhileFolded) {
            expect(repo.calls, hasLength(requestCount));
            expect(repo.calls.last, (_group, _day, false));
          }
          if (!pending.isCompleted)
            pending.complete(const DayState(DayStatus.notPublished));
          await t.pumpAndSettle();
          expect(t.takeException(), isNull);
          await _stop(t, store);
        });
      }
    }
  }

  for (final theme in Brightness.values) {
    testWidgets(
      '320×568/200%: реальная нижняя панель, отсчёт и доступные метрики · $theme',
      (t) async {
        final store = await _fixture(shell: true);
        store.settings
          ..transparency = 1
          ..transparencyBottomNav = true;
        final repo = _Repo(
          store,
          (group, date, _) async => _published(group, date, _lessons),
        );
        await _mount(
          t,
          store,
          repo,
          size: const Size(320, 568),
          scale: 2,
          theme: theme,
          minute: 520,
          realShell: true,
          topInset: 20,
          bottomInset: 0,
        );
        final bar = find.byType(NavigationBar);
        final chrome = find
            .ancestor(of: bar, matching: find.byType(MatteChrome))
            .first;
        final navTop = t.getTopLeft(chrome).dy;
        expect(navTop, lessThan(568));
        final timer = find.byKey(const ValueKey('home-timer-clock'));
        final rail = find.byKey(const ValueKey('home-timeline-track'));
        expect(timer, findsOneWidget);
        expect(rail, findsOneWidget);
        expect(t.getRect(timer).bottom, lessThan(navTop));
        expect(t.getRect(rail).bottom, lessThan(navTop));
        expect(t.getRect(_tile(2)).bottom, greaterThan(navTop));

        Future<void> goHome() async {
          final home = find.descendant(of: bar, matching: find.text('Главная'));
          await t.tap(home);
          await t.pumpAndSettle();
          expect(find.byType(HomePage), findsOneWidget);
        }

        for (final (i, label, destination) in [
          (0, 'Средний балл', GradesPage),
          (1, 'Пропуски', AbsencesPage),
          (2, 'Задания', TasksPage),
        ]) {
          final tile = _tile(i);
          await Scrollable.ensureVisible(t.element(tile), alignment: .5);
          await t.pumpAndSettle();
          final rect = t.getRect(tile);
          expect(rect.top, greaterThanOrEqualTo(20));
          expect(rect.bottom, lessThan(navTop));
          expect(tile.hitTestable(), findsOneWidget);
          expect(
            find.descendant(of: tile, matching: find.byType(FittedBox)),
            findsNothing,
          );
          expect(
            find.descendant(of: tile, matching: find.byType(Text)),
            findsNWidgets(3),
          );
          _wholeWords(t, find.descendant(of: tile, matching: find.text(label)));
          await t.tap(tile);
          await t.pumpAndSettle();
          expect(find.byType(destination), findsOneWidget);
          if (destination == TasksPage) {
            t.state<NavigatorState>(find.byType(Navigator).first).pop();
            await t.pumpAndSettle();
          } else {
            await goHome();
          }
        }
        expect(t.takeException(), isNull);
        await _stop(t, store);
      },
    );
  }

  testWidgets(
    'пустая группа: настоящий выбор группы без одиночной кнопки отметки',
    (t) async {
      final store = await _fixture(group: '');
      final repo = _Repo(
        store,
        (_, _, _) async => const DayState(DayStatus.noGroup),
      );
      final tabs = <int>[];
      await _mount(t, store, repo, onTab: tabs.add);
      final emblem = find.byType(HomeHeroEmblem);
      expect(
        t.widget<HomeHeroEmblem>(emblem).kind,
        HomeHeroEmblemKind.chooseGroup,
      );
      expect(find.text('Выберите группу'), findsOneWidget);
      expect(find.byKey(_grade), findsNothing);
      expect(find.byTooltip('Добавить отметку'), findsNothing);
      expect(find.byKey(_note), findsNothing);
      expect(find.byKey(_absence), findsNothing);
      await _tap(t, _fold(false));
      final choose = find.text('Выбрать группу');
      // Tap the native action's semantic hit target, not the tiny glyph/text.
      final button = find
          .ancestor(
            of: choose,
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          )
          .first;
      await _tap(t, button);
      expect(find.byType(GroupSheet), findsOneWidget);
      t.state<NavigatorState>(find.byType(Navigator).first).pop();
      await t.pumpAndSettle();
      expect(find.byKey(_grade), findsNothing);
      await _tap(t, _tile(0));
      expect(tabs, [2]);
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  for (final folded in [false, true]) {
    testWidgets('реальная повторная загрузка при offline, folded=$folded', (
      t,
    ) async {
      final store = await _fixture();
      store.setDayCardFolded(folded);
      final repo = _Repo(
        store,
        (group, date, force) async => force
            ? _published(group, date, _lessons)
            : const DayState(DayStatus.offline),
      );
      final fakeNow = minskInstant(_day, 400);
      var samples = 0;
      await _mount(
        t,
        store,
        repo,
        clockNow: () {
          samples++;
          return fakeNow;
        },
      );
      final home = t.state(find.byType(HomePage)) as VisibleClock<HomePage>;
      expect(home.visibleClockActive, isTrue);
      final samplesBefore = samples;
      // Keep the fixture date fixed while exercising the real clock poll.
      await t.pump(const Duration(seconds: 6));
      expect(samples, greaterThan(samplesBefore));
      final retry = find
          .ancestor(
            of: find.text('Повторить'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          )
          .first;
      await _tap(t, retry);
      expect(repo.calls.last, (_group, _day, true));
      expect(find.byType(DayBar), findsOneWidget);
      expect(find.text('Нет интернета'), findsNothing);
      expect(store.settings.dayCardFolded, folded);
      expect(t.takeException(), isNull);
      await _stop(t, store);
    });
  }

  testWidgets(
    'активные часы перечитывают расписание при наступлении полуночи Минска',
    (t) async {
      final store = await _fixture();
      final nextDay = addDays(_day, 1);
      var now = minskInstant(_day, 1439);
      var samples = 0;
      final repo = _Repo(
        store,
        (group, date, force) async => _published(group, date, _lessons),
      );
      await _mount(
        t,
        store,
        repo,
        minute: 1439,
        clockNow: () {
          samples++;
          return now;
        },
      );
      final home = t.state(find.byType(HomePage)) as VisibleClock<HomePage>;
      final date = find.byKey(const ValueKey('home-header-date'));
      expect(home.visibleClockActive, isTrue);
      expect(t.widget<Text>(date).data, longDate(_day));
      expect(find.text('Пары закончились'), findsOneWidget);
      final previousRequests = repo.calls.length;
      final previousSamples = samples;
      now = minskInstant(nextDay, 0);
      await t.pump(const Duration(seconds: 6));
      await t.pumpAndSettle();
      expect(samples, greaterThan(previousSamples));
      expect(t.widget<Text>(date).data, longDate(nextDay));
      expect(repo.calls.skip(previousRequests), [(_group, nextDay, false)]);
      expect(find.text('Пары закончились'), findsNothing);
      final timer = find.byKey(const ValueKey('home-timer-clock'));
      expect(t.widget<Text>(timer).data, '8:20');
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  testWidgets(
    'только достоверные звонки порождают ход дня и реальные действия',
    (t) async {
      final store = await _fixture();
      final repo = _Repo(
        store,
        (group, date, force) async => _published(group, date, _lessons),
      );
      await _mount(t, store, repo, manualClock: true);
      final clock = find.byKey(const ValueKey('home-timer-clock'));
      final home = t.state(find.byType(HomePage)) as VisibleClock<HomePage>;
      expect(home.visibleClockActive, isFalse);
      expect(repo.calls, [
        (_group, addDays(_day, -1), false),
        (_group, _day, false),
      ]);
      final timerSlot = find.byKey(const ValueKey('home-timer-visual-offset'));
      expect(t.widget<Text>(clock).data, '1:40');
      expect(t.widget<Text>(clock).style!.fontSize, 134);
      final timerArea = t.getRect(timerSlot);
      final heroArea = t.getRect(find.byType(HeroSurface));
      home.onVisibleClock(minskInstant(_day, 460), resumed: false);
      await t.pumpAndSettle();
      expect(t.widget<Text>(clock).data, '40');
      expect(t.widget<Text>(clock).style!.fontSize, 134);
      expect(t.getRect(timerSlot), timerArea);
      expect(t.getRect(find.byType(HeroSurface)), heroArea);
      expect(find.byKey(_grade), findsNothing);
      expect(find.byKey(_absence), findsNothing);
      expect(find.byTooltip('Добавить отметку'), findsNothing);
      home.onVisibleClock(minskInstant(_day, 550), resumed: false);
      await t.pumpAndSettle();
      // Cross the real-clock polling ceiling in fake widget-test time.
      await t.pump(const Duration(seconds: 6));
      expect(find.text('Перерыв внутри пары'), findsOneWidget);
      expect(find.byKey(_grade), findsOneWidget);
      expect(find.byKey(_absence), findsOneWidget);
      expect(find.byKey(const ValueKey('home-quick-note')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-day-node-1')), findsOneWidget);
      expect(find.byKey(const ValueKey('home-day-node-2')), findsOneWidget);

      // Known active lesson can still have a real timer when another bell is
      // missing, but the timeline cannot pretend the entire day is known.
      store.setBellProfile(
        kBellWeek,
        const BellProfile(
          slots: {
            1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
          },
        ),
      );
      await t.pumpAndSettle();
      expect(clock, findsOneWidget);
      expect(find.byType(DayBar), findsNothing);
      expect(find.textContaining('ещё 2 пары'), findsNothing);
      expect(find.text('Время указано не для всех пар'), findsOneWidget);
      expect(find.text('Выбрать звонки'), findsOneWidget);
      expect(find.byKey(_absence), findsOneWidget);
      await _tap(t, _fold(false));
      expect(find.text('Выбрать звонки'), findsOneWidget);
      await _tap(t, _fold(true));
      home.onVisibleClock(minskInstant(_day, 720), resumed: false);
      await t.pumpAndSettle();
      expect(clock, findsNothing);
      expect(find.byType(DayBar), findsNothing);
      expect(find.text('Пары закончились'), findsNothing);
      expect(find.text('Без времени звонков'), findsOneWidget);
      expect(find.byKey(_grade), findsNothing);
      expect(find.byKey(_absence), findsNothing);
      expect(find.byTooltip('Добавить отметку'), findsNothing);
      await _tap(t, _fold(false));
      final bells = find
          .ancestor(
            of: find.text('Выбрать звонки'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          )
          .first;
      await _tap(t, bells);
      expect(find.byType(BellsPage), findsOneWidget);
      expect(t.takeException(), isNull);
      await _stop(t, store);
    },
  );

  for (final variant in variations) {
    for (final theme in Brightness.values) {
      testWidgets('живая главная: фазы и обе складки, $theme, арт=$variant', (
        t,
      ) async {
        JournalArtwork.debugVariantOverride = variant;
        final store = await _fixture();
        final repo = _Repo(
          store,
          (group, date, force) async => _published(group, date, _lessons),
        );
        await _mount(t, store, repo, theme: theme, manualClock: true);
        final home = t.state(find.byType(HomePage)) as VisibleClock<HomePage>;
        expect(home.visibleClockActive, isFalse);
        expect(repo.calls, [
          (_group, addDays(_day, -1), false),
          (_group, _day, false),
        ]);
        final hero = find.byType(HeroSurface);
        const partial = BellProfile(slots: {1: BellSlot(start: 500, end: 600)});
        const lunch = BellProfile(
          slots: {
            1: BellSlot(start: 500, end: 600, breakStart: 535, breakEnd: 560),
            2: BellSlot(start: 610, end: 710),
          },
          lunchAfter: 1,
        );
        final cases = [
          ('before', 400, _bells),
          ('active', 520, _bells),
          ('inner-break', 550, _bells),
          ('between', 605, _bells),
          ('inner-lunch', 550, lunch),
          ('lunch-between', 605, lunch),
          ('finished', 720, _bells),
          ('partial-bells', 520, partial),
          ('no-bells', 720, partial),
        ];
        for (final (name, minute, bells) in cases) {
          store.setBellProfile(kBellWeek, bells);
          home.onVisibleClock(minskInstant(_day, minute), resumed: false);
          await t.pumpAndSettle();
          expect(hero, findsOneWidget);
          expect(
            find.byKey(const ValueKey('home-hero-artwork')),
            variant == 0 ? findsNothing : findsOneWidget,
          );
          final expanded = t.getRect(hero);
          expect(expanded.topLeft, Offset.zero);
          expect(expanded.width, 402);
          expect(t.takeException(), isNull);
          await _captureFrame(
            t,
            'art-${variant + 1}-$name-${theme.name}-expanded',
          );
          await _tap(t, _fold(false));
          expect(t.getSize(hero).height, lessThan(expanded.height));
          expect(
            find.byKey(const ValueKey('home-hero-artwork')),
            variant == 0 ? findsNothing : findsOneWidget,
          );
          expect(t.takeException(), isNull);
          await _captureFrame(
            t,
            'art-${variant + 1}-$name-${theme.name}-folded',
          );
          await _tap(t, _fold(true));
          expect(t.getRect(hero), expanded, reason: name);
        }
        await _stop(t, store);
      });
      testWidgets('нет группы: обе складки, $theme, арт=$variant', (t) async {
        JournalArtwork.debugVariantOverride = variant;
        final store = await _fixture(group: '');
        final repo = _Repo(
          store,
          (_, _, _) async => const DayState(DayStatus.noGroup),
        );
        await _mount(t, store, repo, theme: theme);
        expect(find.text('Выберите группу'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('home-hero-artwork')),
          variant == 0 ? findsNothing : findsOneWidget,
        );
        final full = t.getRect(find.byType(HeroSurface));
        await _captureFrame(
          t,
          'art-${variant + 1}-choose-group-${theme.name}-expanded',
        );
        await _tap(t, _fold(false));
        expect(find.text('Выберите группу'), findsOneWidget);
        expect(
          t.getSize(find.byType(HeroSurface)).height,
          lessThan(full.height),
        );
        await _captureFrame(
          t,
          'art-${variant + 1}-choose-group-${theme.name}-folded',
        );
        await _tap(t, _fold(true));
        expect(t.getRect(find.byType(HeroSurface)), full);
        expect(t.takeException(), isNull);
        await _stop(t, store);
      });
    }
  }

  testWidgets('высокая контрастность убирает фон, а не содержимое', (t) async {
    JournalArtwork.debugVariantOverride = 7;
    final store = await _fixture();
    final repo = _Repo(
      store,
      (_, _, _) async => const DayState(DayStatus.noGroup),
    );
    await _mount(t, store, repo, highContrast: true);
    expect(find.text('Расписание не найдено'), findsOneWidget);
    expect(find.byKey(const ValueKey('home-hero-artwork')), findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter is HomeMetricDetail,
      ),
      findsNothing,
    );
    expect(find.byType(DayMetrics), findsOneWidget);
    expect(t.takeException(), isNull);
    await _stop(t, store);
  });

  testWidgets('скрытые показатели не оставляют пустую полосу', (t) async {
    final store = await _fixture();
    final repo = _Repo(
      store,
      (_, _, _) async => const DayState(DayStatus.noGroup),
    );
    await _mount(t, store, repo);
    final surface = find.byType(HeroSurface);
    final full = t.getSize(surface).height;
    final grade = find.byKey(_grade);
    final fullTop = t.getRect(grade).top;
    store.setHomeLayout(kHomeBlocks, [kBlockMetrics]);
    await t.pumpAndSettle();
    expect(find.byType(DayMetrics), findsNothing);
    expect(t.getSize(surface).height, lessThanOrEqualTo(full - 86));
    expect(t.getRect(grade).top, lessThanOrEqualTo(fullTop - 86));
    await _tap(t, _fold(false));
    expect(find.byType(DayMetrics), findsNothing);
    expect(
      t.getRect(grade).top - t.getRect(surface).bottom,
      lessThanOrEqualTo(24),
    );
    store.setHomeLayout(kHomeBlocks, []);
    await t.pumpAndSettle();
    _metrics(t, folded: true, dense: false);
    expect(t.takeException(), isNull);
    await _stop(t, store);
  });
}
