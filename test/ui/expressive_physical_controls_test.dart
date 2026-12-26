import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

final _capture = Platform.environment['JOURNAL_PHYSICAL_CONTROLS_CAPTURE'];
const _a = ValueKey('physical-current');
const _b = ValueKey('physical-journal');
const _group = ValueKey('physical-group');

Widget _frame(
  Widget child, {
  bool reduced = false,
  Brightness brightness = Brightness.light,
  GlobalKey? capture,
}) => MaterialApp(
  theme: AppTheme.themeFor('default', brightness),
  home: RepaintBoundary(
    key: capture,
    child: Scaffold(
      body: MediaQuery(
        data: MediaQueryData(
          disableAnimations: reduced,
          size: const Size(402, 874),
        ),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      ),
    ),
  ),
);

Widget _controls(int selected, {bool last = false, double progress = .2}) =>
    Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 32),
        const Text(
          'Журнал',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 18),
        ExpressiveSwitch<int>(
          segments: const [
            ButtonSegment(
              value: 0,
              icon: Icon(Icons.star_outline),
              label: Text('Предметы'),
            ),
            ButtonSegment(
              value: 1,
              icon: Icon(Icons.menu_book_outlined),
              label: Text('Журнал'),
            ),
          ],
          value: selected,
          onChanged: (_) {},
          segmentKeys: const {0: _a, 1: _b},
        ),
        const SizedBox(height: 20),
        const Text('Цель на семестр'),
        const SizedBox(height: 8),
        ExpressiveProgress(value: progress, semanticLabel: 'Прогресс'),
        const SizedBox(height: 20),
        JournalGroupRow(
          key: _group,
          first: true,
          last: last,
          child: const JournalRow(
            leading: IconBox(icon: Icons.school_outlined),
            title: 'Бухгалтерский учёт',
            subtitle: 'Текущая отметка',
          ),
        ),
        if (!last)
          const JournalGroupRow(
            first: false,
            last: true,
            child: JournalRow(
              leading: IconBox(icon: Icons.edit_note),
              title: 'Информатика',
              subtitle: 'Следующая пара',
            ),
          ),
      ],
    );

BoxDecoration _segment(WidgetTester t, Key key) => t
    .widgetList<Container>(
      find.descendant(of: find.byKey(key), matching: find.byType(Container)),
    )
    .map((w) => w.decoration)
    .whereType<BoxDecoration>()
    .first;
BorderRadius _radius(WidgetTester t, Key key) =>
    _segment(t, key).borderRadius! as BorderRadius;
BorderRadius _groupRadius(WidgetTester t) =>
    t
            .widget<Material>(
              find
                  .descendant(
                    of: find.byKey(_group),
                    matching: find.byType(Material),
                  )
                  .first,
            )
            .borderRadius!
        as BorderRadius;
double _progress(WidgetTester t) {
  final node = t
      .widgetList<CustomPaint>(
        find.descendant(
          of: find.byType(ExpressiveProgress),
          matching: find.byType(CustomPaint),
        ),
      )
      .firstWhere((w) => w.painter != null);
  return (node.painter as dynamic).value as double;
}

void _contrast(WidgetTester t, Key key) {
  final surface = _segment(t, key).color!;
  final label = t
      .widgetList<DefaultTextStyle>(
        find.descendant(
          of: find.byKey(key),
          matching: find.byType(DefaultTextStyle),
        ),
      )
      .last
      .style
      .color!;
  final a = surface.computeLuminance() + .05;
  final b = label.computeLuminance() + .05;
  expect(a > b ? a / b : b / a, greaterThanOrEqualTo(4.5));
}

Future<void> _image(WidgetTester t, GlobalKey key, String name) async {
  if (_capture == null) return;
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await t.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2);
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      Directory(_capture!).createSync(recursive: true);
      await File('$_capture/$name.png').writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (_capture != null) {
      for (final (family, path) in [
        ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
        ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
      ]) {
        await (FontLoader(family)..addFont(rootBundle.load(path))).load();
      }
    }
  });
  testWidgets('native Material button policy inherits one cached palette', (
    t,
  ) async {
    for (final brightness in Brightness.values) {
      final full = AppTheme.themeFor('default', brightness);
      expect(AppTheme.themeFor('default', brightness), same(full));
      for (final (level, duration) in [
        (0, const Duration(milliseconds: 180)),
        (1, const Duration(milliseconds: 125)),
        (2, Duration.zero),
      ]) {
        late BuildContext inside;
        await t.pumpWidget(
          MaterialApp(
            theme: full,
            home: Builder(
              builder: (outer) => AppTheme.nativeButtonMotion(
                outer,
                level: level,
                child: Builder(
                  builder: (context) {
                    inside = context;
                    return const SizedBox();
                  },
                ),
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        expect(Theme.of(inside).colorScheme, full.colorScheme);
        final filled = FilledButtonTheme.of(inside).style!;
        expect(filled.animationDuration, duration);
        expect(
          OutlinedButtonTheme.of(inside).style!.animationDuration,
          duration,
        );
        expect(TextButtonTheme.of(inside).style!.animationDuration, duration);
        expect(IconButtonTheme.of(inside).style!.animationDuration, duration);
        expect(
          filled.shape!.resolve({}),
          full.filledButtonTheme.style!.shape!.resolve({}),
        );
      }
    }
  });
  testWidgets(
    'all palettes, OLED and 200 percent RTL: selection remains immediately actionable',
    (t) async {
      final old = Motion.level;
      Motion.level = 0;
      t.view.physicalSize = const Size(320, 800);
      t.view.devicePixelRatio = 1;
      addTearDown(() {
        Motion.level = old;
        t.view.reset();
      });
      final sem = t.ensureSemantics();
      try {
        for (final choice in AppPalette.choices) {
          for (final (brightness, oled) in [
            (Brightness.light, false),
            (Brightness.dark, false),
            (Brightness.dark, true),
          ]) {
            final selected = ValueNotifier(0);
            var callbackCount = 0;
            await t.pumpWidget(
              MaterialApp(
                key: ValueKey((choice.id, brightness, oled)),
                theme: AppTheme.themeFor(choice.id, brightness, oled: oled),
                home: Scaffold(
                  body: MediaQuery(
                    data: MediaQueryData(
                      size: const Size(320, 800),
                      textScaler: TextScaler.linear(2),
                    ),
                    child: Directionality(
                      textDirection: TextDirection.rtl,
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: ValueListenableBuilder<int>(
                          valueListenable: selected,
                          builder: (context, value, _) => ExpressiveSwitch<int>(
                            segments: const [
                              ButtonSegment(value: 0, label: Text('Предметы')),
                              ButtonSegment(value: 1, label: Text('Журнал')),
                              ButtonSegment(
                                value: 2,
                                label: Text('Недоступно'),
                                enabled: false,
                              ),
                            ],
                            value: value,
                            segmentKeys: const {
                              0: _a,
                              1: _b,
                              2: ValueKey('disabled'),
                            },
                            onChanged: (v) {
                              callbackCount++;
                              selected.value = v;
                            },
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
            await t.pumpAndSettle();
            final r = t.getRect(find.byKey(_a));
            final b = t.getRect(find.byKey(_b));
            expect(r.height, greaterThanOrEqualTo(48));
            expect(b.height, greaterThanOrEqualTo(48));
            for (final (i, control) in [
              (1, _b),
              (0, _a),
              (1, _b),
              (0, _a),
              (1, _b),
            ]) {
              await t.tap(find.byKey(control));
              await t.pump();
              expect(selected.value, i);
              expect(
                t.widget<Semantics>(find.byKey(control)).properties.selected,
                true,
              );
              for (var f = 0; f < 3; f++) {
                await t.pump(const Duration(microseconds: 8333));
                _contrast(t, _a);
                _contrast(t, _b);
              }
              expect(t.getRect(find.byKey(_a)), r);
              expect(t.getRect(find.byKey(_b)), b);
            }
            await t.tap(find.byKey(const ValueKey('disabled')));
            await t.pumpAndSettle();
            expect(callbackCount, 5);
            expect(selected.value, 1);
            expect(t.takeException(), isNull);
            await t.pumpWidget(const SizedBox.shrink());
            await t.pump();
            selected.dispose();
          }
        }
      } finally {
        sem.dispose();
      }
    },
  );
  for (final brightness in Brightness.values) {
    for (final fps in [60, 120]) {
      testWidgets(
        'paired controls remain stable, contrast safe and retarget at $fps fps ${brightness.name}',
        (t) async {
          final old = Motion.level;
          Motion.level = 0;
          t.view.physicalSize = const Size(402, 874);
          t.view.devicePixelRatio = 1;
          addTearDown(() {
            Motion.level = old;
            t.view.reset();
          });
          final key = GlobalKey();
          Widget app(
            int index, {
            bool last = false,
            double progress = .2,
            bool reduced = false,
          }) => _frame(
            _controls(index, last: last, progress: progress),
            brightness: brightness,
            capture: key,
            reduced: reduced,
          );
          await t.pumpWidget(app(0));
          await t.pumpAndSettle();
          final rect = t.getRect(find.byKey(_a));
          final other = t.getRect(find.byKey(_b));
          final r0 = _radius(t, _a);
          final r1 = _radius(t, _b);
          final group0 = _groupRadius(t);
          expect(_progress(t), closeTo(.2, 1e-6));
          await _image(t, key, '${brightness.name}-$fps-000');
          await t.pumpWidget(app(1, last: true, progress: .8));
          expect(_radius(t, _a), r0);
          expect(_radius(t, _b), r1);
          final frame = Duration(microseconds: (1000000 / fps).round());
          double previous = .2;
          var moved = false;
          for (var i = 1; i <= 8; i++) {
            await t.pump(frame);
            expect(_progress(t), inInclusiveRange(previous - 1e-7, .8 + 1e-7));
            previous = _progress(t);
            expect(t.getRect(find.byKey(_a)), rect);
            expect(t.getRect(find.byKey(_b)), other);
            _contrast(t, _a);
            _contrast(t, _b);
            moved |= _groupRadius(t) != group0;
            if (fps == 60)
              await _image(
                t,
                key,
                '${brightness.name}-$fps-${i.toString().padLeft(3, '0')}',
              );
          }
          expect(moved, true);
          final before = _progress(t);
          final corner = _radius(t, _a);
          await t.pumpWidget(app(0, last: false, progress: .1));
          final reversed = _radius(t, _a);
          expect(reversed.topLeft.x, closeTo(corner.topLeft.x, 1e-6));
          expect(reversed.topRight.x, closeTo(corner.topRight.x, 1e-6));
          expect(reversed.bottomLeft.x, closeTo(corner.bottomLeft.x, 1e-6));
          expect(reversed.bottomRight.x, closeTo(corner.bottomRight.x, 1e-6));
          expect(_progress(t), closeTo(before, 1e-7));
          for (var i = 0; i < 24; i++) {
            await t.pump(frame);
            expect(_progress(t), inInclusiveRange(.1 - 1e-7, before + 1e-7));
            _contrast(t, _a);
            _contrast(t, _b);
          }
          await t.pumpAndSettle();
          expect(_progress(t), closeTo(.1, 1e-6));
          expect(_radius(t, _a), r0);
          expect(_radius(t, _b), r1);
          expect(_groupRadius(t), group0);
          expect(t.takeException(), isNull);
          expect(t.binding.hasScheduledFrame, false);
          // Turning off motion during a new flight snaps all three channels,
          // not only the most recently changed control.
          await t.pumpWidget(app(1, last: true, progress: .9));
          await t.pump(frame);
          await t.pumpWidget(app(1, last: true, progress: .9, reduced: true));
          expect(_radius(t, _b), r0);
          expect(_groupRadius(t).bottomLeft.x, JournalLayout.groupRowRadius);
          expect(_progress(t), closeTo(.9, 1e-6));
          await t.pumpAndSettle();
          expect(t.binding.hasScheduledFrame, false);
          if (fps == 60) await _image(t, key, '${brightness.name}-$fps-final');
        },
      );
    }
  }
}
