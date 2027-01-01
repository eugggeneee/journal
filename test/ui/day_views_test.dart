import 'package:journal/ui/app/reminder_field.dart';
import 'package:journal/ui/grades/subject_page.dart';

import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/record_day.dart';
import 'package:journal/ui/home/day_card.dart';
import 'package:journal/ui/home/day_metrics.dart';
import 'package:journal/ui/absences/absence_limit.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/settings/home_layout_page.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/onboarding/onboarding.dart';
import 'package:journal/logic/release_updates.dart';
import 'package:journal/ui/kit/inputs/settings_tiles.dart';
import 'package:journal/ui/home/day_bar.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/kit/sheets/select_sheet.dart';
import 'package:journal/ui/absences/absence_actions.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/kit/animation/visible_clock.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:journal/ui/schedule/lesson_card.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/components/matte_chrome.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const slots = [
  LessonSlot(
    number: 2,
    entries: [
      LessonEntry(
        subject: 'Высшая математика',
        room: '214',
        teacher: 'Петрова А. С.',
      ),
      LessonEntry(subject: 'Физика', room: '108', teacher: 'Громов С. Н.'),
    ],
  ),
  LessonSlot(
    number: 3,
    entries: [
      LessonEntry(subject: 'История', room: '305', teacher: 'Лебедев И. П.'),
    ],
  ),
  LessonSlot(
    number: 4,
    entries: [LessonEntry(subject: 'Информатика', room: '', teacher: '')],
  ),
];
const profile = BellProfile(
  slots: {
    2: BellSlot(start: 680, end: 780, breakStart: 770, breakEnd: 775),
    3: BellSlot(start: 790, end: 850),
  },
);
final now = DateTime(2026, 11, 18, 12, 16);

class _FixtureRepo extends ScheduleRepo {
  _FixtureRepo(super.store);
  final refreshed = <DateTime>[];
  DayStatus status = DayStatus.ok;
  String? note;

  @override
  Future<DayState> load(DateTime date, {bool force = false}) async {
    if (force) refreshed.add(date);
    if (status != DayStatus.ok) return DayState(status, note: note);
    final cached = store.cachedSchedule(store.settings.group, date);
    return DayState(
      DayStatus.ok,
      schedule:
          cached ??
          DaySchedule(
            date: date,
            slots: slots,
            group: store.settings.group,
            fetchedAt: now,
          ),
    );
  }
}

void main() {
  late AppStore store;
  late _FixtureRepo repo;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
    store.setBellProfile(kBellWeek, profile);
    store.setBellProfile(kBellSat, profile);
    repo = _FixtureRepo(store);
  });

  Future<void> screen(
    WidgetTester tester,
    Widget child, {
    double width = 360,
    double height = 812,
    double scale = 1,
    Brightness brightness = Brightness.dark,
    bool scroll = true,
    String palette = AppPalette.auto,
    double bottomClearance = 0,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, height);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor(palette, brightness),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(store: store, repo: repo, child: navigator!),
        ),
        home: Scaffold(
          body: bottomClearance == 0
              ? (scroll ? SingleChildScrollView(child: child) : child)
              : Padding(
                  padding: EdgeInsets.only(bottom: bottomClearance),
                  child: scroll ? SingleChildScrollView(child: child) : child,
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Widget hero(
    DateTime time, {
    double viewportHeight = 812,
    BellProfile bells = profile,
  }) => DayCard(
    viewportHeight: viewportHeight,
    metrics: (tone, compact) =>
        DayMetrics(store: store, onTab: (_) {}, tone: tone, compact: compact),
    now: time,
    slots: slots,
    profile: bells,
    store: store,
    header: (fg, _) => Text('Среда, 18 ноября', style: TextStyle(color: fg)),
    onOpenDay: () {},
  );

  testWidgets(
    'Автовыбор пропуска проверяет предмет заново при смене расписания',
    (t) async {
      final day = DateTime(2023, 3, 1);
      final link = RecordDay(
        day,
        absence: Absence(
          id: 'a',
          date: day,
          lesson: 3,
          subject: 'История',
          hours: 2,
        ),
      );
      final row = find.byKey(const ValueKey('pult-row-3'));
      bool open() => t
          .widget<Semantics>(
            find.ancestor(of: row, matching: find.byType(Semantics)).first,
          )
          .properties
          .expanded!;
      Future<void> update(List<LessonSlot> items, RecordDay? record) => screen(
        t,
        DayTimeline(
          date: day,
          slots: items,
          store: store,
          now: now,
          record: record,
        ),
      );
      final changed = [
        slots.first,
        const LessonSlot(
          number: 3,
          entries: [LessonEntry(subject: 'Химия', room: '', teacher: '')],
        ),
      ];
      await update(slots, link);
      expect(open(), isTrue);
      await update(changed, link);
      expect(open(), isFalse);
      await update(slots, link);
      expect(open(), isTrue);
      await update(slots, RecordDay(day));
      expect(open(), isFalse);
      await update(slots, link);
      await t.tap(row);
      await t.pumpAndSettle();
      expect(open(), isFalse);
      await update(slots, link);
      expect(open(), isFalse);
    },
  );

  testWidgets('A17: устаревший пропуск не блокирует выбор', (tester) async {
    final day = today();
    store.saveAbsence(
      Absence(id: 'a', date: day, lesson: 2, subject: 'История', hours: 1),
    );
    await screen(
      tester,
      DayTimeline(date: day, slots: slots, store: store, now: day),
    );
    await tester.tap(find.text('Высшая математика'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('subject-pick')), findsOneWidget);
    expect(store.absences.single.subject, 'История');
  });
  testWidgets('A27: возврат из предмета, отдельно все отметки', (tester) async {
    int? selected;
    store.saveGrade(Grade(id: '1', subject: 'Химия', date: today(), value: 9));
    await screen(
      tester,
      HomePage(onTab: (i) => selected = i, onDay: (_) {}),
      height: 1800,
      scroll: false,
    );
    final row = find.text('Химия').last;
    await tester.ensureVisible(row);
    await tester.pumpAndSettle();
    final y = tester.getTopLeft(row).dy;
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(
      tester.widget<SubjectPage>(find.byType(SubjectPage)).subject,
      'Химия',
    );
    expect(selected, isNull);
    Navigator.pop(tester.element(find.byType(SubjectPage)));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(row).dy, y);
    await tester.tap(find.text('Все отметки').last);
    await tester.pumpAndSettle();
    expect(selected, 2);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('A32: срок вчера, сегодня, завтра', (tester) async {
    for (final i in [-1, 0, 1]) {
      await screen(
        tester,
        ReminderField(day: addDays(today(), i), rule: null, onChanged: (_) {}),
      );
      await tester.tap(find.text('Напомнить'));
      await tester.pumpAndSettle();
      expect(find.text('Накануне'), i == 1 ? findsOneWidget : findsNothing);
      expect(find.text('В день срока'), i >= 0 ? findsOneWidget : findsNothing);
      expect(find.text('Выбрать дату и время'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
    }
  });

  testWidgets('сегодня выделен точкой и сохраняет контраст при выборе даты', (
    tester,
  ) async {
    for (final brightness in Brightness.values) {
      for (final selected in [false, true]) {
        final date = studyDay();
        await screen(
          tester,
          CalendarDate(date: date, selected: selected, onTap: () {}),
          brightness: brightness,
        );
        final digit = find.text('${date.day}');
        final cs = Theme.of(tester.element(digit)).colorScheme;
        final face = find.byKey(
          ValueKey(selected ? 'date-active-face' : 'date-rest-face'),
        );
        final mark = find.descendant(
          of: face,
          matching: find.byKey(const ValueKey('date-mark-ink')),
        );
        final surface = tester.widget<DecoratedBox>(face);
        expect(
          (surface.decoration as BoxDecoration).color,
          selected ? cs.primary : null,
        );
        expect(
          (tester.widget<DecoratedBox>(mark).decoration as BoxDecoration).color,
          selected ? cs.onPrimary : cs.primary,
        );
        expect(tester.getSize(mark), const Size(4, 4));
        expect(
          tester.widget<Text>(digit).style!.color,
          selected ? cs.onPrimary : cs.onSurface,
        );
        expect(
          find.bySemanticsLabel('Сегодня, ${longDate(date)}'),
          findsOneWidget,
        );
      }
    }
  });

  testWidgets(
    'ход дня сохраняет доступ к парам в полной и свёрнутой карточке',
    (tester) async {
      for (final count in [1, 2]) {
        for (final compact in [true, false]) {
          LessonSlot? opened;
          final timed = slots.take(count).toList();
          await screen(
            tester,
            DayBar(
              slots: timed,
              profile: profile,
              minute: 740,
              fg: Colors.white,
              bg: Colors.black,
              compact: compact,
              onOpen: (slot) => opened = slot,
            ),
          );
          for (final slot in timed) {
            final node = find.byKey(ValueKey('home-day-node-${slot.number}'));
            expect(node, findsOneWidget);
            expect(tester.getSize(node).height, 48);
            await tester.tap(node);
            expect(opened, slot);
          }
        }
      }
    },
  );

  testWidgets(
    'колокольчик доступен при отключённом движении на первом запуске',
    (tester) async {
      store.settings.group = '';
      await screen(tester, const OnboardingFlow(), scroll: false);
      final bell = find.bySemanticsLabel('Позвонить в колокольчик');
      expect(bell, findsOneWidget);
      final target = find
          .descendant(of: bell, matching: find.byType(GestureDetector))
          .hitTestable();
      expect(target, findsOneWidget);
      await tester.tap(target);
      await tester.pump();
      expect(tester.hasRunningAnimations, isFalse);
      await tester.tap(find.widgetWithText(FilledButton, 'Продолжить'));
      await tester.pumpAndSettle();
      expect(find.text('Всё для\nучёбы'), findsOneWidget);
      expect(
        find.text('Открывайте загруженные дни без интернета'),
        findsOneWidget,
      );
      expect(find.text('Всё под рукой'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'выбор звонков доступен на узком экране и завершает обязательную настройку',
    (tester) async {
      await screen(
        tester,
        const OnboardingFlow(),
        width: 320,
        height: 640,
        scale: 2,
        scroll: false,
      );
      FilledButton next() =>
          tester.widget(find.widgetWithText(FilledButton, 'Продолжить'));
      expect(
        find.widgetWithText(FilledButton, 'Настроить звонки'),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Настроить звонки'));
      await tester.pumpAndSettle();
      expect(find.byType(BellsPage), findsOneWidget);
      final bellModes = find.byType(ExpressiveSwitch<String>);
      expect(bellModes, findsOneWidget);
      final weekday = find.descendant(
        of: bellModes,
        matching: find.text('Будни'),
      );
      final saturday = find.descendant(
        of: bellModes,
        matching: find.text('Суббота'),
      );
      expect(
        tester.getTopLeft(weekday).dy,
        lessThan(tester.getTopLeft(saturday).dy),
      );
      for (final label in ['Будни', 'Суббота', 'Сокращённый день']) {
        await tester.tap(find.text('Подтвердить · $label'));
        await tester.pumpAndSettle();
      }
      expect(find.byType(BellsPage), findsNothing);
      expect(next().onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'экран оформления сохраняет режим, виброотклик и автообновление',
    (tester) async {
      store.settings.onboarded = true;
      await screen(
        tester,
        const OnboardingFlow(),
        brightness: Brightness.light,
        scroll: false,
      );
      await tester.tap(find.widgetWithText(FilledButton, 'Продолжить'));
      await tester.pumpAndSettle();
      expect(find.text('Оформление'), findsOneWidget);
      await tester.ensureVisible(find.text('Тёмная'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Тёмная'));
      expect(store.settings.themeMode, 2);
      final settings = find.text('Цвет и поведение');
      await tester.ensureVisible(settings);
      await tester.pumpAndSettle();
      await tester.tap(settings);
      await tester.pumpAndSettle();
      for (final (label, read) in <(String, bool Function())>[
        ('Виброотклик', () => store.settings.haptics),
        ('Автообновление', () => store.settings.autoRefresh),
      ]) {
        final original = read();
        final tile = find.ancestor(
          of: find.text(label),
          matching: find.byType(SettingsTile),
        );
        final toggle = find.descendant(of: tile, matching: find.byType(Switch));
        await tester.ensureVisible(toggle);
        await tester.pumpAndSettle();
        await tester.tap(toggle);
        await tester.pumpAndSettle();
        expect(read(), !original);
        expect(tester.widget<Switch>(toggle).value, !original);
      }
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'первый шаг: колокольчик на оси точно по центру, единая кнопка без шкалы',
    (tester) async {
      store.settings.group = '';
      await screen(
        tester,
        const OnboardingFlow(),
        width: 402,
        height: 874,
        scroll: false,
      );
      final bell = find.bySemanticsLabel('Позвонить в колокольчик');
      expect(tester.getCenter(bell).dx, closeTo(201, .5));
      final next = tester.getRect(
        find.widgetWithText(FilledButton, 'Продолжить'),
      );
      expect(find.byKey(const ValueKey('start-progress')), findsNothing);
      expect(find.bySemanticsLabel('Шаг 1 из 6'), findsOneWidget);
      expect(next.left, 16);
      expect(next.right, 386);
      expect(next.height, 56);
    },
  );

  testWidgets('первый запуск объясняет расписание и записи без наложений', (
    tester,
  ) async {
    for (final (width, height, scale, brightness) in const [
      (320.0, 480.0, 2.0, Brightness.dark),
      (402.0, 874.0, 1.0, Brightness.light),
    ]) {
      store.settings.group = '';
      store.settings.onboarded = false;
      await screen(tester, const SizedBox.shrink(), scroll: false);
      await screen(
        tester,
        const OnboardingFlow(),
        width: width,
        height: height,
        scale: scale,
        brightness: brightness,
        scroll: false,
      );
      Future<void> next([String label = 'Продолжить']) async {
        final action = find.widgetWithText(FilledButton, label);
        expect(action.hitTestable(), findsOneWidget);
        await tester.tap(action);
        await tester.pumpAndSettle();
      }

      await next();
      await next();
      expect(find.text('День под рукой'), findsOneWidget);
      expect(find.bySemanticsLabel('Шаг 3 из 6'), findsOneWidget);
      await next();
      expect(find.text('Ведите свои записи'), findsOneWidget);
      expect(find.bySemanticsLabel('Шаг 4 из 6'), findsOneWidget);
      await tester.tap(find.byTooltip('Назад'));
      await tester.pumpAndSettle();
      expect(find.text('День под рукой'), findsOneWidget);
      await next();
      await next();
      expect(
        find.byKey(const ValueKey('start-group-picker')).hitTestable(),
        findsOneWidget,
      );
      store.setGroup('ИС-31');
      store.settings.confirmedBells.addAll(kBellKeys);
      await tester.pumpAndSettle();
      await next();
      expect(find.bySemanticsLabel('Шаг 6 из 6'), findsOneWidget);
      await next('Открыть Journal');
      expect(store.settings.onboarded, isTrue);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'настройки показывают установленную версию и доступное обновление',
    (tester) async {
      SharedPreferences.setMockInitialValues({'release.latest': '99.0.0'});
      store = await AppStore.load();
      repo = _FixtureRepo(store);
      for (final (width, scale, brightness) in [
        (320.0, 2.0, Brightness.dark),
        (450.0, 1.0, Brightness.light),
      ]) {
        await screen(tester, const SizedBox.shrink(), scroll: false);
        await screen(
          tester,
          const SettingsHomePage(),
          width: width,
          scale: scale,
          brightness: brightness,
          scroll: false,
        );
        final version = find.text('Версия ${ReleaseUpdates.buildVersion}');
        await tester.scrollUntilVisible(version, 400);
        expect(version, findsOneWidget);
        expect(
          find.text('Бета'),
          store.releases.isBeta ? findsOneWidget : findsNothing,
        );
        expect(
          find.text(
            'Доступно обновление до 99.0.0. Файлы обновления доступны в GitHub Releases.',
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'отсчёт до внутреннего перерыва, во время перерыва и после занятий',
    (tester) async {
      final complete = profile.withSlot(
        4,
        const BellSlot(start: 860, end: 920),
      );
      await screen(tester, hero(now, bells: complete));
      expect(find.text('34'), findsOneWidget);
      expect(find.text('до перерыва'), findsOneWidget);
      expect(find.text('в 12:50'), findsOneWidget);
      expect(find.text('12:16'), findsOneWidget);
      await tester.tap(find.byTooltip('Свернуть карточку'));
      expect(store.settings.dayCardFolded, isTrue);
      store.setDayCardFolded(false);
      await screen(
        tester,
        hero(DateTime(2026, 11, 18, 12, 52), bells: complete),
        scale: 1.8,
      );
      expect(find.text('до продолжения'), findsOneWidget);
      expect(find.text('в 12:55'), findsOneWidget);
      await screen(
        tester,
        hero(DateTime(2026, 11, 18, 18)),
        width: 900,
        brightness: Brightness.light,
      );
      expect(find.text('Без времени звонков'), findsOneWidget);
    },
  );

  testWidgets('отсчёт переключает формат только после 60 минут', (
    tester,
  ) async {
    for (final (left, visual, spoken) in [
      (130, '2:10 ч:мин', '2 часа 10 минут'),
      (121, '2:01 ч:мин', '2 часа 1 минута'),
      (120, '2:00 ч:мин', '2 часа 0 минут'),
      (119, '1:59 ч:мин', '1 час 59 минут'),
      (61, '1:01 ч:мин', '1 час 1 минута'),
      (60, '60', '60 минут'),
      (59, '59', '59 минут'),
      (10, '10', '10 минут'),
      (9, '9', '9 минут'),
    ]) {
      final time = DateTime(
        2026,
        11,
        18,
        11,
        20,
      ).subtract(Duration(minutes: left));
      for (final (width, scale, brightness) in [
        (320.0, 2.0, Brightness.dark),
        (402.0, 1.0, Brightness.light),
        (820.0, 1.5, Brightness.dark),
      ]) {
        store.setDayCardFolded(false);
        await screen(
          tester,
          hero(time),
          width: width,
          scale: scale,
          brightness: brightness,
        );
        final digits = find.byKey(const ValueKey('home-timer-clock'));
        final minBadge = find.byKey(const ValueKey('home-timer-minute-unit'));
        final caption = find.byKey(const ValueKey('home-timer-caption'));
        final endTime = find.byKey(const ValueKey('home-timer-end-time'));
        expect(
          tester.widget<Text>(digits).data,
          left > 60 ? visual.split(' ').first : '$left',
        );
        expect(
          tester.widget<Text>(digits).style!.fontFamily,
          'JournalTimerDigits',
        );
        expect(
          find.descendant(
            of: minBadge,
            matching: find.text(left > 60 ? 'ч:мин' : 'мин'),
          ),
          findsOneWidget,
        );
        expect(
          find.descendant(of: caption, matching: minBadge),
          findsOneWidget,
        );
        expect(
          find.descendant(of: caption, matching: find.text('до начала')),
          findsOneWidget,
        );
        expect(
          tester.getRect(digits).overlaps(tester.getRect(minBadge)),
          isFalse,
        );
        expect(tester.getRect(caption).right, lessThanOrEqualTo(width));
        expect(tester.widget<Text>(endTime).data, 'в 11:20');
        expect(
          find.bySemanticsLabel('$spoken до начала в 11:20'),
          findsOneWidget,
        );
        expect(find.text('ч'), findsNothing);
        await tester.tap(find.byTooltip('Свернуть карточку'));
        expect(store.settings.dayCardFolded, isTrue);
        await screen(
          tester,
          hero(time),
          width: width,
          scale: scale,
          brightness: brightness,
        );
        final folded = left > 60 ? visual : '$left мин';
        expect(find.text('$folded до начала'), findsOneWidget);
        expect(
          find.bySemanticsLabel('$spoken до начала в 11:20'),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets(
    'цвет подписи минут совпадает с плашкой времени только в светлой теме',
    (tester) async {
      final time = DateTime(2026, 11, 18, 10, 19);
      double contrast(Color a, Color b) {
        final x = a.computeLuminance(), y = b.computeLuminance();
        return x > y ? (x + .05) / (y + .05) : (y + .05) / (x + .05);
      }

      for (final palette in AppPalette.choices) {
        for (final brightness in Brightness.values) {
          await screen(
            tester,
            hero(time),
            palette: palette.id,
            brightness: brightness,
          );
          for (final (fillKey, textFinder) in [
            (
              'home-timer-caption',
              find.byKey(const ValueKey('home-timer-reason')),
            ),
            ('home-timer-minute-unit', find.text('ч:мин')),
          ]) {
            final badge = find.byKey(ValueKey(fillKey));
            final box =
                tester.widget<DecoratedBox>(badge).decoration as BoxDecoration;
            final text = tester.widget<Text>(
              find.descendant(of: badge, matching: textFinder),
            );
            if (fillKey == 'home-timer-minute-unit') {
              final colors = Theme.of(tester.element(badge)).colorScheme;
              expect(
                box.color,
                Color.alphaBlend(
                  colors.onPrimaryContainer.withValues(alpha: .32),
                  colors.primaryContainer,
                ),
              );
              final timeBadge = tester
                  .element(find.byKey(const ValueKey('home-timer-end-time')))
                  .findAncestorWidgetOfExactType<DecoratedBox>()!;
              expect(
                text.style!.color,
                brightness == Brightness.light
                    ? (timeBadge.decoration as BoxDecoration).color
                    : Colors.white,
              );
              expect(text.style!.shadows ?? const [], isEmpty);
            } else {
              expect(
                contrast(box.color!, text.style!.color!),
                greaterThanOrEqualTo(4.5),
                reason: '${palette.id}/${brightness.name}/$fillKey',
              );
            }
          }
          final timeLabel = find.byKey(const ValueKey('home-timer-end-time'));
          expect(tester.widget<Text>(timeLabel).data, 'в 11:20');
          expect(tester.takeException(), isNull);
        }
      }
    },
  );

  testWidgets(
    'крупный отсчёт над навигацией, доступные показатели без сжатия',
    (tester) async {
      for (final (width, height, top, bottom, scale) in [
        (320.0, 568.0, 20.0, 80.0, 1.0),
        (320.0, 568.0, 20.0, 80.0, 2.0),
        (375.0, 667.0, 20.0, 80.0, 2.0),
        (390.0, 844.0, 59.0, 114.0, 1.0),
        (812.0, 375.0, 0.0, 21.0, 1.5),
      ]) {
        tester.view.padding = FakeViewPadding(top: top);
        await screen(
          tester,
          hero(
            now,
            viewportHeight: height - bottom,
            // A complete schedule has a visible day-progress rail. The
            // unrelated partial-profile cases keep testing its absence.
            bells: profile.withSlot(4, const BellSlot(start: 860, end: 920)),
          ),
          width: width,
          height: height,
          scale: scale,
          bottomClearance: bottom,
        );
        final surface = find.byType(HeroSurface);
        // The preceding size may intentionally have scrolled to its last
        // metric. Check the first viewport from its true origin every time.
        final scroll = tester.state<ScrollableState>(
          find.byType(Scrollable).first,
        );
        scroll.position.jumpTo(0);
        await tester.pumpAndSettle();
        expect(tester.getTopLeft(surface).dy, closeTo(0, .01));
        final viewportBottom = height - bottom;
        final adaptive = scale == 2 && width <= 375;
        if (!adaptive) {
          expect(
            tester.getBottomLeft(surface).dy,
            lessThanOrEqualTo(viewportBottom),
            reason: '${width}×$height, масштаб $scale',
          );
        } else {
          expect(
            tester.getBottomLeft(find.text('34')).dy,
            lessThanOrEqualTo(viewportBottom),
          );
          expect(
            tester
                .getBottomLeft(
                  find.byKey(const ValueKey('home-timeline-track')),
                )
                .dy,
            lessThanOrEqualTo(viewportBottom),
          );
          expect(tester.getBottomLeft(surface).dy, greaterThan(viewportBottom));
          for (var i = 0; i < 3; i++) {
            final tile = find.byKey(ValueKey('metric-tile-$i'));
            await Scrollable.ensureVisible(tester.element(tile), alignment: .5);
            await tester.pumpAndSettle();
            expect(tester.getRect(tile).top, greaterThanOrEqualTo(0));
            expect(
              tester.getRect(tile).bottom,
              lessThanOrEqualTo(viewportBottom + .01),
            );
            expect(tile.hitTestable(), findsOneWidget);
            expect(
              find.descendant(of: tile, matching: find.byType(FittedBox)),
              findsNothing,
            );
            expect(
              find.descendant(of: tile, matching: find.byType(Text)),
              findsNWidgets(3),
            );
          }
        }
        expect(tester.widget<Text>(find.text('34')).style!.fontSize, 134);
        expect(
          find.descendant(of: surface, matching: find.byType(DayMetrics)),
          findsOneWidget,
        );
        expect(
          find.descendant(of: surface, matching: find.byType(DayBar)),
          findsOneWidget,
        );
      }
    },
  );

  testWidgets(
    'во время пары быстрые действия сохраняют предмет, дату и номер пары',
    (tester) async {
      final complete = profile.withSlot(
        4,
        const BellSlot(start: 860, end: 920),
      );
      await screen(tester, hero(now, bells: complete));
      Future<void> tap(String label) async {
        await tester.ensureVisible(find.text(label).last);
        await tester.tap(find.text(label).last);
        await tester.pumpAndSettle();
      }

      await tap('Отметка');
      await tap('8');
      await tap('Сохранить');
      expect(store.grades.single.subject, slots.first.subject);
      expect(sameDay(store.grades.single.date, now), isTrue);
      await tap('Пропуск');
      final choices = find.byType(ExcuseTile);
      final first = tester.getRect(choices.first);
      final second = tester.getRect(choices.last);
      expect(
        (first.top, first.bottom, first.width),
        (second.top, second.bottom, second.width),
      );
      await tap('Без уважительной');
      expect(store.absenceFor(now, 2)?.excused, isFalse);
      await tap('Пометка');
      expect(find.text('К чему относится'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Пересдача');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(store.markFor(now, 2)?.label, 'Пересдача');
      expect(store.markFor(now, 0), isNull);
      await screen(tester, hero(DateTime(2026, 11, 18, 18), bells: complete));
      expect(find.text('Пометка'), findsNothing);
      final tile = find.byKey(const ValueKey('home-day-node-3'));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.text('История'), findsWidgets);
      expect(find.text('Добавить отметку по предмету'), findsOneWidget);
    },
  );

  testWidgets('обе причины доступны при крупном шрифте на узком телефоне', (
    tester,
  ) async {
    await screen(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => toggleLessonAbsence(context, store, now, slots.last),
          child: const Text('Пропуск'),
        ),
      ),
      width: 320,
      scale: 1.8,
    );
    await tester.tap(find.text('Пропуск'));
    await tester.pumpAndSettle();
    final tiles = find.byType(ExcuseTile);
    await tester.ensureVisible(tiles.last);
    final a = tester.getRect(tiles.first);
    final b = tester.getRect(tiles.last);
    expect(a.width, b.width);
    expect(a.overlaps(b), isFalse);
    expect(a.height, greaterThanOrEqualTo(48));
    expect(b.height, greaterThanOrEqualTo(48));
    await tester.ensureVisible(tiles.first);
    expect(tiles.first.hitTestable(), findsOneWidget);
    await tester.ensureVisible(tiles.last);
    expect(tiles.last.hitTestable(), findsOneWidget);
    await tester.tap(tiles.last);
    await tester.pumpAndSettle();
    expect(store.absenceFor(now, slots.last.number)?.excused, isTrue);
  });

  testWidgets('поиск по меню находит е и ё и принимает выбор с клавиатуры', (
    tester,
  ) async {
    String? result;
    await screen(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showSelectSheet<String>(
            context,
            title: 'Предмет',
            options: [
              const MenuOption('test', 'Зачёт'),
              for (var i = 0; i < 9; i++) MenuOption('$i', 'Предмет $i'),
            ],
            onSelected: (value) => result = value,
          ),
          child: const Text('Открыть'),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), ' зачет ');
    await tester.pumpAndSettle();
    expect(find.text('Зачёт'), findsOneWidget);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(result, 'test');
  });

  testWidgets(
    'под часами видна карточка при обновлении и поверхность списка после прокрутки',
    (tester) async {
      const inset = 59.0;
      tester.view.padding = const FakeViewPadding(top: inset);
      tester.view.viewPadding = const FakeViewPadding(top: inset);
      for (var i = 0; i < 3; i++) {
        store.saveTask(
          Task(
            id: 't$i',
            date: today(),
            lesson: 1,
            due: today(),
            text: 'Задание $i',
            subject: 'Физика',
          ),
        );
      }
      final key = GlobalKey();
      await screen(
        tester,
        RepaintBoundary(
          key: key,
          child: HomePage(onTab: (_) {}, onDay: (_) {}),
        ),
        scroll: false,
      );
      final context = tester.element(find.byType(HomePage));
      final scheme = Theme.of(context).colorScheme;
      expect(tester.getTopLeft(find.byType(CustomScrollView)).dy, 0);
      void checkClock(Color surface) {
        final layer = tester.binding.renderViews.first.debugLayer!;
        final style = layer.find<SystemUiOverlayStyle>(
          const Offset(180, inset / 2),
        );
        expect(style?.statusBarColor, Colors.transparent);
        expect(
          style?.statusBarBrightness,
          ThemeData.estimateBrightnessForColor(surface),
        );
      }

      Future<void> check(Color color, List<int> ys) async {
        final rgba = ((color.toARGB32() & 0xffffff) << 8) | 0xff;
        final samples = await tester.runAsync(() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final image = await boundary.toImage();
          try {
            final pixels = (await image.toByteData(
              format: ui.ImageByteFormat.rawRgba,
            ))!;
            return [
              for (final y in ys) pixels.getUint32((y * image.width + 5) * 4),
            ];
          } finally {
            image.dispose();
          }
        });
        expect(samples, everyElement(rgba));
      }

      final heroHeight = tester.getSize(find.byType(HeroSurface)).height;
      checkClock(scheme.primaryContainer);
      await check(scheme.primaryContainer, [0, 32, 58, 60]);
      final gesture = await tester.startGesture(const Offset(80, 160));
      await gesture.moveBy(const Offset(0, 32));
      await tester.pump();
      await gesture.moveBy(const Offset(0, 220));
      await tester.pump();
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      expect(position.pixels, lessThan(-30));
      checkClock(scheme.primaryContainer);
      await check(scheme.primaryContainer, [0, 32, 58, 60, 80]);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(repo.refreshed, isNotEmpty);
      await tester.drag(
        find.byType(CustomScrollView),
        Offset(0, -heroHeight - 200),
      );
      await tester.pumpAndSettle();
      expect(position.pixels, greaterThan(0));
      expect(position.pixels, greaterThan(heroHeight));
      checkClock(scheme.surface);
      await check(scheme.surface, [0, 32, 58]);
      position.jumpTo(position.maxScrollExtent);
      await tester.pumpAndSettle();
      final bottomPull = await tester.startGesture(const Offset(100, 715));
      await bottomPull.moveBy(const Offset(0, -32));
      await tester.pump();
      await bottomPull.moveBy(const Offset(0, -180));
      await tester.pump();
      expect(position.pixels, greaterThan(position.maxScrollExtent));
      await check(scheme.surface, [795, 810]);
      await bottomPull.up();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'показатели закреплены, старый порядок и видимость читаются независимо',
    (tester) async {
      store.setHomeLayout(
        [kBlockRecent, kBlockTasks, kBlockMetrics, kBlockWeek, kBlockTomorrow],
        [kBlockMetrics],
      );
      Widget home() => HomePage(onTab: (_) {}, onDay: (_) {});
      await screen(tester, home(), scroll: false);
      expect(find.byType(DayMetrics), findsNothing);
      await screen(tester, const HomeLayoutPage(), scroll: false);
      final pinned = find.byKey(const ValueKey('layout-metrics'));
      expect(
        find.descendant(of: pinned, matching: find.byTooltip('Ниже')),
        findsNothing,
      );
      await tester.tap(
        find.descendant(of: pinned, matching: find.byType(SettingsSwitch)),
      );
      await tester.pumpAndSettle();
      expect(store.settings.homeOrder.where((id) => id != kBlockMetrics), [
        kBlockRecent,
        kBlockTasks,
        kBlockWeek,
        kBlockTomorrow,
      ]);
      await screen(tester, home(), scroll: false);
      expect(
        find.descendant(
          of: find.byType(HeroSurface),
          matching: find.byType(DayMetrics),
        ),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('локальные показатели доступны в выходной и без сети', (
    tester,
  ) async {
    for (final status in [DayStatus.dayOff, DayStatus.offline]) {
      repo.status = status;
      await screen(
        tester,
        HomePage(key: ValueKey(status), onTab: (_) {}, onDay: (_) {}),
        scroll: false,
      );
      // The separate "tomorrow" card may also say "Выходной" before a weekend.
      final currentDay = find.byType(HeroSurface);
      expect(
        find.descendant(
          of: currentDay,
          matching: find.text(
            status == DayStatus.dayOff ? 'Выходной' : 'Нет интернета',
          ),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(of: currentDay, matching: find.byType(DayMetrics)),
        findsOneWidget,
      );
    }
  });

  testWidgets(
    'главная не показывает диагностическую причину выходного по умолчанию',
    (tester) async {
      repo.status = DayStatus.dayOff;
      repo.note = 'Расписание не опубликовано после дедлайна — считаем день выходным по умолчанию.';
      await screen(
        tester,
        HomePage(onTab: (_) {}, onDay: (_) {}),
        scroll: false,
      );
      final currentDay = find.byType(HeroSurface);
      expect(
        find.descendant(of: currentDay, matching: find.text('Выходной')),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: currentDay,
          matching: find.text('Занятий сегодня нет.'),
        ),
        findsOneWidget,
      );
      expect(find.text(repo.note!), findsNothing);
    },
  );

  testWidgets('дорожки показывают запас и превышение, включая крупный шрифт', (
    tester,
  ) async {
    for (final (hours, expected) in [
      (0, 'Осталось'),
      (7, 'Близко к лимиту'),
      (10, 'Лимит достигнут'),
      (12, 'Превышено на 2 часа'),
    ]) {
      await screen(
        tester,
        LimitCounters(
          monthHours: hours,
          semesterHours: 15,
          semester: store.semesterOn(now),
          onSemesterTap: () {},
        ),
        width: 320,
        scale: 2,
      );
      expect(find.text(expected), findsAtLeastNWidgets(1));
      expect(find.text('$hours из 10 ч'), findsOneWidget);
      expect(find.text('15 из 72 ч'), findsOneWidget);
      expect(find.byKey(const ValueKey('reserve-fill-month')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('reserve-fill-semester')),
        findsOneWidget,
      );
      expect(find.text('57 ч'), findsOneWidget);
      expect(find.text('${(10 - hours).clamp(0, 10)} ч'), findsOneWidget);
    }
  });

  testWidgets(
    'первая отметка сразу обновляет сводку и доступное описание графика',
    (tester) async {
      final day = studyDay();
      store.putSchedule(
        DaySchedule(
          date: day,
          group: store.settings.group,
          slots: slots,
          fetchedAt: now,
        ),
      );
      const early = BellProfile(slots: {2: BellSlot(start: 0, end: 60)});
      store.setBellProfile(store.bellKeyOn(day), early);
      await screen(
        tester,
        const GradesPage(),
        width: 320,
        scale: 2,
        scroll: false,
      );
      await tester.ensureVisible(find.text('Добавить отметку'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Добавить отметку'));
      await tester.pumpAndSettle();
      // Вне однозначной текущей пары приложение не угадывает предмет.
      final subjectPicker = find.byType(SubjectPicker);
      expect(tester.widget<SubjectPicker>(subjectPicker).selected, isEmpty);
      await tester.ensureVisible(subjectPicker);
      await tester.tap(subjectPicker);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('История'));
      await tester.tap(find.text('История'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('9').last);
      await tester.tap(find.text('9').last);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Сохранить'));
      await tester.tap(find.text('Сохранить'));
      await tester.pumpAndSettle();
      expect(store.grades.single.value, 9);
      expect(store.grades.single.subject, 'История');
      expect(tester.takeException(), isNull);
      // Сначала проверяем обратную связь и доступность отмены на этом размере.
      expect(find.text('Отменить').hitTestable(), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      // После закрытия формы ScrollView ещё хранит смещение пустого состояния.
      // Возвращаемся к сводке, чтобы тест не зависел от метрик шрифта в CI.
      final position = tester
          .state<ScrollableState>(find.byType(Scrollable).first)
          .position;
      position.jumpTo(position.minScrollExtent);
      await tester.pumpAndSettle();
      expect(find.byType(GradesHero), findsOneWidget);
      Finder semantics(String label) => find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.label == label,
        description: label,
      );
      final distribution = semantics('Распределение отметок');
      expect(distribution, findsOneWidget);
      await tester.ensureVisible(distribution);
      await tester.pumpAndSettle();
      expect(semantics('Отметка 9, 1 отметка'), findsOneWidget);
    },
  );

  testWidgets('в календаре тон меняется только при смене предмета', (
    tester,
  ) async {
    LessonSlot slot(int n, List<String> names) => LessonSlot(
      number: n,
      entries: [
        for (final name in names)
          LessonEntry(subject: name, room: '$n', teacher: 'Преподаватель $n'),
      ],
    );
    final day = [
      slot(1, ['АнглЯз']),
      slot(2, ['Английский язык']),
      slot(3, ['Физика', 'Химия']),
      slot(4, ['химия', 'Физика']),
      slot(5, ['АнглЯз']),
    ];
    expect(darkerLessons(day.reversed), {3, 4});
    await screen(
      tester,
      DayTimeline(date: now, slots: day, store: store, now: addDays(now, 1)),
    );
    expect(find.text('АнглЯз'), findsNWidgets(2));
    expect(find.text('Английский язык'), findsOneWidget);
    final fills = {
      for (final s in day)
        s.number: tester
            .widget<Material>(
              find
                  .descendant(
                    of: find.byKey(ValueKey('pult-item-${s.number}')),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .color,
    };
    expect(fills[1], fills[2]);
    expect(fills[1], fills[5]);
    expect(fills[3], fills[4]);
    expect(fills[3], isNot(fills[2]));
  });

  for (final mode in [TransparencyMode.off, TransparencyMode.expressive]) {
    testWidgets(
      'свайп недели и смена ширины сохраняют выбранный день · ${mode.name}',
      (tester) async {
        final controller = ScheduleController();
        await screen(
          tester,
          CoreChromeScope(
            topMode: mode,
            bottomMode: TransparencyMode.off,
            bottomInset: 0,
            child: SchedulePage(controller: controller),
          ),
          scroll: false,
        );
        final strip = find.byKey(const ValueKey('schedule-week-strip'));
        final dayPages = find.byKey(const ValueKey('schedule-day-pages'));
        final distant = DateTime(2031, 3, 5);
        controller.jumpTo(distant);
        await tester.pumpAndSettle();
        expect(dayPages.hitTestable(), findsOneWidget);
        expect(strip.hitTestable(), findsOneWidget);
        await tester.drag(dayPages, const Offset(-320, 0));
        await tester.pumpAndSettle();
        expect(controller.selected, addDays(distant, 1));
        expect(strip.hitTestable(), findsOneWidget);
        await tester.drag(dayPages, const Offset(320, 0));
        await tester.pumpAndSettle();
        expect(controller.selected, distant);
        await tester.drag(strip.hitTestable(), const Offset(-320, 0));
        await tester.pumpAndSettle();
        expect(controller.selected, addDays(distant, 7));
        await tester.tap(find.byTooltip('Ещё'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Показать неделю'));
        await tester.pumpAndSettle();
        final grid = find.byKey(const ValueKey('weekly-agenda'));
        expect(grid, findsOneWidget);
        expect(
          find.ancestor(of: grid, matching: find.byType(JournalGroupRow)),
          findsNothing,
          reason: 'Cards belong to individual lessons, not the week viewport.',
        );
        final vertical = tester.widget<SingleChildScrollView>(grid);
        expect(vertical.scrollDirection, Axis.vertical);
        expect(vertical.controller!.position.maxScrollExtent, greaterThan(0));
        await tester.drag(grid, const Offset(0, -180));
        await tester.pumpAndSettle();
        expect(vertical.controller!.offset, greaterThan(0));
        tester.view.physicalSize = const Size(900, 812);
        await tester.pumpAndSettle();
        expect(find.byType(WeekView), findsOneWidget);
        await tester.tap(find.byTooltip('Следующая неделя'));
        await tester.pumpAndSettle();
        tester.view.physicalSize = const Size(360, 812);
        await tester.pumpAndSettle();
        expect(find.byType(WeekView), findsOneWidget);
        await tester.tap(find.byTooltip('Ещё'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Показать день'));
        await tester.pumpAndSettle();
        final selected = addDays(distant, 14);
        expect(controller.selected, selected);
        final dateChip = find
            .descendant(of: strip, matching: find.text('${selected.day}'))
            .hitTestable();
        expect(dateChip, findsOneWidget);
        expect(find.text(longDate(selected)), findsOneWidget);
        await tester.pumpWidget(const SizedBox());
        controller.dispose();
      },
    );
  }

  testWidgets(
    'в узкой неделе сразу виден выбранный выходной без ручной прокрутки',
    (tester) async {
      final sunday = DateTime(2031, 3, 9);
      DateTime? opened;
      await screen(
        tester,
        WeekView(
          refresh: 0,
          selected: sunday,
          onShift: (_) {},
          onOpenDay: (day) => opened = day,
        ),
        width: 360,
        height: 380,
        scroll: false,
      );
      final grid = find.byKey(const ValueKey('weekly-agenda'));
      final scroll = tester.widget<SingleChildScrollView>(grid).controller!;
      expect(scroll.offset, greaterThan(0));
      final day = find
          .byKey(ValueKey('week-date-${ymd(sunday)}'))
          .hitTestable();
      expect(day, findsOneWidget);
      expect(tester.getSize(day).width, greaterThanOrEqualTo(48));
      await tester.tap(day);
      expect(opened, sunday);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'минутный тик ленты не перестраивает пары до фактической границы',
    (tester) async {
      final monday = DateTime(2031, 3, 3);
      store.setBellProfile(
        kBellSat,
        const BellProfile(slots: {2: BellSlot(start: 600, end: 710)}),
      );
      await screen(
        tester,
        WeekView(
          refresh: 0,
          selected: monday,
          onShift: (_) {},
          onOpenDay: (_) {},
        ),
        width: 960,
        scroll: false,
      );
      final state =
          tester.state(find.byType(WeekView)) as VisibleClock<WeekView>;
      Future<void> tick(int minute) async {
        state.onVisibleClock(minskInstant(monday, minute), resumed: false);
        await tester.pump();
      }

      await tick(700);
      final events = find.byWidgetPredicate(
        (w) => w.runtimeType.toString() == '_AgendaLesson',
      );
      final before = events.evaluate().map((e) => e.widget).toList();
      expect(before, isNotEmpty);
      await tick(701);
      final after = events.evaluate().map((e) => e.widget).toList();
      expect(after, hasLength(before.length));
      final changed = [
        for (int i = 0; i < after.length; i++)
          if (!identical(before[i], after[i])) i,
      ];
      // ignore: avoid_print
      print('Week minute replacements: ${changed.length} / ${before.length}');
      expect(changed, isEmpty);
      await tick(780);
      expect(events.first.evaluate().single.widget, isNot(same(before.first)));
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'лента показывает время собственной даты и сохраняет действия пары и дня',
    (tester) async {
      final monday = DateTime(2031, 3, 3);
      store.setBellProfile(
        kBellWeek,
        const BellProfile(slots: {1: BellSlot(start: 480, end: 540)}),
      );
      store.setBellProfile(
        kBellSat,
        const BellProfile(slots: {1: BellSlot(start: 540, end: 600)}),
      );
      for (var i = 0; i < 6; i++) {
        final date = addDays(monday, i);
        store.putSchedule(
          DaySchedule(
            date: date,
            fetchedAt: now,
            group: store.settings.group,
            slots: [
              LessonSlot(
                number: 1,
                entries: [
                  LessonEntry(subject: 'Курс $i', room: '214', teacher: ''),
                ],
              ),
            ],
          ),
        );
      }
      store.saveMark(
        DayMark(id: 'all', date: monday, lesson: 0, label: 'Практика'),
      );
      await screen(
        tester,
        WeekView(
          refresh: 0,
          selected: monday,
          onShift: (_) {},
          onOpenDay: (_) {},
        ),
        width: 960,
        scroll: false,
      );
      final monCell = find.byKey(ValueKey('week-lesson-${ymd(monday)}-1'));
      expect(
        find.descendant(of: monCell, matching: find.text('08:00')),
        findsOneWidget,
      );
      expect(find.text('Практика'), findsOneWidget);
      final sat = addDays(monday, 5);
      final toggle = find.byKey(ValueKey('week-toggle-${ymd(sat)}'));
      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      final satCell = find.byKey(ValueKey('week-lesson-${ymd(sat)}-1'));
      await tester.ensureVisible(satCell);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: satCell, matching: find.text('09:00')),
        findsOneWidget,
      );
      final semantics = tester.ensureSemantics();
      final eventNode = tester.getSemantics(
        find.bySemanticsLabel(RegExp(r'1-я пара, Курс 5,')),
      );
      expect(
        eventNode.getSemanticsData().hasAction(ui.SemanticsAction.tap),
        isTrue,
      );
      eventNode.owner!.performAction(eventNode.id, ui.SemanticsAction.tap);
      await tester.pumpAndSettle();
      semantics.dispose();
      expect(find.text('Добавить отметку по предмету'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'крупный текст в узкой карточке занимает ширину без двух боковых колонок',
    (tester) async {
      const title = 'Информационные технологии в профессиональной деятельности';
      const slot = LessonSlot(
        number: 2,
        entries: [
          LessonEntry(
            subject: title,
            room: 'Лаборатория 2',
            teacher: 'А. А. Примеров',
          ),
        ],
      );
      for (final brightness in Brightness.values) {
        await screen(
          tester,
          LessonCard(slot: slot, date: now, store: store),
          width: 320,
          scale: 2,
          brightness: brightness,
        );
        final action = find.byTooltip('Отметить пропуск');
        final titleBox = tester.getRect(find.text(title));
        expect(
          titleBox.top,
          greaterThanOrEqualTo(tester.getBottomLeft(action).dy),
        );
        expect(titleBox.width, greaterThan(270));
        expect(tester.getSize(action).height, greaterThanOrEqualTo(48));
        expect(find.text('Лаборатория 2 · А. А. Примеров'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    },
  );

  testWidgets(
    'пустой опубликованный день недели отличим от ошибки и доступен нажатием',
    (tester) async {
      final monday = DateTime(2031, 3, 3);
      store.putSchedule(
        DaySchedule(
          date: monday,
          group: store.settings.group,
          fetchedAt: now,
          slots: const [],
        ),
      );
      DateTime? opened;
      await screen(
        tester,
        WeekView(
          refresh: 0,
          selected: monday,
          onShift: (_) {},
          onOpenDay: (d) => opened = d,
        ),
        width: 320,
        scale: 2,
        scroll: false,
      );
      final empty = find.text('Занятий нет');
      expect(empty, findsOneWidget);
      final button = find
          .ancestor(of: empty, matching: find.byType(InkWell))
          .first;
      expect(tester.getSize(button).height, greaterThanOrEqualTo(48));
      await tester.tap(empty);
      expect(opened, monday);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('таймлайн показывает данные подгрупп и все привязанные записи', (
    tester,
  ) async {
    const label = 'Подготовить индивидуальный проект к зачёту';
    store.saveMark(DayMark(id: 'm', date: now, lesson: 2, label: label));
    store.saveAbsence(
      Absence(
        id: 'a',
        date: now,
        lesson: 2,
        subject: 'Физика',
        hours: 1,
        note: 'Справка',
        excused: true,
      ),
    );
    for (var i = 1; i <= 3; i++) {
      store.saveTask(
        Task(
          id: '$i',
          text: 'Упражнение $i',
          due: now,
          date: now,
          lesson: 2,
          homework: i != 3,
          done: i == 2,
        ),
      );
    }
    final timeline = DayTimeline(
      date: now,
      slots: slots,
      store: store,
      now: now,
    );
    await screen(tester, timeline, scale: 1.8);
    for (final text in [
      label,
      'Упражнение 3',
      'Справка',
      '1 ч · по уважительной',
      'ауд. 108',
      'Громов С. Н.',
      '44 мин до конца пары',
      'Перерыв 5 мин · 12:50–12:55',
      'После пары: Перерыв 10 мин · 13:00–13:10',
      'Время звонков не задано',
    ]) {
      expect(find.text(text), findsOneWidget);
    }
    expect(find.bySemanticsLabel(RegExp('Сейчас 12:16')), findsOneWidget);
    await screen(tester, timeline, brightness: Brightness.light);
    await tester.tap(find.text('Высшая математика'));
    await tester.pumpAndSettle();
    expect(find.text('Добавить отметку по предмету'), findsOneWidget);
  });

  testWidgets('главная обновляет расписание при смене группы', (tester) async {
    final day = studyDay();
    for (final group in ['ИС-31', 'ИС-32']) {
      store.putSchedule(
        DaySchedule(
          group: group,
          date: day,
          fetchedAt: day,
          slots: [
            LessonSlot(
              number: kMaxPairs, // Допустимая пара без звонков не зависит от текущего времени.
              entries: [
                LessonEntry(subject: 'Предмет $group', room: '', teacher: ''),
              ],
            ),
          ],
        ),
      );
    }
    await screen(tester, HomePage(onTab: (_) {}, onDay: (_) {}), scroll: false);
    expect(find.text('Предмет ИС-31'), findsWidgets);
    store.setGroup('ИС-32');
    await tester.pumpAndSettle();
    expect(find.text('Предмет ИС-32'), findsWidgets);
    expect(find.text('Предмет ИС-31'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('отметка и пропуск сохраняются с выбранной пары', (tester) async {
    await screen(
      tester,
      DayTimeline(date: now, slots: slots, store: store, now: now),
    );
    await tester.longPress(find.byKey(const ValueKey('pult-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('По уважительной').last);
    await tester.pumpAndSettle();
    expect(store.absenceFor(now, 2)?.excused, isTrue);
    await tester.tap(find.text('Высшая математика').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Добавить отметку по предмету'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('9').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(store.grades.single.value, 9);
    expect(store.grades.single.subject, 'Высшая математика');
  });

  testWidgets(
    'календарь открывает дальнюю дату, обновление запрашивает именно её',
    (tester) async {
      final controller = ScheduleController();
      await screen(tester, SchedulePage(controller: controller), scroll: false);
      final distant = DateTime(2031, 3, 5);
      controller.jumpTo(distant);
      await tester.pumpAndSettle();
      expect(controller.selected, distant);
      await tester.tap(find.byTooltip('Ещё'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Обновить расписание'));
      await tester.pumpAndSettle();
      expect(repo.refreshed, contains(distant));
      await tester.pumpWidget(const SizedBox());
      controller.dispose();
    },
  );

  testWidgets('добавить задание, завершить и отменить прямо из списка', (
    tester,
  ) async {
    await screen(tester, const TasksPage(), scroll: false);
    await tester.ensureVisible(find.text('Задание'));
    await tester.tap(find.text('Задание'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'Решить задачу');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Сохранить'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.text, 'Решить задачу');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Отметить выполненным'));
    await tester.pumpAndSettle();
    expect(store.tasks.single.done, isTrue);
    await tester.tap(find.text('Отменить').last);
    await tester.pumpAndSettle();
    expect(store.tasks.single.done, isFalse);
  });
}
