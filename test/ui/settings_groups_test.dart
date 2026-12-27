import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/inputs/selectors.dart';
import 'package:journal/ui/settings/bells_page.dart';
import 'package:journal/ui/settings/home_layout_page.dart';
import 'package:journal/ui/settings/settings_group.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/settings/theme_page.dart';
import 'package:journal/ui/settings/widget_settings.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final captureDir = Platform.environment['JOURNAL_SETTINGS_CAPTURES'];
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (captureDir == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(path));
      await loader.load();
    }
  });

  for (final (id, width, height, brightness, scale, platform) in [
    (
      'android-light',
      412.0,
      892.0,
      Brightness.light,
      1.0,
      TargetPlatform.android,
    ),
    ('ios-dark', 393.0, 852.0, Brightness.dark, 1.0, TargetPlatform.iOS),
    (
      'tablet-light',
      1024.0,
      768.0,
      Brightness.light,
      1.0,
      TargetPlatform.android,
    ),
    ('narrow-200', 360.0, 800.0, Brightness.dark, 2.0, TargetPlatform.iOS),
  ]) {
    testWidgets('Настройки: все группы, темы и скролл · $id', (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      tester.view.devicePixelRatio = 1;
      tester.view.physicalSize = Size(width, height);
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.setGroup('6312');
      store.saveGrade(
        Grade(id: 'sample', subject: 'Математика', value: 8, date: today()),
      );
      final repo = ScheduleRepo(store);
      for (final (name, page, last) in <(String, Widget, String)>[
        ('settings', const SettingsHomePage(), 'Данные'),
        ('data', const DataSettingsPage(), 'Удалить отметки'),
        ('absence', const AbsenceSettingsPage(), 'Лимиты'),
        ('widgets', const WidgetSettingsPage(), 'Экран блокировки'),
        ('theme', const ThemePage(), 'Цвет'),
        ('home-layout', const HomeLayoutPage(), 'Вернуть обычный вид'),
        ('bells', const BellsPage(), 'Дополнительно'),
        ('behavior', const BehaviorSettingsPage(), 'Анимации'),
        ('schedule', const ScheduleSettingsPage(), 'Звонки'),
        ('alerts', const AlertSettingsPage(), 'На этом устройстве'),
      ]) {
        final imageKey = GlobalKey();
        await tester.pumpWidget(
          RepaintBoundary(
            key: imageKey,
            child: StoreScope(
              store: store,
              repo: repo,
              child: MaterialApp(
                key: ValueKey(name),
                debugShowCheckedModeBanner: false,
                theme: AppTheme.themeFor('auto', brightness),
                builder: (context, navigator) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(scale),
                    disableAnimations: true,
                  ),
                  child: navigator!,
                ),
                home: page,
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        // A 200% text scale can legitimately fill the initial viewport with
        // the widget catalogue intro; its lazily built groups follow below.
        if (name != 'widgets') {
          expect(
            find.byType(JournalGroup),
            findsWidgets,
            reason: '$id · $name',
          );
        }
        expect(tester.takeException(), isNull, reason: '$id · $name');
        if (name == 'theme' || name == 'behavior' || name == 'absence') {
          final picker = find.byType(switch (name) {
            'theme' => ThemeSelector,
            'behavior' => MotionSelector,
            _ => HoursSelector,
          });
          expect(picker, findsOneWidget);
          expect(
            find.ancestor(of: picker, matching: find.byType(JournalGroupRow)),
            findsNothing,
            reason:
                '$name: вокруг самостоятельного контрола нет ещё одной карточки',
          );
        }
        if (captureDir != null) {
          final boundary =
              imageKey.currentContext!.findRenderObject()!
                  as RenderRepaintBoundary;
          final image = boundary.toImageSync(pixelRatio: 2);
          try {
            await tester.runAsync(() async {
              final bytes = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File('$captureDir/$id-$name.png')
                  .writeAsBytes(bytes.buffer.asUint8List());
            });
          } finally {
            image.dispose();
          }
        }
        final vertical = find.byType(Scrollable).first;
        if (name == 'widgets') {
          for (final (kind, section) in const [
            ('now', 'Учебный день'),
            ('schedule', 'Учебный день'),
            ('tasks', 'Записи журнала'),
            ('grades', 'Записи журнала'),
            ('absences', 'Записи журнала'),
            ('week', 'Неделя и действия'),
            ('actions', 'Неделя и действия'),
          ]) {
            final tile = find.byKey(ValueKey('widget-kind-$kind'));
            await tester.scrollUntilVisible(tile, 240, scrollable: vertical);
            await tester.pumpAndSettle();
            expect(tile, findsOneWidget, reason: '$id · $kind');
            expect(
              find.ancestor(of: tile, matching: find.byType(JournalGroup)),
              findsOneWidget,
              reason: '$id · $kind: карточка входит в группу',
            );
            final group = tester.widget<SettingsGroup>(
              find.ancestor(of: tile, matching: find.byType(SettingsGroup)),
            );
            expect(group.title, section);
            expect(tester.takeException(), isNull, reason: '$id · $kind');
          }
        }
        await tester.scrollUntilVisible(
          find.text(last),
          300,
          scrollable: vertical,
          maxScrolls: 100,
        );
        await tester.pumpAndSettle();
        final row = find.text(last).last;
        expect(
          find.ancestor(of: row, matching: find.byType(SettingsGroup)),
          findsWidgets,
          reason: '$name: $last находится в области своей задачи',
        );
        expect(tester.takeException(), isNull, reason: '$id · $name · конец');
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await store.flushData();
      store.dispose();
    });
  }
}
