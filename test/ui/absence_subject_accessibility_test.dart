import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('absence subject gets full readable width at 320dp / 200%', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    const subject = 'Информационные технологии и электронная коммерция';
    store.saveAbsence(
      Absence(id: 'a', subject: subject, date: today(), hours: 2, lesson: 1),
    );
    tester.view.physicalSize = const Size(320, 740);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    for (final brightness in Brightness.values) {
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(brightness),
          theme: AppTheme.themeFor('default', brightness),
          builder: (context, navigator) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: const TextScaler.linear(2),
              disableAnimations: true,
            ),
            child: StoreScope(
              store: store,
              repo: ScheduleRepo(store),
              child: navigator!,
            ),
          ),
          home: const Scaffold(body: AbsencesPage()),
        ),
      );
      await tester.pumpAndSettle();
      final title = find.text(subject);
      final scroll = find.byType(Scrollable).first;
      if (title.evaluate().isEmpty) {
        await tester.scrollUntilVisible(title, 240, scrollable: scroll);
      }
      await tester.ensureVisible(title);
      await tester.pumpAndSettle();
      final total = find.byKey(ValueKey('absence-subject-total-$subject'));
      expect(
        tester.getRect(total).top,
        greaterThan(tester.getRect(title).bottom),
      );
      expect(tester.getSize(title).width, greaterThan(200));
      final paragraph = tester.renderObject<RenderParagraph>(title);
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
