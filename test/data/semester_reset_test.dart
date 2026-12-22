import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2026, 12, 22);
  Grade grade(String id, DateTime date, {String kind = ''}) =>
      Grade(id: id, subject: 'Алгебра', value: 8, date: date, kind: kind);

  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
  });

  test(
    'сохраняет границу и только выбранные удаления одним изменением',
    () async {
      final old = grade('old', DateTime(2025, 12));
      final first = grade('first', DateTime(2026, 9));
      final keep = grade('keep', day);
      final okr = grade('okr', DateTime(2026, 12, 22, 18), kind: 'ОКР');
      final future = grade('future', DateTime(2026, 12, 23));
      store.grades.addAll([old, first, keep, okr, future]);
      store.absences.add(
        Absence(id: 'a', date: day, lesson: 1, subject: 'Алгебра', hours: 2),
      );
      var changes = 0;
      store.addListener(() => changes++);

      expect(store.semesterResetCandidates(day), [first, keep, okr]);
      final undo = store.finishFirstSemester(
        day,
        reset: {old, first, okr, future},
      );
      expect(undo, isNotNull);
      expect(changes, 1);
      expect(store.grades, [old, keep, future]);
      expect(store.absences.single.id, 'a');
      expect(store.semesterOn(day).number, 2);
      expect(store.finishFirstSemester(day, reset: {keep}), isNull);
      expect(changes, 1);
      await store.flushData();
      final loaded = await AppStore.load();
      expect(loaded.grades.map((g) => g.id), ['old', 'keep', 'future']);
      expect(loaded.semesterOn(day).number, 2);

      undo!();
      expect(store.grades, [old, first, keep, okr, future]);
      expect(store.semesterOn(day).number, 1);
      expect(changes, 2);
      undo();
      expect(changes, 2);
      await store.flushData();
      loaded.dispose();
    },
  );

  test(
    'пустой выбор сохраняет всё; каникулы и повторное завершение безопасны',
    () {
      final keep = grade('keep', day);
      store.grades.add(keep);
      expect(
        store.finishFirstSemester(DateTime(2027, 8, 15), reset: {keep}),
        isNull,
      );
      expect(store.endFirstSemester(day), isTrue);
      expect(store.endFirstSemester(day), isFalse);
      expect(store.grades, [keep]);
    },
  );

  test('устаревший выбор и устаревшая отмена не меняют новые данные', () {
    final original = grade('g', day);
    final deleted = grade('d', day);
    store.grades.addAll([original, deleted]);
    final edited = original.copyWith(value: 9);
    store.saveGrade(edited);
    final undo = store.finishFirstSemester(day, reset: {original, deleted})!;
    expect(store.grades, [edited]);
    final newer = deleted.copyWith(note: 'Новая запись');
    store.saveGrade(newer);
    undo();
    expect(store.grades, [edited, newer]);

    final expired = store.finishFirstSemester(day, reset: {edited})!;
    store.reopenFirstSemester(2026);
    expect(store.grades, [newer]);
    store.endFirstSemester(day);
    expired();
    expect(store.grades, [newer]);
    expect(store.semesterOn(day).number, 2);
  });
}
