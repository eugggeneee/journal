import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/absences/absences_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _CaptureBinding extends AutomatedTestWidgetsFlutterBinding {
  @override
  bool get disableShadows => false;
}

class _OfflineRepo extends ScheduleRepo {
  _OfflineRepo(super.store);
  @override
  Future<DayState> load(DateTime d, {bool force = false}) async =>
      const DayState(DayStatus.notPublished);
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

void main() {
  final dir = Platform.environment['JOURNAL_ABSENCE_CAPTURES'];
  if (dir == null) {
    TestWidgetsFlutterBinding.ensureInitialized();
  } else {
    _CaptureBinding();
  }
  setUpAll(() async {
    if (dir == null) return;
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('JournalTimerDigits', 'assets/fonts/JournalTimerDigits-Regular.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final (name, mode) in [('light', 1), ('dark', 2)]) {
    testWidgets('approved production absences $name', (t) async {
      const clock = String.fromEnvironment('JOURNAL_CLOCK');
      expect(clock.startsWith('2026-12-22'), isTrue);
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(402, 874);
      t.view.padding = const FakeViewPadding(top: 24, bottom: 12);
      t.view.viewPadding = t.view.padding;
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        t.view.reset();
      });
      SharedPreferences.setMockInitialValues({
        'release.checked': DateTime.now().millisecondsSinceEpoch,
      });
      final store = await AppStore.load();
      store.settings
        ..group = '6312'
        ..onboarded = true
        ..themeColor = 'default'
        ..autoRefresh = false
        ..followThemeIcon = false
        ..haptics = false
        ..motion = 2;
      store.setThemeMode(mode);
      for (final (day, lesson, subject, hours, excused) in [
        (16, 6, 'Деловые коммуникации', 1, false),
        (17, 5, 'Основы экономики', 2, true),
        (18, 4, 'Правоведение', 1, false),
        (19, 3, 'Информатика', 2, true),
        (20, 2, 'Бухгалтерский учёт', 1, false),
        (21, 1, 'Финансовая грамотность', 2, true),
      ]) {
        store.saveAbsence(
          Absence(
            id: '$day',
            date: DateTime(2026, 12, day),
            lesson: lesson,
            subject: subject,
            hours: hours,
            excused: excused,
            note: excused ? 'По справке' : '',
          ),
        );
      }
      final key = GlobalKey();
      await t.pumpWidget(
        RepaintBoundary(
          key: key,
          child: JournalApp(store: store, repo: _OfflineRepo(store)),
        ),
      );
      await t.pumpAndSettle();
      await t.tap(find.widgetWithText(NavigationDestination, 'Пропуски'));
      await t.pumpAndSettle();
      Future<void> capture(String state) async {
        await t.pumpAndSettle();
        expect(t.takeException(), isNull);
        final boundary =
            key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
        await t.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          await Directory(dir!).create(recursive: true);
          await File('$dir/$name-$state.png')
              .writeAsBytes(bytes!.buffer.asUint8List());
          image.dispose();
        });
      }

      expect(find.text('7 ч'), findsOneWidget);
      expect(find.text('69 ч'), findsOneWidget);
      await capture('overview');
      final scroll = find
          .descendant(
            of: find.byType(AbsencesPage),
            matching: find.byType(Scrollable),
          )
          .first;
      final pos = t.state<ScrollableState>(scroll).position;
      pos.jumpTo(515);
      await capture('calendar');
      await t.tap(find.bySemanticsLabel('21-е число, 2 часа пропущено'));
      await capture('details');
      await t.tapAt(const Offset(200, 200));
      await t.pumpAndSettle();
      pos.jumpTo(800);
      await capture('subjects');
      pos.jumpTo(0);
      await t.pumpAndSettle();
      await t.tap(find.text('Журнал').hitTestable());
      await capture('journal');
      for (final a in List.of(store.absences)) {
        store.deleteAbsence(a.id);
      }
      await capture('empty');
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      store.dispose();
    }, skip: dir == null);
  }
}
