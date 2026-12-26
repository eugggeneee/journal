import 'dart:async';
import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:journal/ui/settings/settings_loading.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
// ignore: depend_on_referenced_packages
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

class _WaitingGroups extends ScheduleService {
  final response = Completer<({List<String> groups, bool offline})>();
  @override
  Future<({List<String> groups, bool offline})> listGroups() => response.future;
}

class _PausedBackup extends InMemorySharedPreferencesStore {
  _PausedBackup() : super.empty();
  final hold = Completer<void>();
  bool armed = false;
  @override
  Future<bool> setValue(String type, String key, Object value) async {
    if (key == 'flutter.journal.restore.undo.v1') {
      armed = true;
      await hold.future;
    }
    return super.setValue(type, key, value);
  }
}

class _BackupFile extends FilePicker {
  _BackupFile(this.text);
  final String text;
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
    final bytes = utf8.encode(text);
    return FilePickerResult([
      PlatformFile(
        name: 'copy.journal',
        size: bytes.length,
        readStream: Stream.value(bytes),
      ),
    ]);
  }
}

void main() {
  testWidgets(
    'группы: живая подпись одна, без процентов; тихая загрузка меняется без тика',
    (t) async {
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      final service = _WaitingGroups();
      final repo = ScheduleRepo(store, service: service);
      final settings = ValueNotifier((false, false, true, false));
      addTearDown(settings.dispose);
      final old = Motion.level;
      addTearDown(() => Motion.level = old);
      await t.pumpWidget(
        MaterialApp(
          builder: (c, child) => ValueListenableBuilder(
            valueListenable: settings,
            builder: (c, v, _) => StoreScope(
              store: store,
              repo: repo,
              child: MediaQuery(
                data: MediaQuery.of(
                  c,
                ).copyWith(disableAnimations: v.$1, accessibleNavigation: v.$2),
                child: MotionPolicy(
                  level: v.$4 ? 2 : 0,
                  child: TickerMode(enabled: v.$3, child: child!),
                ),
              ),
            ),
          ),
          home: Scaffold(body: GroupSheet(onSelected: (_) {})),
        ),
      );
      final indicator = find.byType(SettingsLoading);
      for (final (reduce, a11y, ticker, appOff) in [
        (false, false, true, false),
        (true, false, true, false),
        (false, true, true, false),
        (false, false, false, false),
        (true, false, true, true),
        (false, false, true, true),
        (false, false, true, false),
      ]) {
        Motion.level = appOff ? 2 : 0;
        settings.value = (reduce, a11y, ticker, appOff);
        await t.pump();
        final moving = !reduce && !a11y && ticker && !appOff;
        final inside = find.descendant(
          of: indicator,
          matching: find.byType(CircularProgressIndicator),
        );
        expect(
          inside,
          moving ? findsOneWidget : findsNothing,
          reason: "reduce=$reduce a11y=$a11y ticker=$ticker appOff=$appOff",
        );
        if (moving) {
          expect(t.widget<CircularProgressIndicator>(inside).value, isNull);
        } else {
          expect(
            find.descendant(
              of: indicator,
              matching: find.byIcon(Icons.hourglass_empty_rounded),
            ),
            findsOneWidget,
          );
        }
        final nodes = find.semantics
            .byLabel('Загрузка групп')
            .evaluate()
            .toList();
        expect(nodes, hasLength(1));
        expect(nodes.single.getSemanticsData().value, isEmpty);
        expect(
          nodes.single.getSemanticsData().flagsCollection.isLiveRegion,
          isTrue,
        );
        expect(t.getSize(indicator), const Size(36, 36));
      }
      settings.value = (true, false, true, false);
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(t.hasRunningAnimations, isFalse);
      service.response.complete((groups: ['6312'], offline: false));
      await t.pumpAndSettle();
      expect(indicator, findsNothing);
      expect(find.text('6312'), findsOneWidget);
    },
  );

  testWidgets(
    'восстановление: реальная ожидающая запись не показывает ложного процента и не запускает ticker',
    (t) async {
      final previousPrefs = SharedPreferencesStorePlatform.instance;
      addTearDown(() {
        SharedPreferencesStorePlatform.instance = previousPrefs;
        SharedPreferences.resetStatic();
      });
      final storage = _PausedBackup();
      SharedPreferencesStorePlatform.instance = storage;
      SharedPreferences.resetStatic();
      final store = await AppStore.load();
      final repo = ScheduleRepo(store);
      final picker = _BackupFile(store.exportJournal());
      FilePicker.platform = picker;
      await t.pumpWidget(
        MaterialApp(
          builder: (c, child) => StoreScope(
            store: store,
            repo: repo,
            child: MediaQuery(
              data: MediaQuery.of(c).copyWith(disableAnimations: true),
              child: child!,
            ),
          ),
          home: const DataSettingsPage(),
        ),
      );
      await t.tap(find.text('Восстановить из файла'));
      await t.pumpAndSettle();
      await t.tap(find.text('Восстановить'));
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      expect(storage.armed, isTrue);
      expect(find.byType(SettingsLoading), findsOneWidget);
      expect(find.byIcon(Icons.hourglass_empty_rounded), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsNothing);
      final nodes = find.semantics
          .byLabel('Восстановление журнала')
          .evaluate()
          .toList();
      expect(nodes, hasLength(1));
      expect(nodes.single.getSemanticsData().value, isEmpty);
      expect(
        nodes.single.getSemanticsData().flagsCollection.isLiveRegion,
        isTrue,
      );
      expect(t.hasRunningAnimations, isFalse);
      storage.hold.complete();
      await t.pumpAndSettle();
      expect(find.byType(SettingsLoading), findsNothing);
      expect(find.text('Данные копии загружены в журнал'), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
