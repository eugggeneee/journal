import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/file_io.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Share extends SharePlatform {
  ShareParams? params;

  @override
  Future<ShareResult> share(ShareParams params) async {
    this.params = params;
    return const ShareResult('ok', ShareResultStatus.success);
  }
}

class _Save extends FilePicker {
  String? savedName;
  Uint8List? savedBytes;
  String? destination;
  bool fail = false;

  @override
  Future<String?> saveFile({
    String? dialogTitle,
    String? fileName,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    Uint8List? bytes,
    bool lockParentWindow = false,
  }) async {
    if (fail) throw StateError('provider unavailable');
    savedName = fileName;
    savedBytes = bytes;
    return destination;
  }
}

void main() {
  testWidgets(
    'iPad: копия .journal открывается как файл с привязкой к строке, только после согласия',
    (tester) async {
      final share = _Share();
      final previous = SharePlatform.instance;
      SharePlatform.instance = share;
      addTearDown(() => SharePlatform.instance = previous);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      addTearDown(store.dispose);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = const Size(1024, 768);
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            child: const DataSettingsPage(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final row = find.text('Сохранить в файл');
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(share.params, isNull);
      expect(
        find.textContaining('В копии есть отметки и личные заметки'),
        findsOneWidget,
      );
      await tester.tap(find.text('Отмена'));
      await tester.pumpAndSettle();
      expect(share.params, isNull);
      await tester.tap(row);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Продолжить'));
      await tester.pumpAndSettle();
      final params = share.params!;
      expect(
        params.sharePositionOrigin?.contains(tester.getCenter(row)),
        isTrue,
      );
      expect(
        params.fileNameOverrides?.single,
        matches(r'^journal-\d{4}-\d{2}-\d{2}\.journal$'),
      );
      expect(params.files!.single.mimeType, FileIo.backupMime);
      expect(await params.files!.single.readAsString(), store.exportJournal());
    },
    variant: TargetPlatformVariant.only(TargetPlatform.iOS),
  );

  testWidgets(
    'Android сохраняет точные байты в выбранный документ и отличает отмену от ошибки',
    (tester) async {
      final save = _Save();
      // The IO plugin is not registered in widget tests.
      FilePicker.platform = save;
      const name = 'учёба.journal';
      const text = 'Journal\nотметки';
      Future<BackupSaveStatus> write() => FileIo.saveBackup(
        name,
        text,
        origin: const Rect.fromLTWH(0, 0, 50, 20),
      );
      expect(await write(), BackupSaveStatus.cancelled);
      save.destination = '/document/user-selected';
      expect(await write(), BackupSaveStatus.saved);
      expect(save.savedName, name);
      expect(utf8.decode(save.savedBytes!), text);
      save.fail = true;
      expect(await write(), BackupSaveStatus.failed);
    },
    variant: TargetPlatformVariant.only(TargetPlatform.android),
  );
}
