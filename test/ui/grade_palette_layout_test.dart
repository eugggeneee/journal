import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/grade_sheet.dart';
import 'package:journal/ui/grades/grades_page.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

double _contrast(Color a, Color b) {
  final levels = [a.computeLuminance(), b.computeLuminance()]..sort();
  return (levels.last + .05) / (levels.first + .05);
}

double _warmHue(Color color) {
  final hue = HSLColor.fromColor(color).hue;
  return hue > 300 ? hue - 360 : hue;
}

void main() {
  testWidgets('Красно-зелёная шкала с контрастом', (tester) async {
    for (final brightness in Brightness.values) {
      for (final theme in AppPalette.choices) {
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor(theme.id, brightness),
            home: Builder(
              builder: (context) {
                final backgrounds = <Color>{};
                final highlights = <Color>{};
                final hues = <double>[];
                final accentHues = <double>[];
                final chartHues = <double>[];
                for (var n = 1; n <= 10; n++) {
                  final tone = gradeTone(context, n);
                  final highlight = gradeAccent(context, n);
                  final chart = gradeChartFill(context, n);
                  hues.add(_warmHue(tone.bg));
                  accentHues.add(_warmHue(highlight));
                  chartHues.add(_warmHue(chart));
                  final variant = '${theme.id} / $brightness / $n';
                  expect(backgrounds.add(tone.bg), isTrue, reason: variant);
                  expect(highlights.add(highlight), isTrue, reason: variant);
                  expect(
                    _contrast(tone.fg, tone.bg),
                    greaterThanOrEqualTo(4.5),
                    reason: variant,
                  );
                  expect(
                    _contrast(onColorFor(highlight), highlight),
                    greaterThanOrEqualTo(4.5),
                    reason: variant,
                  );
                  expect(
                    _contrast(highlight, tone.bg),
                    greaterThanOrEqualTo(3),
                    reason: variant,
                  );
                  expect(
                    _contrast(chart, context.cs.primaryContainer),
                    greaterThanOrEqualTo(3),
                    reason: variant,
                  );
                }
                for (final ramp in [hues, accentHues, chartHues]) {
                  final reason = '${theme.id} / $brightness: $ramp';
                  expect(ramp.first, inInclusiveRange(-20, 10), reason: reason);
                  expect(ramp[3], inInclusiveRange(32, 54), reason: reason);
                  expect(ramp[5], inInclusiveRange(60, 82), reason: reason);
                  expect(ramp.last, inInclusiveRange(125, 170), reason: reason);
                  for (var i = 1; i < ramp.length; i++) {
                    expect(
                      ramp[i] - ramp[i - 1],
                      inInclusiveRange(8, 34),
                      reason: reason,
                    );
                  }
                }
                for (final (excused, n) in [(false, 1), (true, 10)]) {
                  final mark = gradeTone(context, n);
                  final absence = absenceTone(context, excused: excused);
                  expect(absence.bg, mark.bg);
                  expect(absence.fg, mark.fg);
                  expect(
                    absenceAccent(context, excused: excused),
                    gradeAccent(context, n),
                  );
                }
                return const SizedBox.shrink();
              },
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('десятка в журнале остаётся одним цветным числом на 200%', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 520);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final grade = Grade(
      id: 'grade-10',
      subject: 'Алгебра',
      value: 10,
      date: today(),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('auto', Brightness.dark),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: const TextScaler.linear(2),
            disableAnimations: true,
          ),
          child: navigator!,
        ),
        home: Scaffold(
          body: GradeTile(grade: grade, store: store, index: 0, count: 1),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final badge = find.byType(CookieIcon);
    final number = find.text('10');
    final context = tester.element(badge);
    expect(tester.widget<CookieIcon>(badge).bg, gradeTone(context, 10).bg);
    expect(tester.widget<Text>(number).style?.color, gradeTone(context, 10).fg);
    expect(
      tester.renderObject<RenderParagraph>(number).didExceedMaxLines,
      isFalse,
    );
    expect(find.bySemanticsLabel(RegExp('Отметка 10')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('действия формы видимы без переноса букв, сохраняют отметки', (
    tester,
  ) async {
    addTearDown(tester.view.reset);
    tester.view.devicePixelRatio = 1;
    for (final (size, scale, keyboard, mode) in [
      (const Size(393, 852), 1.0, 0.0, Brightness.dark),
      (const Size(320, 568), 2.0, 0.0, Brightness.light),
      (const Size(320, 520), 2.0, 240.0, Brightness.dark),
      (const Size(320, 430), 2.0, 250.0, Brightness.dark),
    ]) {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      tester.view.physicalSize = size;
      tester.view.resetViewInsets();
      await tester.pumpWidget(
        MaterialApp(
          key: UniqueKey(),
          theme: AppTheme.themeFor('auto', mode),
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(scale),
              disableAnimations: true,
            ),
            child: StoreScope(
              store: store,
              repo: ScheduleRepo(store),
              child: navigator!,
            ),
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showGradeSheet(context, subject: 'Алгебра'),
                child: const Text('Открыть форму'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть форму'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = FakeViewPadding(bottom: keyboard);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: '$size / $scale');

      Future<void> tapActual(Finder finder) async {
        await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
        await tester.pumpAndSettle();
        expect(
          finder.hitTestable(),
          findsOneWidget,
          reason: '$size / $scale / клавиатура $keyboard: $finder',
        );
        await tester.tap(finder);
        await tester.pumpAndSettle();
      }

      Finder choice(int value) => find.byWidgetPredicate(
        (widget) => widget is ChoiceSquare && widget.label == '$value',
        description: 'клавиша отметки $value',
      );

      await tapActual(choice(8));
      await tapActual(find.text('Вчера'));
      final another = find.text('Ещё одну');
      final save = find.text('Сохранить');
      for (final label in [another, save]) {
        final text = tester.widget<Text>(label);
        expect(text.softWrap, isFalse);
        expect(text.maxLines, 1);
        expect(
          tester.renderObject<RenderParagraph>(label).didExceedMaxLines,
          isFalse,
        );
      }

      await tapActual(another);
      expect(store.grades.single.value, 8);
      expect(sameDay(store.grades.single.date, addDays(today(), -1)), isTrue);
      expect(find.text('Добавлено подряд: 1'), findsOneWidget);

      await tapActual(choice(9));
      await tapActual(save);
      expect(store.grades.map((grade) => grade.value), containsAll([8, 9]));
      expect(tester.takeException(), isNull, reason: '$size / $scale');
      tester.view.resetViewInsets();
    }
  });
}
