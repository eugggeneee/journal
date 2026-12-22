import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _EmptyScheduleService extends ScheduleService {
  @override
  Future<FetchResult> download(DateTime date) async =>
      const FetchResult(FetchStatus.notPublished);
}

void main() {
  testWidgets('период на всю ширину, капсула и перенос при крупном тексте', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    final repo = ScheduleRepo(store, service: _EmptyScheduleService());
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final todayLabel = 'Сегодня · ${shortDate(studyDay())}';
    final nextWeek = addDays(studyDay(), 8 - studyDay().weekday);
    final nextWeekLabel =
        'Следующая неделя · ${shortDate(nextWeek)} – ${shortDate(addDays(nextWeek, 6))}';

    Future<void> pumpPage(
      double width,
      double scale,
      Brightness brightness,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('default', brightness),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: child!,
          ),
          home: StoreScope(
            store: store,
            repo: repo,
            child: const TeacherSchedulePage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    final pill = find.ancestor(
      of: find.byIcon(Icons.calendar_today_outlined),
      matching: find.byWidgetPredicate((widget) => widget is FilledButton),
    );

    void expectPill(double screenWidth) {
      expect(pill, findsOneWidget);
      expect(tester.getRect(pill).left, closeTo(16, 0.01));
      expect(tester.getSize(pill).width, closeTo(screenWidth - 32, 0.01));
      expect(tester.getSize(pill).height, greaterThanOrEqualTo(48));
      expect(
        find.descendant(
          of: pill,
          matching: find.byWidgetPredicate(
            (widget) => widget is Material && widget.shape is StadiumBorder,
          ),
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    }

    await pumpPage(820, 1, Brightness.light);
    expectPill(820);
    await tester.tap(pill);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Этот день'));
    await tester.pumpAndSettle();
    expect(
      find.descendant(of: pill, matching: find.text(todayLabel)),
      findsOneWidget,
    );

    await pumpPage(320, 2, Brightness.dark);
    expectPill(320);
    final shortHeight = tester.getSize(pill).height;
    await tester.tap(pill);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Следующая неделя'));
    await tester.pumpAndSettle();
    expect(find.text(nextWeekLabel), findsOneWidget);
    expectPill(320);
    expect(tester.getSize(pill).height, greaterThan(shortHeight));
  });
}
