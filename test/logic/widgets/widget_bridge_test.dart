import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/ui/app/widget_bridge.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const channel = MethodChannel('journal/widgets');
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'publishes the latest records once and rejects unrecognized cold routes',
    (tester) async {
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final actions = <String>[];
        final snapshots = <Map<String, dynamic>>[];
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'initialAction') return 'unrecognized-action';
          expect(call.method, 'sync');
          snapshots.add(
            jsonDecode(call.arguments as String) as Map<String, dynamic>,
          );
          return true;
        });
        final bridge = JournalWidgetBridge(store, actions.add)..start();
        try {
          await Future<void>.delayed(const Duration(milliseconds: 390));
          expect(snapshots.single['configured'], isFalse);
          expect(actions, isEmpty);
          store.settings = Settings(group: 'test-group', onboarded: true);
          store.saveGrade(
            Grade(
              id: 'a',
              subject: 'Алгебра',
              value: 8,
              date: DateTime(2026, 12, 12),
            ),
          );
          store.saveGrade(
            Grade(
              id: 'b',
              subject: 'Алгебра',
              value: 10,
              date: DateTime(2026, 12, 12),
            ),
          );
          await Future<void>.delayed(const Duration(milliseconds: 390));
          expect(snapshots, hasLength(2));
          expect(snapshots.last['average'], 9);
          bridge.queue();
          await Future<void>.delayed(const Duration(milliseconds: 390));
          expect(snapshots, hasLength(2));
        } finally {
          bridge.dispose();
          store.dispose();
          messenger.setMockMethodCallHandler(channel, null);
        }
      });
    },
  );
}
