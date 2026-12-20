import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';

void main() {
  testWidgets('вкладки появляются по первому открытию и сохраняют состояние', (
    tester,
  ) async {
    final mounts = <int>[];
    final children = List.generate(4, (i) => _Probe(i, mounts));
    Future<void> open(int index) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TabSwitcher(index: index, children: children),
        ),
      );
      await tester.pumpAndSettle();
    }

    await open(0);
    expect(mounts, [0]);
    await open(2);
    await open(0);
    expect(mounts, [0, 2]);
  });
}

class _Probe extends StatefulWidget {
  const _Probe(this.id, this.mounts);
  final int id;
  final List<int> mounts;
  @override
  State<_Probe> createState() => _ProbeState();
}

class _ProbeState extends State<_Probe> {
  @override
  void initState() {
    super.initState();
    widget.mounts.add(widget.id);
  }

  @override
  Widget build(BuildContext context) => Text('${widget.id}');
}
