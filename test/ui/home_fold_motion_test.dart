import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/home/home_fold.dart';
import 'package:journal/ui/home/hero_surface.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(super.store, this.response);
  final DayState response;
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async => response;
}

void main() {
  testWidgets(
    'Ответ расписания не сбрасывает ход сворачивания, разворот сохраняет скорость',
    (t) async {
      final spec = ValueNotifier((false, 0));
      const key = ValueKey('presentation');
      Motion.level = 0;
      await t.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<(bool, int)>(
            valueListenable: spec,
            builder: (_, state, _) => HomeFoldScope(
              folded: state.$1,
              child: HomeFold(
                key: ValueKey(state.$2),
                folded: state.$1,
                builder: (open) => Align(
                  alignment: Alignment.topLeft,
                  child: SizedBox(key: key, width: 40, height: 50 + 200 * open),
                ),
              ),
            ),
          ),
        ),
      );
      double height() => t.getSize(find.byKey(key)).height;
      await t.pumpAndSettle();
      expect(height(), 250);
      spec.value = (true, 0);
      await t.pump();
      await t.pump(const Duration(milliseconds: 45));
      final live = height();
      expect(live, inOpenClosedRange(51, 249));
      // Replace the entire card identity just as a scheduled result arrives.
      spec.value = (true, 1);
      await t.pump();
      expect(height(), closeTo(live, .0001));
      spec.value = (false, 1);
      await t.pump();
      expect(height(), closeTo(live, .0001));
      await t.pump(const Duration(milliseconds: 2));
      expect(
        height(),
        lessThan(live),
        reason:
            'Сохраняется направление фактической скорости, не просто позиция',
      );
      for (var k = 0; k < 50; k++) {
        await t.pump(const Duration(milliseconds: 8));
        expect(height(), inInclusiveRange(50, 250));
      }
      await t.pumpAndSettle();
      expect(height(), 250);
      expect(t.hasRunningAnimations, isFalse);
      await t.pumpWidget(const SizedBox.shrink());
      spec.dispose();
    },
  );
  testWidgets('Профиль меняется без скачка шеврона; отключение немедленное', (
    tester,
  ) async {
    final level = ValueNotifier(0);
    final folded = ValueNotifier(false);
    final stable = ValueListenableBuilder<bool>(
      valueListenable: folded,
      builder: (_, closed, _) => HomeFoldScope(
        folded: closed,
        child: const Center(child: HomeFoldChevron(useDownGlyph: false)),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: ValueListenableBuilder<int>(
          valueListenable: level,
          child: stable,
          builder: (_, value, child) =>
              MotionPolicy(level: value, child: child!),
        ),
      ),
    );
    final transforms = find.descendant(
      of: find.byType(HomeFoldChevron),
      matching: find.byType(Transform),
    );
    double scale() =>
        tester.widget<Transform>(transforms.last).transform.storage[0];
    folded.value = true;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 60));
    expect(scale(), greaterThan(1.02));
    final prior = scale();
    level.value = 1;
    await tester.pump();
    expect(scale(), closeTo(prior, .000001));
    await tester.pumpAndSettle();
    expect(scale(), closeTo(1, .000001));
    folded.value = false;
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 45));
    expect(scale(), 1);
    level.value = 2;
    await tester.pump();
    expect(scale(), 1);
    expect(tester.hasRunningAnimations, isFalse);
    await tester.pumpWidget(const SizedBox.shrink());
    level.dispose();
    folded.dispose();
  });
  for (final (status, canAct) in [
    (DayStatus.dayOff, 'Пометка'),
    (DayStatus.offline, 'Повторить'),
    (DayStatus.noGroup, 'Пометка'),
    (DayStatus.archiveUnavailable, ''),
    (DayStatus.notPublished, ''),
    (DayStatus.error, 'Повторить'),
    (DayStatus.ok, ''),
  ]) {
    for (final (width, scale, theme, hz) in [
      (393.0, 1.0, Brightness.dark, 60),
      (320.0, 2.0, Brightness.light, 120),
    ]) {
      testWidgets(
        'Складывание без скачка: ${status.name}, ${width.toInt()} dp / ${hz} Гц',
        (t) async {
          SharedPreferences.setMockInitialValues({});
          final store = await AppStore.load();
          final date = studyDay();
          store.settings
            ..onboarded = true
            ..group = '0000'
            ..autoRefresh = false
            ..followThemeIcon = false
            ..haptics = false;
          final recent = DaySchedule(
            date: date,
            group: '0000',
            fetchedAt: journalNow(),
            slots: const [
              LessonSlot(
                number: 1,
                entries: [
                  LessonEntry(subject: 'История', room: '101', teacher: ''),
                ],
              ),
            ],
          );
          // Always after the last lesson except the first two minutes of a day.
          // For those two minutes the general day fold invariant still applies.
          for (final key in [kBellWeek, kBellSat]) {
            store.setBellProfile(
              key,
              const BellProfile(slots: {1: BellSlot(start: 0, end: 2)}),
            );
          }
          final state = DayState(
            status,
            schedule: status == DayStatus.ok ? recent : null,
          );
          final repo = _LocalRepo(store, state);
          final accessible = ValueNotifier(false);
          Motion.level = 0;
          t.view
            ..devicePixelRatio = 1
            ..physicalSize = Size(width, 940);
          addTearDown(t.view.reset);
          await t.pumpWidget(
            MaterialApp(
              theme: AppTheme.themeFor('default', theme),
              builder: (context, navigator) => ValueListenableBuilder<bool>(
                valueListenable: accessible,
                child: StoreScope(store: store, repo: repo, child: navigator!),
                builder: (context, value, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    accessibleNavigation: value,
                  ),
                  child: child!,
                ),
              ),
              home: Scaffold(
                body: HomePage(onTab: (_) {}, onDay: (_) {}),
              ),
            ),
          );
          await t.pumpAndSettle();
          final hero = find.byType(HeroSurface);
          final size = t.getSize(hero);
          final top = t.getTopLeft(hero);
          final fold = find.byTooltip('Свернуть карточку');
          final unfold = find.byTooltip('Развернуть карточку');
          final anchor = t.getRect(fold);
          final metric = find.byKey(const ValueKey('metric-tile-0'));
          expect(find.descendant(of: hero, matching: metric), findsOneWidget);
          await t.tap(fold);
          await t.pump();
          expect(
            t.getSize(hero),
            size,
            reason: 'Первый кадр не пропускает путь',
          );
          final dt = Duration(microseconds: (1000000 / hz).round());
          for (var i = 0; i < hz ~/ 12; i++) {
            await t.pump(dt);
            expect(t.getTopLeft(hero), top);
            expect(t.getRect(unfold), anchor);
            expect(t.takeException(), isNull);
          }
          final reversing = t.getSize(hero).height;
          expect(reversing, lessThan(size.height - 2));
          if (canAct.isNotEmpty) {
            expect(
              canAct == 'Пометка'
                  ? find.text(canAct)
                  : find.descendant(of: hero, matching: find.text(canAct)),
              findsOneWidget,
            );
          }
          await t.tap(unfold);
          await t.pump();
          expect(t.getSize(hero).height, closeTo(reversing, .01));
          await t.pumpAndSettle();
          expect(t.getSize(hero), size);
          await t.tap(fold);
          await t.pump();
          await t.pump(dt * 3);
          accessible.value = true;
          await t.pump();
          final reducedSize = t.getSize(hero);
          expect(reducedSize.height, lessThan(reversing));
          expect(find.descendant(of: hero, matching: metric), findsNothing);
          expect(metric, findsOneWidget);
          await t.pumpAndSettle();
          expect(t.getSize(hero), reducedSize);
          await t.tap(unfold);
          await t.pump();
          expect(t.getSize(hero), size);
          expect(find.descendant(of: hero, matching: metric), findsOneWidget);
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpAndSettle();
          accessible.dispose();
          await store.flushData();
          store.dispose();
        },
      );
    }
  }
}
