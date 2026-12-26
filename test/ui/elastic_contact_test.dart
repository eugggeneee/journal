import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/contact_drive.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final hz in [60, 120]) {
    final step = Duration(microseconds: (1000000 / hz).round());
    testWidgets('Импульс между кадрами и повторный захват · $hz Гц', (t) async {
      final drive = ContactDrive(t);
      addTearDown(drive.dispose);
      drive.press();
      drive.release(cancelled: true);
      expect(drive.isAnimating, isFalse);
      drive.press();
      drive.release(cancelled: false);
      expect(drive.value, 0);
      expect(drive.velocity, 0);
      await t.pump();
      await t.pump(step * (hz ~/ 20));
      expect(drive.value, inInclusiveRange(.72, .8));
      final x = drive.value, v = drive.velocity;
      expect(v, greaterThan(0));
      drive.press();
      expect(drive.value, x);
      expect(drive.velocity, v);
      await t.pump();
      await t.pump(step * 2);
      final x2 = drive.value, v2 = drive.velocity;
      drive.release(cancelled: false);
      expect(drive.value, x2);
      expect(drive.velocity, v2);
      await t.pump();
      await t.pump(const Duration(milliseconds: 155));
      expect(drive.value, lessThan(0));
      await t.pump(const Duration(milliseconds: 510));
      expect(drive.value, 0);
      expect(drive.velocity, 0);
      expect(drive.isAnimating, isFalse);
      expect(t.hasRunningAnimations, isFalse);
    });

    for (final rtl in [true, false]) {
      testWidgets('Быстрый выбор, границы и отключение · $hz Гц, rtl=$rtl', (
        t,
      ) async {
        var taps = 0;
        Widget host({bool os = false, int level = 0, int selected = 0}) =>
            MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(disableAnimations: os),
                child: MotionPolicy(
                  level: level,
                  child: Directionality(
                    textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                    child: Center(
                      child: SizedBox(
                        width: 340,
                        child: ExpressiveSwitch<int>(
                          segments: const [
                            ButtonSegment(value: 0, label: Text('A')),
                            ButtonSegment(value: 1, label: Text('B')),
                          ],
                          value: selected,
                          onChanged: (_) => taps++,
                          segmentKeys: const {
                            0: ValueKey('a'),
                            1: ValueKey('b'),
                          },
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            );
        final second = find.byKey(const ValueKey('b'));
        Rect paint() => t.getRect(
          find.descendant(of: second, matching: find.byType(Container)).first,
        );
        await t.pumpWidget(host());
        await t.pumpAndSettle();
        final rest = paint(),
            label = t.getRect(find.text('B')),
            hit = t.getRect(second);
        await t.tap(second);
        await t.pumpWidget(host(selected: 1));
        expect(paint(), rest);
        await t.pump(step * (hz ~/ 20));
        expect(paint().width - rest.width, greaterThan(16));
        expect(
          rtl ? paint().left : paint().right,
          rtl ? rest.left : rest.right,
        );
        expect(t.getRect(find.text('B')), label);
        expect(t.getRect(second), hit);
        expect(taps, 1);
        await t.pumpWidget(host(os: true, selected: 1));
        expect(paint(), rest);
        await t.pumpWidget(host());
        await t.pumpAndSettle();
        final hold = await t.startGesture(t.getCenter(second));
        await t.pump();
        await t.pump(step * (hz ~/ 10));
        expect(paint().width - rest.width, greaterThan(21));
        await t.pumpWidget(host(level: 2));
        expect(paint(), rest);
        await hold.cancel();
        await t.pumpAndSettle();
        expect(taps, 1);
        expect(t.hasRunningAnimations, isFalse);
      });
    }
  }
}
