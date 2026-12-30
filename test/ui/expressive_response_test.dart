import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final rtl in [true, false]) {
    testWidgets('Соседи уступают ширину, фокус и отмена • rtl=$rtl', (t) async {
      final taps = <int>[];
      Widget host({bool enabled = true, bool quiet = false}) => MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: quiet),
          child: Directionality(
            textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
            child: Center(
              child: SizedBox(
                width: 304,
                child: ExpressiveSwitch<int>(
                  segments: [
                    for (int i = 0; i < 3; i++)
                      ButtonSegment(
                        value: i,
                        label: Text('$i'),
                        icon: const Icon(Icons.star_border),
                        enabled: i != 1 || enabled,
                      ),
                  ],
                  value: 0,
                  onChanged: taps.add,
                  segmentKeys: {
                    for (int i = 0; i < 3; i++) i: ValueKey('slot-$i'),
                  },
                ),
              ),
            ),
          ),
        ),
      );
      Finder cell(int i) => find.byKey(ValueKey('slot-$i'));
      Finder paint(int i) =>
          find.descendant(of: cell(i), matching: find.byType(Container)).first;
      Rect surface(int i) => t.getRect(paint(i));
      Color fill(int i) =>
          (t.widget<Container>(paint(i)).decoration! as BoxDecoration).color!;
      await t.pumpWidget(host());
      await t.pumpAndSettle();
      final rest = [for (int i = 0; i < 3; i++) surface(i)];
      final neutral = fill(1);
      for (final i in [0, 1, 2]) {
        final slot = t.getRect(cell(i));
        final label = t.getRect(find.text('$i'));
        final touch = await t.startGesture(slot.center);
        await t.pump();
        await t.pump(const Duration(milliseconds: 350));
        expect(surface(i).width / rest[i].width, closeTo(1.15, .008));
        expect(t.getRect(cell(i)), slot);
        expect(t.getRect(find.text('$i')), label);
        if (i == 1) {
          expect(fill(1), isNot(neutral));
          expect(
            rest[0].width - surface(0).width,
            closeTo(rest[2].width - surface(2).width, .01),
          );
        }
        final pressed = surface(i);
        await touch.cancel();
        await t.pump();
        expect(surface(i), pressed);
        await t.pumpAndSettle();
        expect(surface(i), rest[i]);
      }
      final finger = await t.startGesture(t.getCenter(cell(1)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      await t.pumpWidget(host(enabled: false));
      await finger.up();
      await t.pumpAndSettle();
      expect(surface(1), rest[1]);
      expect(fill(1), isNot(neutral));
      expect(taps, isEmpty);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      await t.sendKeyEvent(LogicalKeyboardKey.enter);
      await t.pumpAndSettle();
      expect(taps, [2]);
      await t.pumpWidget(host(quiet: true));
      final still = await t.startGesture(t.getCenter(cell(1)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      expect(surface(1), rest[1]);
      await still.cancel();
      await t.pumpAndSettle();
      expect(t.hasRunningAnimations, isFalse);
    });
  }
}
