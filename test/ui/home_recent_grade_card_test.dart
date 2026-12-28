import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/shell.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/grades/subject_page.dart';
import 'package:journal/ui/home/home_page.dart';
import 'package:journal/ui/home/recent_grade_card.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _boundary = ValueKey('recent-grade-capture');
const _group = ValueKey('home-grades-group');
final _day = today();

class _Repo extends ScheduleRepo {
  _Repo(super.store);

  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}

  @override
  Future<DayState> load(DateTime day, {bool force = false}) async =>
      const DayState(DayStatus.notPublished);
}

Grade _record(
  String id,
  int value,
  String subject, {
  int daysAgo = 0,
  String kind = '',
}) => Grade(
  id: id,
  date: addDays(_day, -daysAgo),
  subject: subject,
  value: value,
  kind: kind,
);

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = '6312'
    ..onboarded = true
    ..themeColor = 'pink'
    ..autoRefresh = false
    ..followThemeIcon = false
    ..haptics = false
    ..motion = 2;
  return store;
}

Future<void> _mount(
  WidgetTester tester,
  AppStore store,
  Brightness theme, {
  Size size = const Size(402, 874),
  double scale = 1,
  TextDirection direction = TextDirection.ltr,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size
    ..padding = const FakeViewPadding(top: 59, bottom: 34)
    ..viewPadding = const FakeViewPadding(top: 59, bottom: 34);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: _boundary,
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.themeFor(
          'pink',
          theme,
        ).copyWith(platform: TargetPlatform.iOS),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: Directionality(
            textDirection: direction,
            child: StoreScope(
              store: store,
              repo: _Repo(store),
              child: navigator!,
            ),
          ),
        ),
        home: const Shell(),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(find.byType(HomePage), findsOneWidget);
}

Finder _grade(String id) => find.byKey(ValueKey('home-recent-grade-$id'));
Finder _color(String id) => find.byKey(ValueKey('home-recent-color-$id'));
Finder _detail(String id) => find.byKey(ValueKey('home-recent-detail-$id'));

Future<void> _reveal(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    final pane = find.byKey(const ValueKey('home-primary-pane'));
    final scroll = find
        .descendant(of: pane, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(target, 220, scrollable: scroll);
  }
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  expect(target.hitTestable(), findsOneWidget);
}

BoxDecoration _decoration(WidgetTester tester, Finder finder) =>
    tester.widget<Ink>(finder).decoration! as BoxDecoration;

void _verify(
  WidgetTester tester,
  Grade grade, {
  bool rtl = false,
  bool normal = true,
  bool stacked = false,
}) {
  final colored = _color(grade.id);
  final details = _detail(grade.id);
  final row = _grade(grade.id);
  expect(colored, findsOneWidget);
  expect(details, findsOneWidget);
  final tone = gradeTone(tester.element(colored), grade.value);
  expect(_decoration(tester, colored).color, tone.bg);
  expect(
    tester
        .widget<Text>(
          find.descendant(of: colored, matching: find.text('${grade.value}')),
        )
        .style
        ?.color,
    tone.fg,
  );
  expect(
    _decoration(tester, details).color,
    journalGroupRow(Theme.of(tester.element(details)).colorScheme),
  );
  final gradeBounds = tester.getRect(colored);
  final detailBounds = tester.getRect(details);
  expect(gradeBounds.height, greaterThanOrEqualTo(60));
  if (stacked) {
    expect(gradeBounds.width, closeTo(detailBounds.width, .1));
    expect(gradeBounds.left, closeTo(detailBounds.left, .1));
    expect(
      detailBounds.top - gradeBounds.bottom,
      closeTo(JournalLayout.groupGap, .1),
    );
  } else {
    expect(gradeBounds.height, closeTo(detailBounds.height, .1));
    expect(gradeBounds.top, closeTo(detailBounds.top, .1));
    if (normal) expect(gradeBounds.width, closeTo(64, .1));
    expect(
      rtl
          ? gradeBounds.left - detailBounds.right
          : detailBounds.left - gradeBounds.right,
      closeTo(JournalLayout.groupGap, .1),
    );
  }
  // This is the single genuine navigation action; there is no second
  // Material background or independent button surrounding the two halves.
  final segments = find.descendant(of: row, matching: find.byType(SegmentCard));
  expect(segments, findsOneWidget);
  expect(tester.widget<SegmentCard>(segments).color, Colors.transparent);
  expect(
    find.descendant(
      of: row,
      matching: find.byIcon(Icons.chevron_right_rounded),
    ),
    findsOneWidget,
  );
  expect(
    find.descendant(of: row, matching: find.text(grade.subject)),
    findsOneWidget,
  );
  expect(
    find.descendant(
      of: row,
      matching: find.text(
        grade.kind.isEmpty ? longDate(grade.date) : grade.kind,
      ),
    ),
    findsOneWidget,
  );
  if (grade.kind.isNotEmpty) {
    expect(
      find.descendant(of: row, matching: find.text(shortDate(grade.date))),
      findsOneWidget,
    );
  }
  expect(tester.takeException(), isNull);
}

Future<void> _capture(WidgetTester tester, String label) async {
  final directory = Platform.environment['JOURNAL_RECENT_GRADE_CAPTURE'];
  if (directory == null) return;
  await tester.runAsync(() async {
    final image = await tester
        .renderObject<RenderRepaintBoundary>(find.byKey(_boundary))
        .toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      Directory(directory).createSync(recursive: true);
      File('$directory/$label.png')
          .writeAsBytesSync(bytes.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  setUpAll(() async {
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });

  for (final theme in Brightness.values) {
    testWidgets('recent grade single and connected group · ${theme.name}', (
      tester,
    ) async {
      final store = await _store();
      final first = _record('first', 10, 'ИстБелГос');
      final second = _record(
        'second',
        8,
        'Математика',
        daysAgo: 1,
        kind: Grade.okrKind,
      );
      final third = _record('third', 5, 'Деловые коммуникации', daysAgo: 2);
      final fourth = _record('old', 2, 'Физика', daysAgo: 3);
      store.saveGrade(first);
      await _mount(tester, store, theme);
      await _reveal(tester, _grade(first.id));
      _verify(tester, first);
      final singleHeight = tester.getSize(_color(first.id)).height;
      expect(singleHeight, inInclusiveRange(60, 68));
      await _capture(tester, '${theme.name}-single');
      // Both halves of the same selected grade lead to its real subject.
      await tester.tap(_color(first.id));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SubjectPage>(find.byType(SubjectPage)).subject,
        first.subject,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await _reveal(tester, _grade(first.id));
      // Ink itself is paint-only. Tap the actual right-side coordinates,
      // which are handled by the single surrounding SegmentCard.
      await tester.tapAt(tester.getCenter(_detail(first.id)));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SubjectPage>(find.byType(SubjectPage)).subject,
        first.subject,
      );
      await tester.pageBack();
      await tester.pumpAndSettle();

      // A reversed insertion order must not affect recency/limit or colors.
      for (final grade in [fourth, third, second]) {
        store.saveGrade(grade);
      }
      await tester.pumpAndSettle();
      await _reveal(tester, _grade(third.id));
      expect(find.byType(HomeRecentGradeCard), findsNWidgets(3));
      expect(_grade(fourth.id), findsNothing);
      final group = find.byKey(_group);
      expect(group, findsOneWidget);
      for (final grade in [first, second, third]) {
        _verify(tester, grade);
      }
      for (final (a, b) in [(first, second), (second, third)]) {
        expect(
          tester.getTopLeft(_color(b.id)).dy -
              tester.getBottomLeft(_color(a.id)).dy,
          closeTo(JournalLayout.groupGap, .1),
        );
      }
      await _capture(tester, '${theme.name}-multiple');

      // One accessible action with a complete date and semantic grade.
      final semantics = tester.ensureSemantics();
      final label =
          'Отметка ${second.value}, ${second.subject}, ${second.kind}, ${longDate(second.date)}';
      final semantic = find.bySemanticsLabel(label);
      expect(semantic, findsOneWidget);
      expect(
        tester
            .getSemantics(semantic)
            .getSemanticsData()
            .hasAction(ui.SemanticsAction.tap),
        isTrue,
      );
      semantics.dispose();
      await _reveal(tester, find.text('Все отметки'));
      await tester.tap(find.text('Все отметки'));
      await tester.pumpAndSettle();
      expect(find.byType(GradesPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await store.flushData();
      store.dispose();
    });
  }

  for (final direction in TextDirection.values) {
    testWidgets(
      'recent grade measured height and date at 320 dp / 200% · ${direction.name}',
      (tester) async {
        final store = await _store();
        final grade = _record(
          'long',
          10,
          'Технология программирования и разработка информационных систем',
          kind: 'Обязательная контрольная работа',
        );
        store.saveGrade(grade);
        await _mount(
          tester,
          store,
          Brightness.dark,
          size: const Size(320, 740),
          scale: 2,
          direction: direction,
        );
        await _reveal(tester, _grade(grade.id));
        _verify(
          tester,
          grade,
          rtl: direction == TextDirection.rtl,
          normal: false,
          stacked: true,
        );
        expect(tester.getSize(_detail(grade.id)).height, greaterThan(100));
        // Grade digit gets a real enlarged visual region; the complete subject
        // and the independent date still exist in the responsive measured card.
        expect(tester.getSize(_color(grade.id)).width, greaterThan(64));
        final subject = find.descendant(
          of: _grade(grade.id),
          matching: find.text(grade.subject),
        );
        expect(tester.getSize(subject).width, greaterThan(250));
        expect(tester.getSize(subject).height, greaterThan(50));
        expect(tester.takeException(), isNull);
        if (direction == TextDirection.ltr)
          await _capture(tester, 'narrow-200-percent');
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
        await store.flushData();
        store.dispose();
      },
    );
  }
}
