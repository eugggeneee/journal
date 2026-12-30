import 'package:material_ui/material_ui.dart';

/// Announce the step on the existing group without reserving a visual row.
class StartStep extends StatelessWidget {
  const StartStep({
    super.key,
    required this.index,
    required this.count,
    required this.child,
  }) : assert(index >= 0 && index < count);

  final int index;
  final int count;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    explicitChildNodes: true,
    label: 'Шаг ${index + 1} из $count',
    child: child,
  );
}
