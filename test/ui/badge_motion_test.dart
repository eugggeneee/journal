import 'package:flutter_test/flutter_test.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  testWidgets('уменьшение движения завершает перекраску значка сразу', (
    tester,
  ) async {
    Widget badge(Color color, bool off) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData(disableAnimations: off),
        child: CookieIcon(icon: Icons.refresh_rounded, fg: color),
      ),
    );
    await tester.pumpWidget(badge(Colors.red, false));
    await tester.pumpWidget(badge(Colors.blue, false));
    await tester.pump(const Duration(milliseconds: 40));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.refresh_rounded)).color,
      isNot(Colors.blue),
    );
    await tester.pumpWidget(badge(Colors.blue, true));
    expect(
      tester.widget<Icon>(find.byIcon(Icons.refresh_rounded)).color,
      Colors.blue,
    );
    await tester.pumpAndSettle();
  });
}
