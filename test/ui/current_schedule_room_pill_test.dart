import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/schedule/day_timeline.dart';
import 'package:journal/ui/schedule/lesson_sheet.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:journal/ui/kit/foundation/journal_artwork.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _normal = LessonEntry(
  subject: 'ТоварПродТов',
  room: '214',
  teacher: 'А. С. Миронова',
);
const _longRoom =
    'Учебная лаборатория технологии и производственного контроля № 305, корпус Б';
const _bells = BellProfile(
  slots: {
    1: BellSlot(start: 500, end: 600),
    2: BellSlot(start: 610, end: 710, breakStart: 655, breakEnd: 665),
    3: BellSlot(start: 740, end: 840),
  },
);
final _day = DateTime(2026, 11, 18);
final _now = DateTime(2026, 11, 18, 11, 10);

List<LessonSlot> _slots(List<LessonEntry> entries) => [
  const LessonSlot(
    number: 1,
    entries: [
      LessonEntry(subject: 'Математика', room: '201', teacher: 'А. А.'),
    ],
  ),
  LessonSlot(number: 2, entries: entries),
  const LessonSlot(
    number: 3,
    entries: [LessonEntry(subject: 'Экономика', room: '227', teacher: 'В. В.')],
  ),
];

Finder _key(String key) => find.byKey(ValueKey(key));
Finder _inside(Finder root, Finder child) =>
    find.descendant(of: root, matching: child);

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

Future<void> _mount(
  WidgetTester tester,
  AppStore store, {
  Brightness theme = Brightness.dark,
  double width = 402,
  double scale = 1,
  TextDirection direction = TextDirection.ltr,
  List<LessonEntry> entries = const [_normal],
  bool cached = false,
  DateTime? now,
}) async {
  tester.view.physicalSize = Size(width, 874);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    RepaintBoundary(
      key: const ValueKey('schedule-artwork-capture'),
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: AppTheme.themeFor('default', theme),
        builder: (context, navigator) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(scale),
            disableAnimations: true,
          ),
          child: StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            child: navigator!,
          ),
        ),
        home: Scaffold(
          body: Directionality(
            textDirection: direction,
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: DayTimeline(
                store: store,
                slots: _slots(entries),
                date: _day,
                now: now ?? _now,
                cachedWarning: cached,
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  expect(tester.takeException(), isNull);
}

void _verifyPill(WidgetTester tester, Finder pill, String label) {
  expect(pill, findsOneWidget);
  expect(_inside(pill, find.text(label)), findsOneWidget);
  expect(
    _inside(pill, find.byIcon(Icons.meeting_room_outlined)),
    findsOneWidget,
  );
  final scheme = Theme.of(tester.element(pill)).colorScheme;
  final decoration =
      tester.widget<DecoratedBox>(pill).decoration as BoxDecoration;
  expect(decoration.color, scheme.primaryContainer);
  expect(
    tester.widget<Text>(_inside(pill, find.text(label))).style!.color,
    scheme.onPrimaryContainer,
  );
  final fg = scheme.onPrimaryContainer.computeLuminance();
  final bg = scheme.primaryContainer.computeLuminance();
  expect(
    (fg > bg ? (fg + .05) / (bg + .05) : (bg + .05) / (fg + .05)),
    greaterThanOrEqualTo(4.5),
  );
  final rect = tester.getRect(pill);
  final card = tester.getRect(_key('pult-item-2'));
  expect(rect.left, greaterThanOrEqualTo(card.left));
  expect(rect.right, lessThanOrEqualTo(card.right + .01));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppStore store;
  final capture = Platform.environment['JOURNAL_ARTWORK_GALLERY_CAPTURE'];
  final variants =
      capture != null ||
          Platform.environment['JOURNAL_ARTWORK_HOME_MATRIX'] == '1'
      ? List.generate(JournalArtwork.variants, (i) => i)
      : const [0];
  setUpAll(() async {
    await (FontLoader(
      'RobotoFlex',
    )..addFont(rootBundle.load('assets/fonts/RobotoFlex.ttf'))).load();
    await (FontLoader(
      'MaterialIcons',
    )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
  });
  setUp(() async {
    JournalArtwork.debugVariantOverride = 0;
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings
      ..group = '6312'
      ..motion = 2
      ..haptics = false;
    store.setBellProfile(kBellWeek, _bells);
    store.saveMark(
      DayMark(id: 'mark', date: _day, lesson: 2, label: 'Проверочная работа'),
    );
    store.saveTask(
      Task(
        id: 'task',
        text: 'Сравнить маркировку товаров',
        due: DateTime(2026, 11, 20),
        subject: _normal.subject,
        date: _day,
        lesson: 2,
      ),
    );
    store.saveAbsence(
      Absence(
        id: 'absence',
        date: _day,
        lesson: 2,
        subject: _normal.subject,
        hours: 1,
        note: 'Учебная запись',
      ),
    );
  });
  tearDown(() async {
    JournalArtwork.debugVariantOverride = null;
    await store.flushData();
    store.dispose();
  });

  for (final theme in Brightness.values) {
    for (final variant in variants) {
      testWidgets(
        'аудитория текущей пары: раскрыта и свёрнута · ${theme.name} · арт=$variant',
        (tester) async {
          JournalArtwork.debugVariantOverride = variant;
          Future<void> frame(String mode) async {
            if (capture == null) return;
            await tester.runAsync(() async {
              final img = await tester
                  .renderObject<RenderRepaintBoundary>(
                    _key('schedule-artwork-capture'),
                  )
                  .toImage(pixelRatio: 1);
              try {
                final data = (await img.toByteData(
                  format: ui.ImageByteFormat.png,
                ))!;
                Directory(capture).createSync(recursive: true);
                File(
                  '$capture/art-${variant + 1}-schedule-${theme.name}-$mode.png',
                ).writeAsBytesSync(data.buffer.asUint8List());
              } finally {
                img.dispose();
              }
            });
          }

          await _mount(tester, store, theme: theme);
          final item = _key('pult-item-2');
          final row = _key('pult-row-2');
          final openPill = _key('pult-room-2-0');
          final compactPill = _key('pult-room-2-compact');
          _verifyPill(tester, openPill, 'ауд. 214');
          expect(compactPill, findsNothing);
          expect(_inside(item, find.text('ауд. 214')), findsOneWidget);
          expect(_inside(item, find.text(_normal.teacher)), findsOneWidget);
          expect(
            _inside(item, find.text('Сравнить маркировку товаров')),
            findsOneWidget,
          );
          expect(_inside(item, find.text('Учебная запись')), findsOneWidget);
          expect(_key('pult-room-1-compact'), findsNothing);
          expect(_key('pult-room-3-compact'), findsNothing);

          // The reference seam, card shape and actual fold are not replaced.
          Decoration? seam() => tester
              .widget<Ink>(
                find.ancestor(of: row, matching: find.byType(Ink)).first,
              )
              .decoration;
          final openSeam = seam();
          final openRect = tester.getRect(item);
          // Exact beta.26 reference: RobotoFlex, 402dp device, 16dp margins,
          // same subject, bells, mark, task and absence in both themes.
          expect(openRect.size, const Size(370, 398));
          expect(tester.getRect(row).height, 68);
          await frame('expanded');
          final shape = tester
              .widget<Material>(_inside(item, find.byType(Material)).first)
              .borderRadius;
          await _tap(tester, row);
          _verifyPill(tester, compactPill, 'ауд. 214');
          expect(openPill, findsNothing);
          expect(
            _inside(item, find.textContaining('ауд. 214')),
            findsOneWidget,
          );
          expect(
            _inside(
              item,
              find.text(
                'Идёт сейчас · Проверочная работа · Заданий: 1 · Пропуск',
              ),
            ),
            findsOneWidget,
          );
          expect(
            find.bySemanticsLabel(RegExp('2-я пара.*ауд\\. 214.*Идёт сейчас')),
            findsOneWidget,
          );
          expect(seam(), openSeam);
          expect(tester.getRect(item).width, openRect.width);
          expect(tester.getRect(item).size, const Size(370, 80));
          expect(tester.getRect(row).height, 78);
          await frame('folded');
          expect(
            tester
                .widget<Material>(_inside(item, find.byType(Material)).first)
                .borderRadius,
            shape,
          );
          await _tap(tester, row);
          expect(tester.getRect(item).size, openRect.size);
          _verifyPill(tester, openPill, 'ауд. 214');
          // Interaction remains on the existing subgroup surface, not the pill.
          await _tap(tester, _key('pult-subgroup-2-0'));
          expect(find.byType(LessonDetails), findsOneWidget);
        },
      );
    }
  }

  for (final direction in TextDirection.values) {
    testWidgets('320dp · 200% · несколько реальных аудиторий · $direction', (
      tester,
    ) async {
      await _mount(
        tester,
        store,
        width: 320,
        scale: 2,
        direction: direction,
        entries: const [
          _normal,
          LessonEntry(
            subject: 'Производственный контроль',
            room: _longRoom,
            teacher: 'О. Примеров',
          ),
          LessonEntry(subject: 'Физика', room: '  ', teacher: 'А. А.'),
          LessonEntry(subject: 'Химия', room: '214', teacher: 'Б. Б.'),
        ],
      );
      _verifyPill(tester, _key('pult-room-2-0'), 'ауд. 214');
      _verifyPill(tester, _key('pult-room-2-1'), _longRoom);
      expect(_key('pult-room-2-2'), findsNothing);
      _verifyPill(tester, _key('pult-room-2-3'), 'ауд. 214');
      await _tap(tester, _key('pult-row-2'));
      final label = 'ауд. 214 / $_longRoom';
      _verifyPill(tester, _key('pult-room-2-compact'), label);
      expect(find.text(label), findsOneWidget);
      final roomText = tester.widget<Text>(find.text(label));
      expect(roomText.maxLines, isNull);
      expect(roomText.overflow, isNull);
      expect(find.textContaining('4 подгруппы'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('акцент меняется только на реальной границе пары', (
    tester,
  ) async {
    await _mount(tester, store);
    expect(_key('pult-room-2-0'), findsOneWidget);
    await _mount(tester, store, now: DateTime(2026, 11, 18, 11, 50));
    expect(_key('pult-room-2-0'), findsNothing);
    expect(_key('pult-room-3-0'), findsNothing);
    await _mount(tester, store, now: DateTime(2026, 11, 18, 12, 20));
    expect(_key('pult-room-2-0'), findsNothing);
    expect(_key('pult-room-3-0'), findsOneWidget);
    expect(
      _inside(_key('pult-room-3-0'), find.text('ауд. 227')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('пустая аудитория и непроверенный кэш не получают акцент', (
    tester,
  ) async {
    await _mount(tester, store, cached: true);
    expect(_key('pult-room-2-0'), findsNothing);
    expect(_key('pult-room-2-compact'), findsNothing);
    await _tap(tester, _key('pult-row-2'));
    expect(_key('pult-room-2-0'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await _mount(
      tester,
      store,
      entries: const [LessonEntry(subject: 'Физика', room: '  ', teacher: '')],
    );
    expect(_key('pult-room-2-0'), findsNothing);
    await _tap(tester, _key('pult-row-2'));
    expect(_key('pult-room-2-compact'), findsNothing);
    expect(find.text('ауд. '), findsNothing);
  });
}
