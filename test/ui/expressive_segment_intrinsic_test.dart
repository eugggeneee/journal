import 'package:flutter/services.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    await (FontLoader(
      'RobotoFlex',
    )..addFont(rootBundle.load('assets/fonts/RobotoFlex.ttf'))).load();
  });

  for (final (width, scale) in [(400.0, 1.0), (320.0, 2.0)]) {
    testWidgets(
      'intrinsic Russian labels and connected motion: $width/$scale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = Size(width, 720);
        addTearDown(tester.view.reset);
        Motion.level = 0;
        addTearDown(() => Motion.level = 0);
        var selected = 0;
        final keys = {
          for (final i in [0, 1, 2]) i: ValueKey('part-$i'),
        };
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.themeFor('auto', Brightness.light),
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 720),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Align(
                    alignment: Alignment.topCenter,
                    child: StatefulBuilder(
                      builder: (context, update) => ExpressiveSwitch<int>(
                        segments: const [
                          ButtonSegment(value: 0, label: Text('Нет')),
                          ButtonSegment(value: 1, label: Text('Мягкая')),
                          ButtonSegment(value: 2, label: Text('Выразительная')),
                        ],
                        value: selected,
                        onChanged: (v) => update(() => selected = v),
                        segmentKeys: keys,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        Rect cell(int i) => tester.getRect(find.byKey(keys[i]!));
        void check() {
          for (final word in ['Нет', 'Мягкая', 'Выразительная']) {
            final paragraph = tester.renderObject<RenderParagraph>(
              find.text(word),
            );
            final boxes = paragraph.getBoxesForSelection(
              TextSelection(baseOffset: 0, extentOffset: word.length),
            );
            expect(boxes.isNotEmpty, isTrue);
            expect(boxes.map((box) => box.top).toSet().length, 1, reason: word);
          }
          expect(tester.takeException(), isNull);
        }

        check();
        final left = cell(0).left;
        final right = cell(2).right;
        final base = cell(0).width;
        final g = await tester.startGesture(cell(0).center);
        for (var i = 0; i < 16; i++) {
          await tester.pump(const Duration(milliseconds: 16));
          check();
          if (scale == 1) {
            expect(cell(0).left, closeTo(left, .01));
            expect(cell(2).right, closeTo(right, .01));
            expect(cell(0).right, lessThan(cell(1).left));
          }
        }
        if (scale == 1) expect(cell(0).width, greaterThan(base));
        await g.up();
        await tester.pumpAndSettle();
        check();
        expect(cell(0).width, closeTo(base, .01));
      },
    );
  }
}
