import 'dart:ui' as ui;

import 'package:flutter/rendering.dart' show RenderRepaintBoundary;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/navigation_ink.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final hz in [60, 120]) {
    for (final direction in TextDirection.values) {
      testWidgets(
        'Дальний переход не закрашивает промежуточные значки, $hz Гц $direction',
        (t) async {
          final key = GlobalKey();
          final step = Duration(microseconds: (1000000 / hz).round());
          Widget mount(int index) => MaterialApp(
            home: Center(
              child: Directionality(
                textDirection: direction,
                child: RepaintBoundary(
                  key: key,
                  child: SizedBox(
                    width: 320,
                    height: 64,
                    child: NavigationInk(
                      index: index,
                      count: 4,
                      enabled: true,
                      bar: (a, b, moving) => Row(
                        mainAxisAlignment: MainAxisAlignment.spaceAround,
                        children: [
                          for (int i = 0; i < 4; i++)
                            SizedBox(
                              width: 24,
                              height: 24,
                              key: i == 0
                                  ? a
                                  : i == 3
                                  ? b
                                  : null,
                            ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
          Future<List<int>?> pixels() => t.runAsync(() async {
            final image =
                await (key.currentContext!.findRenderObject()!
                        as RenderRepaintBoundary)
                    .toImage();
            try {
              return (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          });
          await t.pumpWidget(mount(0));
          await t.pumpWidget(mount(3));
          var crossed = false;
          for (var i = 1; i <= hz ~/ 3; i++) {
            await t.pump(step);
            final frame = (await pixels())!;
            int alpha(int x, int y) => frame[4 * (320 * y + x) + 3];
            for (final x in [120, 200]) {
              for (int y = 21; y <= 43; y++) {
                for (int j = x - 11; j <= x + 11; j++) {
                  if (alpha(j, y) != 0)
                    fail('Кадр $i: краска под транзитным значком ($j, $y)');
                }
              }
              if ([for (int y = 0; y < 20; y++) alpha(x, y)]
                  .any((v) => v > 127))
                crossed = true;
            }
            if (i == hz ~/ 12) {
              await t.pumpWidget(mount(0));
              expect(
                await pixels(),
                frame,
                reason: 'Смена цели в том же кадре',
              );
            }
          }
          expect(crossed, isTrue);
          await t.pumpAndSettle();
          expect(t.hasRunningAnimations, isFalse);
        },
      );
    }
  }
}
