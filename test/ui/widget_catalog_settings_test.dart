import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/settings/settings_button.dart';
import 'package:journal/ui/settings/widget_settings.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final dir = Platform.environment['JOURNAL_WIDGET_CATALOG_CAPTURES'];
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (dir == null) return;
    await Directory(dir).create(recursive: true);
    for (final (name, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(name)..addFont(rootBundle.load(path));
      await loader.load();
    }
  });
  for (final platform in [TargetPlatform.iOS, TargetPlatform.android]) {
    for (final brightness in Brightness.values) {
      testWidgets(
        'Каталог, системная справка и реальный повтор передачи · ${platform.name}/${brightness.name}',
        (t) async {
          final apple = platform == TargetPlatform.iOS;
          var active = false;
          var stops = 0;
          final calls = <String>[];
          final messenger =
              TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
          messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
            calls.add(call.method);
            if (call.method == 'trackingStatus')
              return {'supported': true, 'active': active};
            if (call.method == 'stopTracking') {
              active = false;
              stops++;
              return true;
            }
            throw MissingPluginException();
          });
          addTearDown(
            () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
          );
          final wasAvailable = WidgetSync.available.value,
              wasFailure = WidgetSync.failure;
          WidgetSync.failure = null;
          WidgetSync.available.value = true;
          debugDefaultTargetPlatformOverride = platform;
          addTearDown(() {
            WidgetSync.failure = wasFailure;
            WidgetSync.available.value = wasAvailable;
            debugDefaultTargetPlatformOverride = null;
            t.view.reset();
          });
          t.view.physicalSize = apple
              ? const Size(393, 852)
              : const Size(412, 892);
          t.view.devicePixelRatio = 1;
          t.view.padding = FakeViewPadding(
            top: apple ? 47 : 24,
            bottom: apple ? 34 : 24,
          );
          SharedPreferences.setMockInitialValues({});
          final store = await AppStore.load();
          final imageKey = GlobalKey();
          var retries = 0;
          await t.pumpWidget(
            RepaintBoundary(
              key: imageKey,
              child: StoreScope(
                store: store,
                repo: ScheduleRepo(store),
                retryWidgets: () {
                  retries++;
                  WidgetSync.available.value = true;
                },
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: AppTheme.themeFor('default', brightness),
                  home: const Scaffold(body: Center(child: SettingsButton())),
                ),
              ),
            ),
          );
          await t.pumpAndSettle();
          Future<void> frame(String name) async {
            expect(t.takeException(), isNull);
            if (dir == null) return;
            final boundary =
                imageKey.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final image = boundary.toImageSync(pixelRatio: 2);
            try {
              await t.runAsync(() async {
                final bytes = (await image.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                await File('$dir/${platform.name}-${brightness.name}-$name.png')
                    .writeAsBytes(
                      bytes.buffer.asUint8List(
                        bytes.offsetInBytes,
                        bytes.lengthInBytes,
                      ),
                    );
              });
            } finally {
              image.dispose();
            }
          }

          Future<void> show(Finder target) async {
            await t.scrollUntilVisible(
              target,
              220,
              scrollable: find.byType(Scrollable).first,
              maxScrolls: 120,
            );
            await Scrollable.ensureVisible(t.element(target), alignment: .45);
            await t.pumpAndSettle();
          }

          await t.tap(find.byTooltip('Настройки'));
          await t.pumpAndSettle();
          await show(find.text('Виджеты'));
          await t.tap(find.text('Виджеты'));
          await t.pumpAndSettle();
          expect(find.byType(WidgetSettingsPage), findsOneWidget);
          expect(find.byType(BackButton), findsOneWidget);
          final titleLeft = t.getTopLeft(find.text('Виджеты')).dx;
          expect(
            titleLeft,
            greaterThanOrEqualTo(48),
            reason: 'In the real nested route the leading back control precedes the title.',
          );
          await frame('catalog');
          await t.tap(find.text('Как добавить и настроить'));
          await t.pumpAndSettle();
          expect(find.text('Добавление и настройка'), findsOneWidget);
          await frame('install');
          await t.tap(find.byTooltip('Закрыть'));
          await t.pumpAndSettle();
          for (final (kind, receivesRooms, receivesTomorrow) in [
            ('now', true, true),
            ('schedule', true, true),
            ('tasks', false, false),
            ('grades', false, false),
            ('absences', false, false),
            ('week', false, false),
            ('actions', false, false),
          ]) {
            final tile = find.byKey(ValueKey('widget-kind-$kind'));
            await show(tile);
            await t.tap(tile);
            await t.pumpAndSettle();
            expect(find.text('Что можно изменить'), findsOneWidget);
            expect(find.text('Настройка этого виджета'), findsOneWidget);
            expect(
              find.text('Кабинеты и время'),
              receivesRooms ? findsOneWidget : findsNothing,
            );
            expect(
              find.text('Завтра после пар'),
              receivesTomorrow ? findsOneWidget : findsNothing,
            );
            expect(
              find.text('День расписания'),
              !apple && kind == 'schedule' ? findsOneWidget : findsNothing,
            );
            expect(
              find.descendant(
                of: find.byType(SheetScaffold),
                matching: find.byType(Switch),
              ),
              findsNothing,
              reason:
                  'Настройка установленного экземпляра принадлежит системе.',
            );
            await frame('details-$kind');
            await t.tap(find.byTooltip('Закрыть'));
            await t.pumpAndSettle();
          }
          await show(find.text('Экран блокировки'));
          await frame('privacy');
          expect(store.widgetV2Rooms && store.widgetV2Personal, isTrue);
          expect(find.text('Повторить синхронизацию'), findsNothing);
          WidgetSync.failure = apple ? 'extension' : 'storage';
          WidgetSync.available.value = false;
          await t.pumpAndSettle();
          final retry = find.text('Повторить синхронизацию');
          await show(retry);
          expect(find.text('Нет связи с виджетами'), findsOneWidget);
          expect(
            find.textContaining(
              apple ? 'сохраните расширение' : 'Не удалось передать',
            ),
            findsOneWidget,
          );
          await t.tap(retry);
          await t.pump();
          // Старая строка ещё сворачивается, но действие уже недоступно.
          expect(
            find.semantics.byLabel('Повторить синхронизацию').evaluate(),
            isEmpty,
          );
          await t.pumpAndSettle();
          expect(retries, 1);
          expect(find.text('Нет связи с виджетами'), findsNothing);
          expect(
            find.byKey(const ValueKey('widget-start-tracking')),
            findsNothing,
          );
          expect(calls, isNot(contains('trackNow')));
          active = true;
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
          await t.pump();
          t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
          await t.pumpAndSettle();
          final stop = find.byKey(const ValueKey('widget-stop-tracking'));
          await show(stop);
          expect(find.text('Отслеживание пары включено'), findsOneWidget);
          await frame('tracking');
          await t.tap(stop);
          await t.pumpAndSettle();
          expect(stops, 1);
          expect(stop, findsNothing);
          expect(calls, isNot(contains('trackNow')));
          await t.pumpWidget(const SizedBox.shrink());
          await t.pumpAndSettle();
          store.dispose();
        },
      );
    }
  }
}
