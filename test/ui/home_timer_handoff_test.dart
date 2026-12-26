import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/home/home_timer_handoff.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final dir in TextDirection.values) {
    testWidgets(
      'Отсчёт не пересекается и не обрезается в кадрах сворачивания: ${dir.name}',
      (t) async {
        final progress = ValueNotifier(1.0);
        const fullKey = ValueKey('full-paint'),
            smallKey = ValueKey('small-paint');
        await t.pumpWidget(
          Directionality(
            textDirection: dir,
            child: Center(
              child: SizedBox(
                width: 264,
                child: ValueListenableBuilder<double>(
                  valueListenable: progress,
                  builder: (_, amount, _) => HomeTimerHandoff(
                    open: amount,
                    compact: const SizedBox(
                      key: smallKey,
                      width: 264,
                      height: 32,
                    ),
                    expanded: const SizedBox(
                      key: fullKey,
                      width: 264,
                      height: 140,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final morph = find.byType(HomeTimerHandoff);
        for (final amount in [
          1.0,
          .90,
          .63,
          .40,
          .46284,
          .49,
          .48,
          .56,
          .45,
          .36,
          .15,
          0.0,
        ]) {
          progress.value = amount;
          await t.pump();
          final bounds = t.getRect(morph);
          expect(bounds.height, closeTo(32 + 108 * amount, 1e-6));
          final small = find.byKey(smallKey), full = find.byKey(fullKey);
          for (final source in [small, full]) {
            if (source.evaluate().isEmpty) continue;
            final area = t.getRect(source);
            expect(area.top, greaterThanOrEqualTo(bounds.top - .0001));
            expect(area.bottom, lessThanOrEqualTo(bounds.bottom + .0001));
            expect(
              dir == TextDirection.ltr ? area.left : area.right,
              closeTo(
                dir == TextDirection.ltr ? bounds.left : bounds.right,
                .0001,
              ),
            );
          }
          if (amount > 0 && amount < 1) {
            final compactInk = t
                .widget<Opacity>(find.byKey(const ValueKey('compact-reading')))
                .opacity;
            final expandedInk = t
                .widget<Opacity>(find.byKey(const ValueKey('expanded-reading')))
                .opacity;
            expect([compactInk, expandedInk], contains(greaterThan(.70)));
            if (amount == .40 || amount == .46284) {
              expect(
                expandedInk,
                0,
                reason: 'Не оставляем над готовой плашкой микроскопический дубль цифр',
              );
              expect(compactInk, 1);
            }
            expect(
              t.getRect(full).bottom,
              lessThanOrEqualTo(t.getRect(small).top + .0001),
            );
          }
        }
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        progress.dispose();
      },
    );
  }
}
