import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/home/hero_reading.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/shapes.dart';
import 'package:journal/ui/kit/foundation/journal_theme.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const badge = ValueKey('morph-badge');
  Future<void> mount(
    WidgetTester t,
    JournalShape shape, {
    bool reduced = false,
  }) => t.pumpWidget(
    MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: reduced),
        child: Scaffold(
          body: Center(
            child: HomePhaseBadge(
              key: badge,
              tone: const Tone(Colors.black, Colors.white),
              shape: shape,
              child: Text(shape.name),
            ),
          ),
        ),
      ),
    ),
  );
  List<bool> silhouette(ShapeBorder shape) {
    final path = shape.getOuterPath(const Rect.fromLTWH(0, 0, 48, 48));
    return [
      for (var y = 0; y < 48; y++)
        for (var x = 0; x < 48; x++) path.contains(Offset(x + .37, y + .37)),
    ];
  }

  List<bool> rendered(WidgetTester t) {
    final decorated = t.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byKey(badge),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    return silhouette((decorated.decoration as ShapeDecoration).shape);
  }

  testWidgets(
    'Material-форма действительно морфится, третий силуэт не прыгает',
    (t) async {
      Motion.level = 0;
      await mount(t, JournalShape.cookie);
      await t.pumpAndSettle();
      final original = rendered(t), rect = t.getRect(find.byKey(badge));
      await mount(t, JournalShape.clover);
      expect(rendered(t), original);
      await t.pump(const Duration(milliseconds: 95));
      final midway = rendered(t);
      expect(midway, isNot(original));
      expect(midway, isNot(silhouette(expressiveShape(JournalShape.clover))));
      await mount(t, JournalShape.sunny);
      expect(rendered(t), midway);
      expect(find.text('sunny'), findsOneWidget);
      expect(find.text('clover'), findsNothing);
      await t.pumpAndSettle();
      expect(rendered(t), silhouette(expressiveShape(JournalShape.sunny)));
      expect(t.getRect(find.byKey(badge)), rect);
      expect(t.hasRunningAnimations, isFalse);
    },
  );
  testWidgets('реверс и выключение движения не меняют геометрию мгновенно', (
    t,
  ) async {
    await mount(t, JournalShape.cookie);
    await mount(t, JournalShape.clover);
    await t.pump(const Duration(milliseconds: 75));
    final midway = rendered(t);
    await mount(t, JournalShape.cookie);
    expect(rendered(t), midway);
    await t.pump(const Duration(milliseconds: 32));
    await mount(t, JournalShape.squircle, reduced: true);
    expect(rendered(t), silhouette(expressiveShape(JournalShape.squircle)));
    expect(t.hasRunningAnimations, isFalse);
    expect(t.takeException(), isNull);
  });
}
