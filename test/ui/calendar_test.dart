import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/absences/absence_heatmap.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets(
    'выбор периода: два нажатия задают диапазон, «Готово» возвращает его',
    (tester) async {
      DateTimeRange? result;
      final t = today();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async => result = await showRangePicker(
                    context,
                    initial: DateTimeRange(start: t, end: t),
                    title: 'Период расписания',
                  ),
                  child: const Text('Открыть'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Открыть'));
      await tester.pumpAndSettle();
      expect(find.text('Период расписания'), findsOneWidget);

      final next = addDays(t, 1);
      await tester.tap(
        find.bySemanticsLabel('Сегодня, ${longDate(t)}, выбрано'),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.bySemanticsLabel(longDate(next)));
      await tester.pumpAndSettle();
      expect(find.text('2 дня'), findsOneWidget);

      await tester.tap(find.text('Готово'));
      await tester.pumpAndSettle();
      expect(result, isNotNull);
      expect(sameDay(result!.start, t), isTrue);
      expect(sameDay(result!.end, next), isTrue);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('выбор даты в шторке возвращает выбранный день', (tester) async {
    DateTime? picked;
    final t = today();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: FilledButton(
                onPressed: () async => picked = await showDayPicker(context, t),
                child: const Text('Открыть'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите дату'), findsOneWidget);
    await tester.tap(find.text('Готово'));
    await tester.pumpAndSettle();
    expect(picked == null ? null : sameDay(picked!, t), isTrue);
  });

  testWidgets(
    'шторка: прокручиваемая область доходит до нижнего края, безопасная зона остаётся внутри',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(390, 600),
              padding: EdgeInsets.only(bottom: 34),
              viewPadding: EdgeInsets.only(bottom: 34),
            ),
            child: Material(
              child: SizedBox(
                height: 600,
                child: SheetScaffold(
                  title: 'Преподаватель',
                  fill: true,
                  children: [
                    for (var i = 0; i < 40; i++)
                      SizedBox(height: 48, child: Text('Строка $i')),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final sheet = tester.getRect(find.byType(SheetScaffold));
      final scroll = tester.getRect(find.byType(SingleChildScrollView));
      expect(
        scroll.bottom,
        sheet.bottom,
        reason: 'список не должен обрываться выше края экрана',
      );
      await tester.drag(
        find.byType(SingleChildScrollView),
        const Offset(0, -5000),
      );
      await tester.pumpAndSettle();
      final last = tester.getRect(find.text('Строка 39'));
      expect(
        last.bottom,
        lessThanOrEqualTo(sheet.bottom - 34),
        reason: 'последняя строка остановилась над индикатором жеста',
      );
    },
  );

  testWidgets('календарь пропусков листает месяцы и не уходит в будущее', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final now = journalNow();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(child: AbsenceHeatmap(store: store)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text(monthYear(DateTime(now.year, now.month))), findsOneWidget);
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right_rounded),
          )
          .onPressed,
      isNull,
    );
    await tester.tap(
      find.widgetWithIcon(IconButton, Icons.chevron_left_rounded),
    );
    await tester.pumpAndSettle();
    expect(
      find.text(monthYear(DateTime(now.year, now.month - 1))),
      findsOneWidget,
    );
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right_rounded),
          )
          .onPressed,
      isNotNull,
    );
    expect(tester.takeException(), isNull);
  });
}
