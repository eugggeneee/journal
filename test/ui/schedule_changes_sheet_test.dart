import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:journal/ui/schedule/day_view.dart';
import 'package:journal/ui/schedule/lesson_card.dart';
import 'package:journal/ui/schedule/schedule_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final date = DateTime(2030, 12, 9);
const changeButton = ValueKey('schedule-changes');

LessonSlot lesson(String room) => LessonSlot(
  number: 1,
  entries: [LessonEntry(subject: 'Математика', room: room, teacher: 'А. Бета')],
);

class _Service extends ScheduleService {
  List<LessonSlot> slots = [lesson('302')];

  @override
  Future<FetchResult> fetch(DateTime date, String group) async =>
      FetchResult(FetchStatus.ok, slots: slots);
}

void main() {
  testWidgets(
    'main page stays current; native cards in frozen sheet are read-only',
    (tester) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(390, 844);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup('6312');
      final service = _Service();
      final repo = ScheduleRepo(store, service: service);
      await tester.pumpWidget(
        StoreScope(
          store: store,
          repo: repo,
          child: MaterialApp(
            home: Scaffold(
              body: DayView(date: date, onJump: (_) {}),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('ауд. 302 · А. Бета'), findsOneWidget);
      expect(find.byKey(changeButton), findsNothing);

      service.slots = [lesson('214')];
      await repo.load(date, force: true);
      await tester.pumpAndSettle();
      expect(find.text('ауд. 214 · А. Бета'), findsOneWidget);
      expect(find.textContaining('Обновлено в '), findsOneWidget);
      expect(find.text('ауд. 302 · А. Бета'), findsNothing);
      await tester.tap(find.byKey(changeButton));
      await tester.pumpAndSettle();
      expect(find.text('Было'), findsOneWidget);
      expect(find.text('Стало'), findsOneWidget);
      final oldCard = find.ancestor(
        of: find.text('ауд. 302 · А. Бета'),
        matching: find.byType(LessonCard),
      );
      expect(tester.widget<LessonCard>(oldCard).readOnly, isTrue);
      await tester.longPress(oldCard);
      await tester.pumpAndSettle();
      expect(store.absences, isEmpty);

      service.slots = [lesson('330')];
      await repo.load(date, force: true);
      await tester.pumpAndSettle();
      expect(find.text('ауд. 302 · А. Бета'), findsOneWidget);
      await tester.tap(find.text('Понятно'));
      await tester.pumpAndSettle();
      expect(find.text('ауд. 330 · А. Бета'), findsOneWidget);
      expect(find.text('ауд. 302 · А. Бета'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final (size, brightness) in const [
    (Size(320, 480), Brightness.light),
    (Size(480, 320), Brightness.dark),
  ]) {
    testWidgets('all removed on compact empty day: $size $brightness', (
      tester,
    ) async {
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = size;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.setGroup('6312');
      final service = _Service();
      final repo = ScheduleRepo(store, service: service);
      await repo.load(date, force: true);
      service.slots = const [];
      await repo.load(date, force: true);
      final controller = ScheduleController();
      await tester.pumpWidget(
        StoreScope(
          store: store,
          repo: repo,
          child: MaterialApp(
            theme: AppTheme.themeFor('auto', brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: const TextScaler.linear(2),
                disableAnimations: true,
              ),
              child: child!,
            ),
            home: Scaffold(
              body: SchedulePage(controller: controller),
              bottomNavigationBar: const SizedBox(height: 56),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      controller.jumpTo(date);
      await tester.pumpAndSettle();
      expect(find.text('Занятий нет'), findsOneWidget);
      expect(find.byType(LessonCard), findsNothing);
      expect(find.byKey(changeButton), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(changeButton));
      await tester.pumpAndSettle();
      final removed = find.text('Было · убрано из расписания');
      await tester.ensureVisible(removed);
      await tester.pumpAndSettle();
      expect(removed, findsOneWidget);
      expect(find.text('Стало'), findsNothing);
      expect(find.text('Понятно'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
