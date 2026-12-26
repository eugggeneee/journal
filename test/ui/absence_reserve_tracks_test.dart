import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/limits.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/absences/absence_limit.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Finder _row(String id) => find.byKey(ValueKey('reserve-$id'));
Finder _fill(String id) => find.byKey(ValueKey('reserve-fill-$id'));

double _value(WidgetTester tester, String id) =>
    tester.widget<ReserveGauge>(_fill(id)).fraction;

void main() {
  testWidgets('Изменение числа часов не перезапускает то же предупреждение', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final period = semesterFor(today(), {});
    Widget app(int month) => MaterialApp(
      builder: (_, navigator) => StoreScope(
        store: store,
        repo: ScheduleRepo(store),
        child: navigator!,
      ),
      home: Scaffold(
        body: LimitBanners(
          monthHours: month,
          semesterHours: 0,
          semester: period,
        ),
      ),
    );
    await tester.pumpWidget(app(10));
    await tester.pumpAndSettle();
    final title = find.text('Лимит месяца');
    final original = tester.element(title);
    await tester.pumpWidget(app(12));
    expect(title, findsOneWidget);
    expect(tester.element(title), same(original));
    expect(find.textContaining('12 часов'), findsOneWidget);
    expect(find.textContaining('Набрано 10'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    store.dispose();
  });

  testWidgets('Шеврон семестра отражается ровно один раз в RTL', (
    tester,
  ) async {
    var taps = 0;
    for (final direction in TextDirection.values) {
      for (final theme in Brightness.values) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('auto', theme),
            home: Directionality(
              textDirection: direction,
              child: Scaffold(
                body: LimitCounters(
                  monthHours: 4,
                  semesterHours: 16,
                  semester: semesterFor(today(), {}),
                  onSemesterTap: () => taps++,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final arrow = find.descendant(
          of: _row('semester'),
          matching: find.byIcon(Icons.chevron_right_rounded),
        );
        expect(arrow, findsOneWidget);
        expect(tester.widget<Icon>(arrow).icon!.matchTextDirection, isTrue);
        expect(Directionality.of(tester.element(arrow)), direction);
        expect(
          find.descendant(
            of: _row('month'),
            matching: find.byIcon(Icons.chevron_right_rounded),
          ),
          findsNothing,
        );
        await tester.tap(arrow);
        await tester.pumpAndSettle();
      }
    }
    expect(taps, 4);
  });

  testWidgets('вкладка Пропуски: кольца и карточка семестра в двух темах', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(402, 874);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final (mode, brightness) in [
      (1, Brightness.light),
      (2, Brightness.dark),
    ]) {
      SharedPreferences.setMockInitialValues({
        'release.checked': DateTime.now().millisecondsSinceEpoch,
      });
      final store = await AppStore.load();
      store.settings
        ..group = '6312'
        ..onboarded = true
        ..followThemeIcon = false
        ..autoRefresh = false
        ..haptics = false
        ..themeMode = mode
        ..motion = 2;
      for (final (key, hours, excused) in [
        ('one', 4, false),
        ('two', 2, true),
      ]) {
        store.saveAbsence(
          Absence(
            id: key,
            date: today(),
            lesson: key == 'one' ? 1 : 2,
            subject: 'Алгебра',
            hours: hours,
            excused: excused,
          ),
        );
      }
      await tester.pumpWidget(
        JournalApp(store: store, repo: ScheduleRepo(store)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(NavigationDestination, 'Пропуски'));
      await tester.pumpAndSettle();
      final monthly = _row('month');
      expect(Theme.of(tester.element(monthly)).brightness, brightness);
      expect(find.text('Запас часов'), findsOneWidget);
      final hero = find.byKey(const ValueKey('reserve-hero'));
      expect(
        tester.widget<SegmentCard>(hero).borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(40),
          bottom: Radius.circular(8),
        ),
      );
      final clip = find.descendant(of: hero, matching: find.byType(ClipRRect));
      expect(
        tester.widget<ClipRRect>(clip.first).borderRadius,
        const BorderRadius.vertical(
          top: Radius.circular(40),
          bottom: Radius.circular(8),
        ),
      );
      expect(
        find.descendant(of: monthly, matching: find.text('4 из 10 ч')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: monthly, matching: find.text('6 ч')),
        findsOneWidget,
      );
      expect(_value(tester, 'month'), .6);
      expect(tester.widget<Semantics>(monthly).properties.button, isFalse);
      final semester = _row('semester');
      final semesterSemantics = tester.widget<Semantics>(semester).properties;
      expect(semesterSemantics.button, isTrue);
      expect(semesterSemantics.label, contains('За семестр'));
      expect(semesterSemantics.onTap, isNotNull);
      final period = store.semesterOn(today());
      final expected = period.upcoming ? 72 : 68;
      expect(_value(tester, 'semester'), expected / 72);
      expect(tester.getSize(_fill('month')), tester.getSize(_fill('semester')));
      expect(
        tester.getCenter(_fill('month')).dy,
        closeTo(tester.getCenter(_fill('semester')).dy, .01),
      );
      await tester.tap(
        find.descendant(of: semester, matching: find.text('За семестр')),
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(BottomSheet),
          matching: find.text(period.title),
        ),
        findsOneWidget,
      );
      expect(find.text('Настройки семестра'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      store.dispose();
    }
  });

  testWidgets('320×480, 200%: остаток, превышение и действие не обрезаются', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(brightness),
          theme: AppTheme.themeFor('auto', brightness),
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: navigator!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: LimitCounters(
                monthHours: 7,
                semesterHours: 75,
                semester: semesterFor(today(), {}),
                onSemesterTap: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Близко к лимиту'), findsOneWidget);
      expect(find.text('Превышено на 3 часа'), findsOneWidget);
      expect(find.text('3 ч'), findsOneWidget);
      expect(find.text('0 ч'), findsOneWidget);
      expect(find.text('7 из 10 ч'), findsOneWidget);
      expect(find.text('75 из 72 ч'), findsOneWidget);
      expect(_value(tester, 'month'), .3);
      expect(_value(tester, 'semester'), 0);
      expect(
        find.ancestor(
          of: _fill('month'),
          // The beta.22 card wrapper can retain a zero-duration press
          // controller. This assertion targets the gauge's own transition.
          matching: find.byKey(
            const ValueKey('reserve-fraction-transition-month'),
          ),
        ),
        findsNothing,
      );
      final termTitle = find.text('За семестр');
      await tester.ensureVisible(termTitle);
      await tester.pumpAndSettle();
      expect(termTitle.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets(
    'кольцо заполняется плавно, выключенный режим ставит итог сразу',
    (tester) async {
      final original = Motion.level;
      Motion.level = 0;
      addTearDown(() => Motion.level = original);
      Widget screen(int h, {bool reduced = false}) => MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.light),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
          child: navigator!,
        ),
        home: Scaffold(
          body: LimitCounters(
            monthHours: h,
            semesterHours: 16,
            semester: semesterFor(today(), {}),
            onSemesterTap: () {},
          ),
        ),
      );
      await tester.pumpWidget(screen(4));
      expect(_value(tester, 'month'), 0);
      await tester.pump(const Duration(milliseconds: 150));
      expect(_value(tester, 'month'), inExclusiveRange(0, .6));
      await tester.pumpAndSettle();
      expect(_value(tester, 'month'), .6);
      await tester.pumpWidget(screen(8, reduced: true));
      expect(_value(tester, 'month'), .2);
      // Re-enabling motion must not refill an already visible reserve from 0.
      await tester.pumpWidget(screen(8));
      expect(_value(tester, 'month'), .2);
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'кольцо показывает только запас: нет пропусков, предел и превышение',
    (tester) async {
      for (final (hours, fraction) in [
        (0, 1.0),
        (7, .3),
        (10, 0.0),
        (13, 0.0),
      ]) {
        await tester.pumpWidget(
          MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(disableAnimations: true),
              child: Scaffold(
                body: LimitCounters(
                  monthHours: hours,
                  semesterHours: hours,
                  semester: semesterFor(today(), {}),
                  onSemesterTap: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(_value(tester, 'month'), fraction);
        expect(tester.takeException(), isNull);
      }
    },
  );
}
