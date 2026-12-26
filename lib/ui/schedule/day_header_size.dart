import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';

/// Smooths only the height of the title block. The tappable header and its
/// focus/semantics node stay in place while the details reveal independently.
class DayHeaderSize extends StatelessWidget {
  const DayHeaderSize({super.key, required this.child, this.expanded = true});

  final Widget child;
  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final active =
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    // Keep the live title subtree across a system motion toggle or a
    // temporarily covered route. MotionSize snaps without remounting it.
    return MotionSize(
      duration: active ? Motion.ms(expanded ? 248 : 192) : Duration.zero,
      curve: Motion.standard,
      alignment: AlignmentDirectional.topStart,
      child: child,
    );
  }
}
