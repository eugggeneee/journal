import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/reveal.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final kind in ['size', 'smooth', 'swap']) {
    testWidgets(
      '$kind: active editor, caret and selection survive reduction mid-flight; outgoing actions vanish',
      (tester) async {
        var rev = 0, reduced = false;
        double height = 110;
        late StateSetter update;
        Widget view() => MaterialApp(
          home: StatefulBuilder(
            builder: (context, set) {
              update = set;
              final field = SizedBox(
                key: ValueKey(kind == 'size' ? 'size-stable' : 'editor-$rev'),
                width: 240,
                height: height,
                child: Column(
                  children: [
                    TextField(
                      key: ValueKey('field-${kind == 'size' ? 0 : rev}'),
                    ),
                    TextButton(onPressed: () {}, child: Text('Действие $rev')),
                  ],
                ),
              );
              return MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduced),
                child: Scaffold(
                  body: Align(
                    alignment: Alignment.topLeft,
                    child: switch (kind) {
                      'size' => MotionSize(
                        duration: const Duration(milliseconds: 300),
                        child: field,
                      ),
                      'smooth' => Smooth(child: field),
                      _ => Swap(child: field),
                    },
                  ),
                ),
              );
            },
          ),
        );
        await tester.pumpWidget(view());
        await tester.pumpAndSettle();
        update(() {
          height = 180;
          rev = 1;
        });
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 45));
        final field = find.byKey(ValueKey('field-${kind == 'size' ? 0 : 1}'));
        final editing = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        await tester.showKeyboard(field);
        tester.testTextInput.updateEditingValue(
          const TextEditingValue(
            text: 'Практика',
            selection: TextSelection(baseOffset: 2, extentOffset: 5),
          ),
        );
        await tester.pump();
        final before = tester.state<EditableTextState>(editing);
        final controller = before.widget.controller,
            focus = before.widget.focusNode;
        expect(focus.hasFocus, isTrue);
        update(() => reduced = true);
        await tester.pump();
        expect(tester.state(editing), same(before));
        expect(before.widget.controller, same(controller));
        expect(
          controller.value,
          const TextEditingValue(
            text: 'Практика',
            selection: TextSelection(baseOffset: 2, extentOffset: 5),
          ),
        );
        expect(before.widget.focusNode, same(focus));
        expect(focus.hasFocus, isTrue);
        expect(find.text('Действие 0'), findsNothing);
        if (kind != 'swap')
          expect(tester.getSize(find.byType(MotionSize)).height, 180);
        update(() => reduced = false);
        await tester.pump();
        expect(tester.state(editing), same(before));
        expect(focus.hasFocus, isTrue);
        expect(tester.takeException(), isNull);
      },
    );
  }
}
