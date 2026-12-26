import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/ui/schedule/calendar_grid.dart';
import 'package:material_ui/material_ui.dart';

/// Optional complete, deterministic frames from the production SchedulePage
/// test route. Run schedule_polish_capture_test with JOURNAL_SCHEDULE_MOTION_DIR
/// and --dart-define=JOURNAL_CLOCK=2026-12-22T07:37:00Z (lesson 2 is live).
Future<void> recordScheduleMotion(
  WidgetTester tester,
  GlobalKey boundary,
  String dir,
  Brightness theme, {
  required VoidCallback Function() holdTeacher,
}) async {
  final dst = Directory('$dir/${theme.name}')..createSync(recursive: true);
  var index = 0;
  Future<void> frames(int count) async {
    for (var i = 0; i < count; i++) {
      // Preserve 60 frames/second across integer-microsecond timestamps.
      final now = (index * 1000000 / 60).round();
      final next = ((index + 1) * 1000000 / 60).round();
      await tester.pump(Duration(microseconds: next - now));
      expect(tester.takeException(), isNull);
      final render =
          boundary.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = render.toImageSync();
      try {
        await tester.runAsync(() async {
          final data = (await image.toByteData(
            format: ui.ImageByteFormat.png,
          ))!;
          final file = File(
            '${dst.path}/${index.toString().padLeft(4, '0')}.png',
          );
          await file.writeAsBytes(
            data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          );
        });
      } finally {
        image.dispose();
      }
      index++;
    }
  }

  final date = DateTime(2026, 12, 22);
  Finder chip(DateTime day) => find
      .byWidgetPredicate((w) => w is CalendarDate && sameDay(w.date, day))
      .hitTestable();
  final live = find.byKey(const ValueKey('pult-row-2')).hitTestable();
  expect(live, findsOneWidget);
  await frames(15);
  await tester.tap(live);
  await frames(32);
  await tester.tap(live);
  await frames(32);
  await tester.tap(chip(addDays(date, 1)));
  await frames(32);
  await tester.tap(chip(date));
  await frames(36);
  await tester.tap(find.byTooltip('Ещё').hitTestable());
  await frames(33);
  final sheet = find.byType(BottomSheet);
  final drag = await tester.startGesture(
    tester.getTopLeft(sheet) + Offset(tester.getSize(sheet).width / 2, 20),
  );
  for (var i = 0; i < 8; i++) {
    await drag.moveBy(const Offset(0, 7));
    await frames(1);
  }
  for (var i = 0; i < 8; i++) {
    await drag.moveBy(const Offset(0, -6));
    await frames(1);
  }
  await drag.up();
  await frames(28);
  expect(sheet, findsOneWidget);
  await tester.tap(find.text('Показать неделю').hitTestable());
  await frames(38);
  final toggle = find.byKey(const ValueKey('week-toggle-2026-12-22'));
  await tester.ensureVisible(toggle);
  await tester.tap(toggle.hitTestable());
  await frames(31);
  await tester.tap(toggle.hitTestable());
  await frames(33);
  final agenda = find.byKey(const ValueKey('weekly-agenda'));
  final tug = await tester.startGesture(tester.getCenter(agenda));
  for (var i = 0; i < 9; i++) {
    await tug.moveBy(const Offset(-6, 0));
    await frames(1);
  }
  for (var i = 0; i < 6; i++) {
    await tug.moveBy(const Offset(4, 0));
    await frames(1);
  }
  await tug.cancel();
  await frames(27);
  await tester.tap(
    find.byKey(const ValueKey('open-teacher-schedule')).hitTestable(),
  );
  await frames(34);
  await tester.tap(find.byKey(const ValueKey('teacher-picker')).hitTestable());
  await frames(29);
  await tester.tap(find.text('В. А. Примеров').hitTestable().last);
  await frames(31);
  final finishRefresh = holdTeacher();
  await tester.tap(find.byTooltip('Обновить').hitTestable());
  await frames(18);
  expect(find.widgetWithText(FilledButton, 'Загрузка…'), findsOneWidget);
  finishRefresh();
  await frames(32);
  expect(find.widgetWithText(FilledButton, 'В. А. Примеров'), findsOneWidget);
  expect(tester.takeException(), isNull);
}
