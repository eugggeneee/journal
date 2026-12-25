import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

Future<void> _open(
  WidgetTester tester, {
  required Brightness brightness,
  required Size size,
  required void Function(BuildContext) action,
  double scale = 1,
}) async {
  tester.view
    ..devicePixelRatio = 1
    ..physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.themeFor(AppPalette.auto, brightness),
      builder: (context, navigator) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: navigator!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => FilledButton(
            onPressed: () => action(context),
            child: const Text('Открыть'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Открыть'));
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

double _contrast(Color a, Color b) {
  final x = a.computeLuminance() + .05;
  final y = b.computeLuminance() + .05;
  return x > y ? x / y : y / x;
}

void main() {
  for (final brightness in Brightness.values) {
    test('solid modal and time-picker color pairs: $brightness', () {
      final theme = AppTheme.themeFor(AppPalette.auto, brightness);
      final cs = theme.colorScheme;
      final sheet = theme.bottomSheetTheme;
      final dialog = theme.dialogTheme;
      final time = theme.timePickerTheme;
      final popup = theme.popupMenuTheme;
      expect(popup.color, cs.surfaceContainerHigh);
      expect(popup.color!.a, 1);
      expect((popup.shape! as RoundedRectangleBorder).side, BorderSide.none);
      expect(sheet.modalBackgroundColor, cs.surfaceContainerLow);
      expect(dialog.backgroundColor, cs.surfaceContainerHigh);
      expect(time.backgroundColor, cs.surfaceContainerHigh);
      for (final color in [
        sheet.modalBackgroundColor!,
        dialog.backgroundColor!,
        time.backgroundColor!,
        time.dialBackgroundColor!,
      ]) {
        expect(color.a, 1);
      }
      expect((sheet.shape! as RoundedRectangleBorder).side, BorderSide.none);
      expect((dialog.shape! as RoundedRectangleBorder).side, BorderSide.none);
      expect((time.shape! as RoundedRectangleBorder).side, BorderSide.none);
      expect(time.dayPeriodBorderSide, BorderSide.none);
      final valueFill = time.hourMinuteColor! as WidgetStateColor;
      final valueInk = time.hourMinuteTextColor! as WidgetStateColor;
      for (final states in <Set<WidgetState>>[
        {},
        {WidgetState.selected},
      ]) {
        expect(valueFill.resolve(states).a, 1);
        expect(
          _contrast(valueFill.resolve(states), valueInk.resolve(states)),
          greaterThanOrEqualTo(4.5),
        );
      }
      expect(time.hourMinuteTextStyle!.fontSize, lessThan(60));
      expect(sheet.modalBarrierColor, dialog.barrierColor);
    });

    for (final size in [const Size(320, 640), const Size(1024, 800)]) {
      testWidgets(
        'adaptive sheet remains opaque and retains draft: $brightness / $size',
        (tester) async {
          String? result;
          await _open(
            tester,
            brightness: brightness,
            size: size,
            scale: 2,
            action: (context) async {
              result = await showAdaptiveSheet<String>(
                context,
                (context) => SheetScaffold(
                  title: 'Проверка',
                  children: const [TextField()],
                  footer: Builder(
                    builder: (context) => FilledButton(
                      onPressed: () => Navigator.pop(context, 'Готово'),
                      child: const Text('Готово'),
                    ),
                  ),
                ),
              );
            },
          );
          final field = find.byType(TextField);
          final innerTheme = Theme.of(tester.element(field));
          expect(
            innerTheme.inputDecorationTheme.fillColor,
            innerTheme.colorScheme.surfaceContainerHighest,
          );
          expect(
            ModalRoute.of(tester.element(field))!.transitionDuration,
            Duration.zero,
          );
          await tester.enterText(field, 'Черновик');
          await tester.pumpAndSettle();
          expect(find.text('Черновик'), findsOneWidget);
          final done = find.text('Готово');
          expect(done.hitTestable(), findsOneWidget);
          await tester.tap(done);
          await tester.pumpAndSettle();
          expect(result, 'Готово');
          expect(tester.takeException(), isNull);
        },
      );
    }

    testWidgets('time picker respects 24h and reduced-motion: $brightness', (
      tester,
    ) async {
      int? result;
      await _open(
        tester,
        brightness: brightness,
        size: const Size(390, 844),
        action: (context) async {
          result = await pickMinutes(
            context,
            14 * 60 + 35,
            help: 'Начало пары',
          );
        },
      );
      final picker = find.byType(TimePickerDialog);
      final element = tester.element(picker);
      expect(MediaQuery.of(element).alwaysUse24HourFormat, isTrue);
      expect(ModalRoute.of(element)!.transitionDuration, Duration.zero);
      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(result, 14 * 60 + 35);
      expect(tester.takeException(), isNull);
    });

    testWidgets('today preserves the original functional ring: $brightness', (
      tester,
    ) async {
      final date = today();
      final theme = AppTheme.themeFor(AppPalette.auto, brightness);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: CalendarDayCell(
              date: date,
              isToday: true,
              inBand: true,
              onTap: () {},
            ),
          ),
        ),
      );
      final markers = tester
          .widgetList<DecoratedBox>(
            find.descendant(
              of: find.byType(CalendarDayCell),
              matching: find.byType(DecoratedBox),
            ),
          )
          .map((box) => box.decoration)
          .whereType<BoxDecoration>();
      expect(
        markers.any(
          (d) =>
              d.shape == BoxShape.circle &&
              d.color == null &&
              d.border ==
                  Border.all(
                    color: theme.colorScheme.onPrimaryContainer,
                    width: 1.5,
                  ),
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });
  }
}
