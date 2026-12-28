import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/grades/subject_page.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/sheets/scroll_edges.dart';
import 'package:journal/ui/tasks/tasks_page.dart';
import 'package:journal/ui/tasks/task_tile.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _proof = String.fromEnvironment('RECORDS_DETAIL_PROOF');
const _root = ValueKey('records-detail-proof');
const _subject = 'Основы бухгалтерского учёта и финансового анализа';

Future<void> _capture(WidgetTester t, String name) async {
  if (_proof.isEmpty) return;
  await t.runAsync(() async {
    final directory = Directory(_proof)..createSync(recursive: true);
    final image = await t
        .renderObject<RenderRepaintBoundary>(find.byKey(_root))
        .toImage(pixelRatio: 2);
    try {
      final bytes = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      File('${directory.path}/$name.png').writeAsBytesSync(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
      );
    } finally {
      image.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      await (FontLoader(family)..addFont(rootBundle.load(path))).load();
    }
  });
  for (final (platform, size, padding, scale) in [
    (
      TargetPlatform.iOS,
      const Size(393, 852),
      const FakeViewPadding(top: 62, bottom: 34),
      1.0,
    ),
    (
      TargetPlatform.iOS,
      const Size(320, 568),
      const FakeViewPadding(top: 24, bottom: 24),
      2.0,
    ),
    (
      TargetPlatform.android,
      const Size(320, 568),
      const FakeViewPadding(top: 24, bottom: 24),
      2.0,
    ),
    (
      TargetPlatform.iOS,
      const Size(853, 393),
      const FakeViewPadding(left: 44, right: 36, bottom: 20),
      2.0,
    ),
  ]) {
    for (final (brightness, direction) in [
      (Brightness.dark, TextDirection.ltr),
      (Brightness.light, TextDirection.rtl),
    ]) {
      testWidgets(
        'record details fixed header, safe actions $platform $size $scale $brightness $direction',
        (t) async {
          debugDefaultTargetPlatformOverride = platform;
          t.view.physicalSize = size;
          t.view.devicePixelRatio = 1;
          t.view.padding = padding;
          t.view.viewPadding = padding;
          addTearDown(() {
            debugDefaultTargetPlatformOverride = null;
            t.view.reset();
          });
          SharedPreferences.setMockInitialValues({});
          final store = await AppStore.load();
          addTearDown(store.dispose);
          final now = today();
          for (var i = 0; i < 12; i++) {
            store.saveGrade(
              Grade(
                id: 'g$i',
                date: addDays(now, -i),
                subject: _subject,
                value: i % 10 + 1,
                kind: i % 2 == 0 ? Grade.okrKind : '',
              ),
            );
            store.saveTask(
              Task(
                id: 't$i',
                text:
                    'Задание $i: изучить методику, прочитать длинное описание и подготовить подробный ответ',
                due: addDays(now, i),
                subject: _subject,
              ),
            );
          }
          Future<void> start(Widget page) async {
            await t.pumpWidget(
              RepaintBoundary(
                key: _root,
                child: MaterialApp(
                  key: UniqueKey(),
                  theme: AppTheme.themeFor('pink', brightness),
                  debugShowCheckedModeBanner: false,
                  builder: (context, nav) => MediaQuery(
                    data: MediaQuery.of(context).copyWith(
                      textScaler: TextScaler.linear(scale),
                      disableAnimations: true,
                    ),
                    child: Directionality(
                      textDirection: direction,
                      child: StoreScope(
                        store: store,
                        repo: ScheduleRepo(store),
                        child: nav!,
                      ),
                    ),
                  ),
                  home: Scaffold(
                    body: Builder(
                      builder: (context) => FilledButton(
                        onPressed: () => Navigator.of(
                          context,
                        ).push(MaterialPageRoute<void>(builder: (_) => page)),
                        child: const Text('Открыть журнал'),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await t.pumpAndSettle();
            await t.tap(find.text('Открыть журнал'));
            await t.pumpAndSettle();
          }

          for (final (page, action, last, editor) in [
            (
              const SubjectPage(subject: _subject),
              'Добавить отметку',
              'gr-g11',
              'Новая отметка',
            ),
            (const TasksPage(), 'Добавить задание', 't-t11', 'Новое задание'),
          ]) {
            await start(page);
            final header = find.byType(AppBar);
            final scroll = find.byType(CustomScrollView);
            final viewport = find.byType(SubPageScroll);
            expect(viewport, findsOneWidget);
            expect(
              find.descendant(of: viewport, matching: find.byType(EdgeFade)),
              findsOneWidget,
            );
            expect(
              t.getTopLeft(scroll).dy,
              closeTo(t.getRect(header).bottom, .01),
            );
            final headerBefore = t.getRect(header);
            final fab = find.byTooltip(action);
            expect(fab.hitTestable(), findsOneWidget);
            if (size.width == 320) expect(t.getSize(fab), const Size(56, 56));
            expect(t.takeException(), isNull);
            if (page is TasksPage) {
              await t.tap(find.byTooltip('Фильтр по предмету'));
              await t.pumpAndSettle();
              final select = find.text(_subject).last;
              await t.ensureVisible(select);
              expect(select.hitTestable(), findsOneWidget);
              await t.tap(select);
              await t.pumpAndSettle();
              expect(t.takeException(), isNull);
            }
            await t.drag(scroll, const Offset(0, -180));
            await t.pumpAndSettle();
            expect(t.getRect(header), headerBefore);
            expect(t.getTopLeft(scroll).dy, closeTo(headerBefore.bottom, .01));
            await _capture(
              t,
              '${platform.name}-${size.width.toInt()}-${brightness.name}-${page.runtimeType}-scroll',
            );
            final row = find.byKey(ValueKey(last));
            final sliver = find.descendant(
              of: scroll,
              matching: find.byType(Scrollable),
            );
            await t.scrollUntilVisible(
              row,
              300,
              scrollable: sliver,
              maxScrolls: 100,
            );
            await t.pumpAndSettle();
            final pos = t.state<ScrollableState>(sliver).position;
            for (var i = 0; i < 3; i++) {
              pos.jumpTo(pos.maxScrollExtent);
              await t.pumpAndSettle();
            }
            expect(row, findsOneWidget);
            expect(
              t.getRect(row).bottom,
              lessThanOrEqualTo(t.getRect(fab).top - 8),
            );
            expect(t.getRect(header), headerBefore);
            if (page is TasksPage && size.width == 320) {
              final check = find.descendant(
                of: row,
                matching: find.byType(TaskCheck),
              );
              final title = find.descendant(
                of: row,
                matching: find.textContaining('Задание 11:'),
              );
              expect(t.getSize(check), const Size(48, 48));
              expect(
                t.getRect(title).top,
                greaterThan(t.getRect(check).bottom),
              );
              expect(t.getSize(title).width, greaterThanOrEqualTo(210));
            }
            expect(t.takeException(), isNull);
            await t.tap(fab);
            await t.pumpAndSettle();
            expect(find.text(editor), findsOneWidget);
            expect(t.takeException(), isNull);
            Navigator.of(t.element(find.text(editor))).pop();
            await t.pumpAndSettle();
          }
          await t.pumpWidget(const SizedBox.shrink());
        },
      );
    }
  }
}
