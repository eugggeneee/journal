import "package:flutter/rendering.dart" show RenderStack, PaintingContext;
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

/// Both faces keep their *final* line breaks. Only the paper moves. This
/// stack has no controller and never owns a focusable or semantic element.
class DayHeaderFold extends Stack {
  DayHeaderFold({
    super.key,
    required this.phase,
    required Widget compact,
    required Widget wide,
  }) : super(
         alignment: Alignment.topLeft,
         clipBehavior: Clip.none,
         fit: StackFit.passthrough,
         children: [if (phase < 1) compact, if (phase > 0) wide],
       );
  final double phase;

  @override
  RenderStack createRenderObject(BuildContext context) =>
      _FoldStack(phase, Directionality.of(context));

  @override
  void updateRenderObject(BuildContext context, RenderStack renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _FoldStack).phase = phase;
  }
}

class _FoldStack extends RenderStack {
  _FoldStack(this._phase, TextDirection direction)
    : super(
        fit: StackFit.passthrough,
        alignment: Alignment.topLeft,
        textDirection: direction,
        clipBehavior: Clip.none,
      );
  double _phase;
  set phase(double value) {
    if (value == _phase) return;
    _phase = value;
    markNeedsLayout();
  }

  Size _blend(Size a, Size b) =>
      Size(a.width, a.height + (b.height - a.height) * _phase);

  @override
  Size computeDryLayout(BoxConstraints constraints) => _blend(
    firstChild!.getDryLayout(constraints),
    lastChild!.getDryLayout(constraints),
  );
  @override
  void performLayout() {
    super.performLayout();
    size = constraints.constrain(_blend(firstChild!.size, lastChild!.size));
  }

  @override
  void paintStack(PaintingContext context, Offset offset) {
    if (childCount == 1) {
      super.paintStack(context, offset);
      return;
    }
    // A convex crease rolls in from the action edge. The two sides of the
    // fold never print on top of each other, even at a mid-flight reversal.
    final u = ((_phase - .19) / .62).clamp(0.0, 1.0);
    final t = u * u * (3 - 2 * u);
    final w = size.width, h = size.height;
    final rtl = textDirection == TextDirection.rtl;
    final seam = w * (rtl ? t : 1 - t);
    final bow = (rtl ? 1 : -1) * t * (1 - t) * w * .45;
    final bounds = Offset.zero & size;
    void side(RenderBox face, bool front) {
      final edge = front != rtl ? w : 0.0;
      final page = Path()
        ..moveTo(edge, 0)
        ..lineTo(seam, 0)
        ..cubicTo(seam + bow, h * .23, seam + bow, h * .65, seam, h)
        ..lineTo(edge, h)
        ..close();
      final drift = (rtl ? -1 : 1) * (front ? 1 - t : -t);
      context.pushClipPath(needsCompositing, offset, bounds, page, (
        ctx,
        origin,
      ) {
        ctx.paintChild(face, origin + Offset(12 * drift, 3 * drift));
      });
    }

    if (t < 1) side(firstChild!, false);
    if (t > 0) side(lastChild!, true);
  }
}
