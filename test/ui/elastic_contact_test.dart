import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/connected_band.dart';
import 'package:journal/ui/kit/animation/contact_drive.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/expressive.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final direction in TextDirection.values) {
    testWidgets('Три действия главной, обе границы и отмена · $direction', (
      t,
    ) async {
      final taps = <int>[];
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.themeFor('default', Brightness.light),
          home: Directionality(
            textDirection: direction,
            child: Center(
              child: SizedBox(
                width: 350,
                child: ConnectedBand.actions(
                  count: 3,
                  child: Row(
                    children: [
                      for (var i = 0; i < 3; i++) ...[
                        if (i != 0) const SizedBox(width: 4),
                        Expanded(
                          child: GroupTile(
                            index: i,
                            count: 3,
                            color: Colors.red,
                            onTap: () => taps.add(i),
                            child: Center(child: Text('$i')),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Finder cell(int i) => find.byType(GroupTile).at(i);
      List<Rect> surfaces() => [
        for (var i = 0; i < 3; i++)
          t.getRect(
            find
                .descendant(of: cell(i), matching: find.byType(DecoratedBox))
                .first,
          ),
      ]..sort((a, b) => a.left.compareTo(b.left));
      List<Rect> layout() => [
        for (var i = 0; i < 3; i++) ...[
          t.getRect(cell(i)),
          t.getRect(find.text('$i')),
        ],
      ];
      final rest = surfaces(), labels = layout();
      void check() {
        final s = surfaces();
        expect(s.first.left, rest.first.left);
        expect(s.last.right, rest.last.right);
        for (final i in [0, 1]) {
          expect(s[i + 1].left - s[i].right, closeTo(4, .001));
        }
        expect(layout(), labels);
      }

      final finger = await t.startGesture(t.getCenter(cell(1)));
      await t.pump();
      await t.pump(const Duration(milliseconds: 112));
      check();
      final held = surfaces();
      expect(held[1].width - rest[1].width, greaterThan(17));
      expect(held.first.width, closeTo(held.last.width, .001));
      await finger.cancel();
      await t.pump();
      expect(surfaces(), held);
      await t.tap(cell(2));
      await t.pump();
      for (var i = 0; i < 42; i++) {
        await t.pump(const Duration(milliseconds: 16));
        check();
      }
      expect(surfaces(), rest);
      expect(taps, [2]);
      expect(t.hasRunningAnimations, isFalse);
    });
  }

  for (final hz in [60, 120]) {
    final step = Duration(microseconds: (1000000 / hz).round());
    testWidgets(
      'Плечо разгружается позже касания и меняет направление без скачка · $hz Гц',
      (t) async {
        final drive = ContactDrive(t);
        addTearDown(drive.dispose);
        drive.press(strike: -.9);
        await t.pump();
        await t.pump(step * (hz ~/ 20));
        expect(drive.shear, greaterThan(.16));
        expect(drive.bias, lessThan(-.4));
        (double, double, double) sample() =>
            (drive.value, drive.core, drive.bias);
        final down = sample();
        drive.release(cancelled: false);
        expect(sample(), down);
        await t.pump();
        await t.pump(step * (hz ~/ 12));
        expect(drive.shear, lessThan(-.10));
        final regrab = sample();
        drive.press(strike: .9);
        expect(sample(), regrab);
        await t.pump();
        await t.pump(step * (hz ~/ 10));
        expect(drive.bias, greaterThan(.5));
        drive.release(cancelled: true);
        await t.pumpAndSettle(step);
        expect(sample(), (0.0, 0.0, 0.0));
        expect(t.binding.transientCallbackCount, 0);
      },
    );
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
