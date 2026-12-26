import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/home/hero_reading.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/shapes.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('Знак фазы: настоящий морф, тройная смена без подмены контура', (
    t,
  ) async {
    const tone = Tone(Colors.black, Colors.white);
    const box = Rect.fromLTWH(0, 0, 48, 48);
    final target = ValueNotifier(JournalShape.cookie);
    final reduce = ValueNotifier(false);
    Motion.level = 0;
    await t.pumpWidget(
      MaterialApp(
        builder: (context, navigator) => ValueListenableBuilder<bool>(
          valueListenable: reduce,
          child: navigator,
          builder: (context, value, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: value),
            child: child!,
          ),
        ),
        home: ValueListenableBuilder<JournalShape>(
          valueListenable: target,
          builder: (_, shape, _) => Center(
            child: HomePhaseBadge(
              tone: tone,
              shape: shape,
              child: Text(shape.name),
            ),
          ),
        ),
      ),
    );
    final badge = find.byType(HomePhaseBadge);
    Path outline() {
      final tile = t.widget<Container>(
        find.descendant(of: badge, matching: find.byType(Container)),
      );
      return (tile.decoration! as ShapeDecoration).shape.getOuterPath(box);
    }

    List<int> ink(Path p) => [
      for (var y = .5; y < 48; y += 1)
        for (var x = .5; x < 48; x += 1)
          if (p.contains(Offset(x, y))) (y * 48 + x).floor(),
    ];
    List<int> native(JournalShape s) =>
        ink(expressiveShape(s).getOuterPath(box));
    final origin = t.getRect(badge);
    expect(ink(outline()), native(JournalShape.cookie));
    for (final (shape, ms) in [
      (JournalShape.clover, 30),
      (JournalShape.squircle, 52),
      (JournalShape.clover, 45),
      (JournalShape.sunny, 32),
    ]) {
      final before = ink(outline());
      target.value = shape;
      await t.pump();
      expect(
        ink(outline()),
        before,
        reason: 'В первый кадр виден нарисованный контур',
      );
      expect(find.text(shape.name), findsOneWidget);
      await t.pump(Duration(milliseconds: ms));
      expect(ink(outline()), isNot(before));
      expect(t.getRect(badge), origin);
    }
    await t.pumpAndSettle();
    expect(ink(outline()), native(JournalShape.sunny));
    expect(t.hasRunningAnimations, isFalse);
    target.value = JournalShape.softCookie;
    await t.pump();
    await t.pump(const Duration(milliseconds: 32));
    reduce.value = true;
    await t.pump();
    expect(ink(outline()), native(JournalShape.softCookie));
    expect(t.hasRunningAnimations, isFalse);
    expect(t.takeException(), isNull);
    await t.pumpWidget(const SizedBox.shrink());
    target.dispose();
    reduce.dispose();
  });
}
