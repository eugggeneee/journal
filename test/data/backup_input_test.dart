import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/file_io.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Picker extends FilePicker {
  FilePickerResult? result;
  bool streaming = false;
  bool eagerBytes = false;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = false,
    int compressionQuality = 0,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    streaming = withReadStream;
    eagerBytes = withData;
    return result;
  }

  void select(
    int size,
    Stream<List<int>>? stream, {
    String name = 'local-example.json',
  }) {
    result = FilePickerResult([
      PlatformFile(name: name, size: size, readStream: stream),
    ]);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => FilePicker.platform = _Picker());

  test('выбор возвращает отмену и не запрашивает байты целиком', () async {
    final picker = _Picker();
    final previous = FilePicker.platform;
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);
    final result = await FileIo.pickText(maxBytes: 8);
    expect(result.status, PickTextStatus.cancelled);
    expect(result.text, isNull);
    expect(picker.streaming, isTrue);
    expect(picker.eagerBytes, isFalse);
  });

  test('принимает обе версии файла без учёта регистра, отклоняет чужой суффикс до чтения', () async {
    final picker = _Picker();
    final previous = FilePicker.platform;
    FilePicker.platform = picker;
    addTearDown(() => FilePicker.platform = previous);
    final bytes = utf8.encode('Journal');
    for (final name in ['копия.JOURNAL', 'копия.json']) {
      picker.select(bytes.length, Stream.value(bytes), name: name);
      expect(
        (await FileIo.pickText(maxBytes: 16)).status,
        PickTextStatus.selected,
      );
    }
    var read = false;
    Stream<List<int>> data() async* {
      read = true;
      yield bytes;
    }

    picker.select(0, data(), name: 'копия.journal.txt');
    expect(
      (await FileIo.pickText(maxBytes: 16)).status,
      PickTextStatus.wrongType,
    );
    expect(read, isFalse);
  });

  test(
    'проверяет метаданные и ограничивает фактическое чтение потока',
    () async {
      final picker = _Picker();
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      var subscribed = false;
      var readBeyondLimit = false;
      Stream<List<int>> chunks() async* {
        subscribed = true;
        yield utf8.encode('тест');
        yield utf8.encode('а');
        readBeyondLimit = true;
        yield utf8.encode('б');
      }

      picker.select(10, chunks());
      expect(
        (await FileIo.pickText(maxBytes: 8)).status,
        PickTextStatus.tooLarge,
      );
      expect(subscribed, isFalse);
      picker.select(0, chunks()); // Метаданные отсутствуют.
      expect(
        (await FileIo.pickText(maxBytes: 8)).status,
        PickTextStatus.tooLarge,
      );
      expect(subscribed, isTrue);
      expect(readBeyondLimit, isFalse);
    },
  );

  test(
    'принимает корректный UTF-8 на границе и различает ошибку чтения',
    () async {
      final picker = _Picker();
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      final bytes = utf8.encode('тест');
      picker.select(
        bytes.length,
        Stream.fromIterable([bytes.sublist(0, 3), bytes.sublist(3)]),
      );
      expect(await FileIo.pickText(maxBytes: 8), (
        status: PickTextStatus.selected,
        text: 'тест',
      ));
      picker.select(bytes.length, Stream.value(bytes.sublist(0, 3)));
      expect(
        (await FileIo.pickText(maxBytes: 8)).status,
        PickTextStatus.unreadable,
      );
      picker.select(0, null);
      expect(
        (await FileIo.pickText(maxBytes: 8)).status,
        PickTextStatus.unreadable,
      );
    },
  );

  testWidgets(
    'отмена, превышение лимита и ошибка чтения различаются в настройках',
    (tester) async {
      final picker = _Picker();
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            child: const DataSettingsPage(),
          ),
        ),
      );
      final row = find.text('Восстановить из файла');
      Future<void> tap() async {
        await tester.tap(row);
        await tester.pumpAndSettle();
      }

      expect(find.textContaining('буфер'), findsNothing);
      expect(find.text('Сохранить в файл'), findsOneWidget);
      await tap();
      expect(find.text('Восстановить данные?'), findsNothing);
      expect(find.text('Не удалось прочитать файл'), findsNothing);
      picker.select(AppStore.maxBackupInputBytes + 1, null);
      await tap();
      expect(find.text('Копия слишком большая'), findsOneWidget);
      Navigator.of(tester.element(find.text('Копия слишком большая'))).pop();
      await tester.pumpAndSettle();
      picker.select(0, null);
      await tap();
      expect(find.text('Не удалось прочитать файл'), findsOneWidget);
      expect(find.text('Восстановить данные?'), findsNothing);
    },
  );

  for (final legacy in [false, true]) {
    final extension = legacy ? 'json' : 'journal';
    testWidgets('импорт .$extension меняет данные только после согласия', (
      tester,
    ) async {
      final picker = _Picker();
      final previous = FilePicker.platform;
      FilePicker.platform = picker;
      addTearDown(() => FilePicker.platform = previous);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      final date = DateTime(2026, 12, 21);
      store.saveGrade(
        Grade(id: 'from-file', subject: 'Алгебра', value: 8, date: date),
      );
      final payload = utf8.encode(
        legacy ? store.exportJson() : store.exportJournal(),
      );
      store.saveGrade(
        Grade(id: 'local', subject: 'Алгебра', value: 5, date: date),
      );
      await store.flushData();
      await tester.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            child: const DataSettingsPage(),
          ),
        ),
      );
      Future<void> pick() async {
        picker.select(
          payload.length,
          Stream.value(payload),
          name: 'копия.$extension',
        );
        await tester.tap(find.text('Восстановить из файла'));
        await tester.pumpAndSettle();
        expect(find.text('Восстановить данные?'), findsOneWidget);
        expect(store.grades.map((g) => g.id), contains('local'));
      }

      await pick();
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(store.grades, hasLength(2));
      await pick();
      await tester.tap(find.text('Восстановить'));
      await tester.pumpAndSettle();
      expect(store.grades.map((g) => g.id), ['from-file']);
      final reopened = await AppStore.load();
      addTearDown(reopened.dispose);
      expect(reopened.grades.map((g) => g.id), ['from-file']);
    });
  }

  test('лимит учитывает байты UTF-8, не длину кодовых единиц', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    final n = AppStore.maxBackupInputBytes ~/ 2;
    final atLimit = 'я' * n;
    expect(AppStore.exceedsBackupInputLimit(atLimit), isFalse);
    final before = store.exportJson();
    expect(store.importJson('${atLimit}я'), contains('больше'));
    expect(store.exportJson(), before);
  });

  test('строгий импорт не применяет конфликтующие записи частично', () async {
    SharedPreferences.setMockInitialValues({});
    final store = await AppStore.load();
    addTearDown(store.dispose);
    final day = DateTime(2026, 11, 18);
    store.saveGrade(
      Grade(id: 'original', subject: 'Алгебра', value: 8, date: day),
    );
    final before = store.exportJson();
    final grade = Grade(
      id: 'example',
      subject: 'Геометрия',
      value: 7,
      date: day,
    );
    Absence absence(String id, int lesson) => Absence(
      id: id,
      date: day,
      lesson: lesson,
      subject: 'История',
      hours: 2,
    );
    DayMark mark(String id) =>
        DayMark(id: id, date: day, lesson: 0, label: 'Практика');
    final task = Task(id: 'example', text: 'Страница 7', due: day);
    for (final (key, entries) in [
      ('grades', [grade.toJson(), grade.copyWith(value: 9).toJson()]),
      (
        'absences',
        [absence('example', 1).toJson(), absence('example', 2).toJson()],
      ),
      (
        'absences',
        [absence('example', 1).toJson(), absence('second', 1).toJson()],
      ),
      ('marks', [mark('example').toJson(), mark('second').toJson()]),
      ('tasks', [task.toJson(), task.copyWith(done: true).toJson()]),
    ]) {
      final result = store.importJson(
        jsonEncode(store.exportMap()..[key] = entries),
      );
      expect(result, contains('повторяющиеся записи'));
      expect(store.exportJson(), before);
    }
    final valid = store.exportMap()
      ..['grades'] = [grade.toJson()]
      ..['absences'] = [
        absence('example', 0).toJson(),
        absence('second', 0).toJson(),
      ]
      ..['tasks'] = [task.toJson()];
    expect(store.importJson(jsonEncode(valid)), isNull);
    expect(store.grades.single.id, 'example');
    expect(store.absences, hasLength(2));
    expect(store.tasks.single.id, 'example');
  });
}
