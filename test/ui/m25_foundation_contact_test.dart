import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:material_ui/material_ui.dart';

const _current = ValueKey('contact-current');
const _journal = ValueKey('contact-journal');
const _row = ValueKey('contact-row');

Widget _host(
  Widget child, {
  int level = 0,
  bool reduce = false,
  bool visible = true,
  double textScale = 1,
  TextDirection direction = TextDirection.ltr,
}) => MaterialApp(
  theme: ThemeData(
    splashFactory: NoSplash.splashFactory,
    highlightColor: Colors.transparent,
  ),
  home: Scaffold(
    body: Builder(
      builder: (context) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          disableAnimations: reduce,
          textScaler: TextScaler.linear(textScale),
        ),
        child: MotionPolicy(
          level: level,
          child: TickerMode(
            enabled: visible,
            child: Directionality(
              textDirection: direction,
              child: Center(child: child),
            ),
          ),
        ),
      ),
    ),
  ),
);

BorderRadius _radius(WidgetTester t, Key key) {
  final scope = find.byKey(key);
  if (key == _row) {
    return t
            .widget<ClipRRect>(
              find
                  .descendant(of: scope, matching: find.byType(ClipRRect))
                  .first,
            )
            .borderRadius
        as BorderRadius;
  }
  return t
          .widgetList<Container>(
            find.descendant(of: scope, matching: find.byType(Container)),
          )
          .map((w) => w.decoration)
          .whereType<BoxDecoration>()
          .first
          .borderRadius!
      as BorderRadius;
}

Future<Uint8List> _pixels(WidgetTester t, GlobalKey key) async =>
    (await t.runAsync(() async {
      final render =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final image = await render.toImage(pixelRatio: 1);
      try {
        final bytes = (await image.toByteData(
          format: ui.ImageByteFormat.rawRgba,
        ))!;
        return Uint8List.view(
          bytes.buffer,
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
      } finally {
        image.dispose();
      }
    }))!;

void main() {
  testWidgets(
    'контур реально меняет пиксели плеча, но не центральную надпись',
    (t) async {
      final capture = GlobalKey();
      await t.pumpWidget(
        _host(
          RepaintBoundary(
            key: capture,
            child: SizedBox(
              width: 184,
              height: 56,
              child: ColoredBox(
                color: Colors.black,
                child: PressScale.contour(
                  builder: (context, amount, child) => ClipRRect(
                    borderRadius: contactCorners(
                      BorderRadius.circular(100),
                      amount,
                    ),
                    child: child,
                  ),
                  child: const ColoredBox(
                    color: Colors.white,
                    child: Center(child: Text('Пары')),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final initial = await _pixels(t, capture);
      final down = await t.startGesture(t.getCenter(find.text('Пары')));
      await t.pump();
      await t.pump(const Duration(milliseconds: 68));
      final pressed = await _pixels(t, capture);
      var contourPixels = 0, interiorPixels = 0;
      for (var y = 0; y < 56; y++) {
        for (var x = 0; x < 184; x++) {
          final offset = (y * 184 + x) * 4;
          if (initial[offset] == pressed[offset]) continue;
          if (x < 32 || x >= 152) {
            contourPixels++;
          } else {
            interiorPixels++;
          }
        }
      }
      expect(contourPixels, greaterThan(100));
      expect(interiorPixels, 0);
      await down.up();
      await t.pumpAndSettle();
      expect(await _pixels(t, capture), orderedEquals(initial));
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  for (final hz in [60, 120]) {
    testWidgets('реальные сегменты и строки, прерывание на ${hz} Гц', (
      t,
    ) async {
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 740);
      addTearDown(t.view.reset);
      final frame = Duration(microseconds: (1000000 / hz).round());
      var rowTaps = 0, chosen = -1;
      await t.pumpWidget(
        _host(
          SizedBox(
            width: 288,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExpressiveSwitch<int>(
                  segments: const [
                    ButtonSegment(value: 0, label: Text('Предметы')),
                    ButtonSegment(value: 1, label: Text('Журнал')),
                  ],
                  value: 0,
                  onChanged: (v) => chosen = v,
                  segmentKeys: const {0: _current, 1: _journal},
                ),
                SegmentCard(
                  key: _row,
                  index: 0,
                  count: 2,
                  appear: false,
                  onTap: () => rowTaps++,
                  child: const SizedBox(
                    width: double.infinity,
                    height: 88,
                    child: Center(child: Text('Пара')),
                  ),
                ),
              ],
            ),
          ),
          textScale: 2,
          direction: TextDirection.rtl,
        ),
      );
      await t.pumpAndSettle();
      for (final (key, label) in [
        (_current, 'Предметы'),
        (_journal, 'Журнал'),
        (_row, 'Пара'),
      ]) {
        final box = t.getRect(find.byKey(key));
        final ink = t.getRect(find.text(label));
        final original = _radius(t, key);
        final down = await t.startGesture(box.center);
        await t.pump();
        await t.pump(frame * 2);
        final inFlight = _radius(t, key);
        expect(inFlight, isNot(original));
        expect(t.getRect(find.text(label)), ink);
        expect(t.getRect(find.byKey(key)), box);
        await down.cancel();
        await t.pump();
        expect(_radius(t, key), inFlight);
        await t.pump(frame);
        final returned = _radius(t, key);
        final repress = await t.startGesture(box.center);
        await t.pump();
        expect(_radius(t, key), returned);
        await t.pump(frame);
        await repress.up();
        await t.pumpAndSettle();
        expect(_radius(t, key), original);
      }
      expect(chosen, 1);
      expect(rowTaps, 1);
      expect(t.takeException(), isNull);
      expect(t.binding.transientCallbackCount, 0);
    });
  }

  testWidgets(
    'стык списка рисует текущую геометрию, а не отстающую копию пружины',
    (t) async {
      const key = ValueKey('contact-join');
      Widget frame(bool last, {bool reduced = false}) => _host(
        JournalGroupRow(
          key: key,
          first: true,
          last: last,
          child: const SizedBox(height: 64, width: 180),
        ),
        reduce: reduced,
      );
      final group = find.byKey(key);
      BorderRadius sampled() =>
          t
                  .widget<Material>(
                    find
                        .descendant(of: group, matching: find.byType(Material))
                        .first,
                  )
                  .borderRadius!
              as BorderRadius;
      BorderRadius painted() {
        final owner = find
            .descendant(of: group, matching: find.byType(PhysicalShape))
            .first;
        final render = t.renderObject<RenderPhysicalShape>(owner);
        final clipper = render.clipper! as ShapeBorderClipper;
        return (clipper.shape as RoundedRectangleBorder).borderRadius
            as BorderRadius;
      }

      await t.pumpWidget(frame(false));
      await t.pumpAndSettle();
      final rest = sampled();
      expect(painted(), rest);
      await t.pumpWidget(frame(true));
      for (var i = 0; i < 7; i++) {
        await t.pump(const Duration(microseconds: 8333));
        expect(sampled(), isNot(rest));
        expect(painted(), sampled());
      }
      await t.pumpWidget(frame(true, reduced: true));
      expect(painted(), sampled());
      expect(t.binding.transientCallbackCount, 0);
    },
  );

  testWidgets('домашняя плитка сохраняет рабочий край и скорость при отмене', (
    t,
  ) async {
    const tile = ValueKey('contact-home-metric');
    var hits = 0;
    await t.pumpWidget(
      _host(
        SizedBox(
          width: 164,
          child: GroupTile(
            key: tile,
            color: Colors.indigo,
            index: 0,
            count: 3,
            onTap: () => hits++,
            child: const Center(child: Text('Средний балл')),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    final finder = find.byKey(tile);
    final face = find
        .descendant(of: finder, matching: find.byType(Material))
        .first;
    BorderRadius radius() =>
        t.widget<Material>(face).borderRadius! as BorderRadius;
    final rest = radius();
    final rect = t.getRect(finder);
    // В самом краю прямой грани сохранена первоначальная зона нажатия.
    final contact = rect.centerRight - const Offset(2, 0);
    final down = await t.startGesture(contact);
    await t.pump();
    await t.pump(const Duration(milliseconds: 32));
    final prior = radius().topLeft.x;
    const dt = Duration(milliseconds: 1);
    await t.pump(dt);
    final atRelease = radius().topLeft.x;
    final incoming = atRelease - prior;
    expect(incoming, lessThan(-.01));
    await down.up();
    await t.pump();
    expect(radius().topLeft.x, closeTo(atRelease, 1e-8));
    await t.pump(dt);
    final outgoing = radius().topLeft.x - atRelease;
    // Новая цель не успевает развернуть скорость за один кадр обратного хода.
    expect(outgoing / incoming, inInclusiveRange(.72, 1.15));
    expect(hits, 1);
    await t.pumpAndSettle();
    expect(radius(), rest);
    expect(t.getRect(finder), rect);
    expect(t.binding.transientCallbackCount, 0);
  });

  testWidgets(
    'шторка, спокойный режим и Reduce отменяют удержание без хвоста',
    (t) async {
      double sample = 0;
      final control = PressScale.contour(
        builder: (context, amount, child) {
          sample = amount;
          return child!;
        },
        child: const SizedBox(width: 120, height: 56),
      );
      for (final (level, reduce, visible) in [
        (1, false, true),
        (2, false, true),
        (0, true, true),
        (0, false, false),
      ]) {
        await t.pumpWidget(_host(control));
        final down = await t.startGesture(t.getCenter(find.byType(PressScale)));
        await t.pump();
        await t.pump(const Duration(milliseconds: 32));
        expect(sample, greaterThan(.1));
        await t.pumpWidget(
          _host(control, level: level, reduce: reduce, visible: visible),
        );
        expect(sample, 0);
        await t.pumpWidget(_host(control));
        expect(sample, 0);
        await down.up();
        await t.pumpAndSettle();
        expect(sample, 0);
        expect(t.binding.transientCallbackCount, 0);
      }
    },
  );
}
