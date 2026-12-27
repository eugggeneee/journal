import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/absences/absence_sheet.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/kit/inputs/pickers.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const single = LessonSlot(
  number: 2,
  entries: [
    LessonEntry(
      subject: 'Информационные технологии и электронная коммерция',
      room: '205',
      teacher: '',
    ),
    LessonEntry(
      subject: 'Прикладное программирование и защита информации',
      room: '206',
      teacher: '',
    ),
  ],
);
const slots = [
  LessonSlot(
    number: 1,
    entries: [LessonEntry(subject: 'История', room: '', teacher: '')],
  ),
  single,
  LessonSlot(
    number: 3,
    entries: [LessonEntry(subject: 'Математика', room: '', teacher: '')],
  ),
  LessonSlot(
    number: 4,
    entries: [LessonEntry(subject: 'Физика', room: '', teacher: '')],
  ),
];

void main() {
  late AppStore store;
  late DateTime date;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('ИС-31');
    date = today();
    store.putSchedule(
      DaySchedule(date: date, group: 'ИС-31', fetchedAt: date, slots: slots),
    );
  });

  tearDown(() => store.dispose());

  Future<void> open(
    WidgetTester tester,
    Future<void> Function(BuildContext) action, {
    Size display = const Size(393, 852),
    double scale = 1,
    Brightness brightness = Brightness.dark,
  }) async {
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = display;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.themeFor('default', brightness),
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
              onPressed: () => action(context),
              child: const Text('Открыть'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Открыть'));
    await tester.pumpAndSettle();
  }

  Future<void> reveal(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    expect(target.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  }

  for (final manual in [true, false]) {
    testWidgets('предмет после смены даты пропуска, ручной выбор $manual', (
      tester,
    ) async {
      final other = addDays(date, -1);
      store.putSchedule(
        DaySchedule(
          date: other,
          group: 'ИС-31',
          fetchedAt: date,
          slots: const [
            LessonSlot(
              number: 1,
              entries: [LessonEntry(subject: 'Химия', room: '', teacher: '')],
            ),
          ],
        ),
      );
      final original = Absence(
        id: 'id',
        date: date,
        lesson: 1,
        subject: manual ? 'Биология' : 'История',
        hours: 2,
      );
      store.saveAbsence(original);
      await open(tester, (context) => showAbsenceForm(context, edit: original));
      await reveal(tester, find.text('Вчера'));
      await tester.tap(find.text('Вчера'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<SubjectPicker>(find.byType(SubjectPicker)).selected,
        manual ? 'Биология' : 'Химия',
      );
      expect(
        find.textContaining('Предмет отличается'),
        manual ? findsOneWidget : findsNothing,
      );
    });
  }

  testWidgets('перенос на занятую пару: отказ, подтверждение и отмена', (
    tester,
  ) async {
    final yesterday = addDays(date, -1);
    final original = Absence(
      id: 'one',
      date: date,
      lesson: 1,
      subject: 'А',
      hours: 2,
      note: 'Исходная',
    );
    final occupied = Absence(
      id: 'two',
      date: yesterday,
      lesson: 1,
      subject: 'Б',
      hours: 1,
      note: 'Существующая',
    );
    store.saveAbsences([original, occupied]);
    await open(tester, (context) => showAbsenceForm(context, edit: original));
    Future<void> tap(String label) async {
      final item = find.text(label);
      await reveal(tester, item);
      await tester.tap(item);
      await tester.pumpAndSettle();
    }

    await tap('Вчера');
    await tap('Готово');
    await tap('Отмена');
    expect(store.absenceFor(date, 1), same(original));
    expect(store.absenceFor(yesterday, 1), same(occupied));
    await tap('Готово');
    await tap('Заменить');
    expect(store.absenceFor(date, 1), isNull);
    expect(store.absenceFor(yesterday, 1)?.note, original.note);
    final snapshots = <int>[];
    store.addListener(() => snapshots.add(store.absences.length));
    await tap('Отменить');
    expect(snapshots, [2]);
    expect(await store.flushData(), isTrue);
    final reopened = await AppStore.load();
    addTearDown(reopened.dispose);
    expect(reopened.absenceFor(date, 1)?.note, original.note);
    expect(reopened.absenceFor(yesterday, 1)?.note, occupied.note);
  });

  testWidgets('обычная форма: причины видны вместе и сохраняют весь день', (
    tester,
  ) async {
    await open(tester, (context) => showAbsenceSheet(context, date: date));
    expect(find.text('Весь день · 4 пары'), findsOneWidget);
    expect(find.text('1 час').hitTestable(), findsOneWidget);
    final reasons = find.byType(ExcuseTile);
    expect(reasons.hitTestable(), findsWidgets);
    for (final (label, excused) in [
      ('Без уважительной', false),
      ('По уважительной', true),
    ]) {
      final labelFinder = find.text(label);
      expect(labelFinder.hitTestable(), findsOneWidget);
      final context = tester.element(labelFinder);
      final tile = find.ancestor(of: labelFinder, matching: reasons);
      final background = find
          .descendant(of: tile, matching: find.byType(Material))
          .first;
      expect(
        tester.widget<Material>(background).color,
        absenceTone(context, excused: excused).bg,
      );
    }
    await tester.tap(find.text('1 час'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Без уважительной'));
    await tester.pumpAndSettle();
    expect(store.absences, hasLength(4));
    expect(
      store.absences.every((entry) => entry.hours == 1 && !entry.excused),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });

  for (final brightness in Brightness.values) {
    testWidgets(
      'пара: длинные предметы и обе причины на 320×410 при 200% ($brightness)',
      (tester) async {
        await open(
          tester,
          (context) => showLessonAbsence(context, date, single),
          display: const Size(320, 410),
          scale: 2,
          brightness: brightness,
        );
        expect(tester.takeException(), isNull);
        final reasons = find.byType(ExcuseTile);
        expect(
          tester.widgetList<ExcuseTile>(reasons).every((tile) => tile.compact),
          isTrue,
        );
        for (final label in ['Без уважительной', 'По уважительной']) {
          final finder = find.text(label);
          await reveal(tester, finder);
          final paragraph = tester.renderObject<RenderParagraph>(finder);
          final phrase = paragraph.text.toPlainText();
          for (final word in RegExp(r'\S+').allMatches(phrase)) {
            expect(
              paragraph.getBoxesForSelection(
                TextSelection(baseOffset: word.start, extentOffset: word.end),
              ),
              hasLength(1),
              reason: '$label: слово не должно распадаться по буквам',
            );
          }
        }
        await tester.tap(find.text('По уважительной'));
        await tester.pumpAndSettle();
        expect(store.absences.single.excused, isTrue);
        expect(store.absences.single.lesson, 2);
      },
    );
  }

  testWidgets(
    'подробная форма сохраняет выбор часов и остаётся доступной с клавиатурой',
    (tester) async {
      await open(
        tester,
        (context) => showLessonAbsence(context, date, slots.first),
        display: const Size(320, 540),
        scale: 2,
      );
      final oneHour = find.text('1 час');
      await reveal(tester, oneHour);
      await tester.tap(oneHour);
      await tester.pumpAndSettle();
      final details = find.text('Подробнее');
      await reveal(tester, details);
      await tester.tap(details);
      await tester.pumpAndSettle();
      expect(find.text('Подробная форма'), findsOneWidget);
      expect(tester.takeException(), isNull);

      final note = find.widgetWithText(TextField, 'Заметка');
      await reveal(tester, note);
      await tester.tap(note);
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);
      await tester.pumpAndSettle();
      await tester.enterText(note, 'Комментарий к пропуску');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();

      final reason = find.text('По уважительной');
      await reveal(tester, reason);
      await tester.tap(reason);
      await tester.pumpAndSettle();
      final save = find.text('Сохранить');
      await reveal(tester, save);
      await tester.tap(save);
      await tester.pumpAndSettle();
      expect(store.absences.single.hours, 1);
      expect(store.absences.single.lesson, 1);
      expect(store.absences.single.subject, 'История');
      expect(store.absences.single.excused, isTrue);
      expect(store.absences.single.note, 'Комментарий к пропуску');
    },
  );
}
