import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The visible clock resamples on resume. Settle both presentations and
/// their captions together for that first frame: the last pre-sleep value
/// is no longer a meaningful starting point for a transition.
class HomeTimerHandoff extends StatefulWidget {
  const HomeTimerHandoff({
    super.key,
    required this.open,
    required this.compact,
    required this.expanded,
  });
  final double open;
  final Widget compact, expanded;

  @override
  State<HomeTimerHandoff> createState() => _HomeTimerHandoffState();
}

class _HomeTimerHandoffState extends State<HomeTimerHandoff> {
  late final AppLifecycleListener _lifecycle;
  bool _resuming = false;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        if (_resuming) return;
        setState(() => _resuming = true);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(() => _resuming = false);
        });
      },
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TickerMode(
    enabled: !_resuming,
    child: _TimerSlot(
      open: widget.open,
      compact: widget.compact,
      expanded: widget.expanded,
    ),
  );
}

/// Both readings are measured at their natural width. Unlike two stacked
/// height factors a partial fold never cuts through the numerals or pill.
class _TimerSlot extends MultiChildRenderObjectWidget {
  _TimerSlot({
    required double open,
    required Widget compact,
    required Widget expanded,
  }) : _open = open,
       super(
         children: [
           if (open < 1)
             Opacity(
               key: const ValueKey('compact-reading'),
               opacity: _coverage(1 - _blend(open)),
               child: compact,
             ),
           if (open > 0)
             Opacity(
               key: const ValueKey('expanded-reading'),
               opacity: _coverage(_blend(open)),
               child: expanded,
             ),
         ],
       );
  final double _open;
  // At tiny geometric scales the secondary treatment would become grey dust
  // above the legible one. Transfer ink only between useful scales; the
  // dominant reading stays at least 70% opaque across the whole handoff.
  static double _coverage(double share) {
    final t = ((share - .39) / .22).clamp(0.0, 1.0);
    final smooth = t * t * (3 - 2 * t);
    return math.sin(smooth * math.pi / 2);
  }

  static double _blend(double open) {
    final t = ((open - .31) / .36).clamp(0.0, 1.0);
    return t * t * (3 - 2 * t);
  }

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _Handoff(_open, Directionality.of(context));
  @override
  void updateRenderObject(BuildContext context, _Handoff renderObject) {
    renderObject.update(_open, Directionality.of(context));
  }
}

class _HandoffData extends ContainerBoxParentData<RenderBox> {
  double scale = 1;
  final layer = LayerHandle<TransformLayer>();
}

class _Handoff extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _HandoffData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _HandoffData> {
  _Handoff(this._open, this._direction);
  double _open;
  TextDirection _direction;
  void update(double open, TextDirection direction) {
    if (open == _open && direction == _direction) return;
    _open = open;
    _direction = direction;
    markNeedsLayout();
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _HandoffData) child.parentData = _HandoffData();
  }

  double _height(double small, double full) => small + (full - small) * _open;
  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final first = firstChild;
    if (first == null) return constraints.smallest;
    final natural = BoxConstraints(
      minWidth: constraints.minWidth,
      maxWidth: constraints.maxWidth,
    );
    final a = first.getDryLayout(natural);
    final last = lastChild!;
    if (first == last) return constraints.constrain(a);
    final b = last.getDryLayout(natural);
    return constraints.constrain(
      Size(math.max(a.width, b.width), _height(a.height, b.height)),
    );
  }

  @override
  void performLayout() {
    final first = firstChild;
    if (first == null) {
      size = constraints.smallest;
      return;
    }
    final natural = BoxConstraints(
      minWidth: constraints.minWidth,
      maxWidth: constraints.maxWidth,
    );
    final last = lastChild!;
    first.layout(natural, parentUsesSize: true);
    if (first == last) {
      size = constraints.constrain(first.size);
      final pd = first.parentData! as _HandoffData;
      pd
        ..scale = 1
        ..offset = Offset.zero;
      return;
    }
    last.layout(natural, parentUsesSize: true);
    size = constraints.constrain(
      Size(
        math.max(first.size.width, last.size.width),
        _height(first.size.height, last.size.height),
      ),
    );
    // Two separate optical lanes meet on the same leading anchor. The pill
    // never sits on top of a ghost of the large Journal digits, even when a
    // tap reverses the flight at exactly its transfer point.
    final full = _TimerSlot._blend(_open);
    final fullScale = math.min(
      1.0,
      full * size.height / math.max(1, last.size.height),
    );
    final compactScale = math.min(
      1.0,
      (1 - full) * size.height / math.max(1, first.size.height),
    );
    final fullHeight = last.size.height * fullScale;
    final start =
        (size.height - fullHeight - first.size.height * compactScale) * .5;
    void place(RenderBox child, double scale, double y) {
      final pd = child.parentData! as _HandoffData;
      final x = _direction == TextDirection.rtl
          ? size.width - child.size.width * scale
          : 0.0;
      pd
        ..scale = scale
        ..offset = Offset(x, y);
    }

    place(last, fullScale, start);
    place(first, compactScale, start + fullHeight);
  }

  Matrix4 _transform(RenderBox child) {
    final pd = child.parentData! as _HandoffData;
    return Matrix4.identity()
      ..translateByDouble(pd.offset.dx, pd.offset.dy, 0, 1)
      ..scaleByDouble(pd.scale, pd.scale, 1, 1);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    var child = firstChild;
    while (child != null) {
      final painting = child;
      final pd = child.parentData! as _HandoffData;
      if (pd.scale <= 0) {
        pd.layer.layer = null;
      } else if (pd.scale == 1) {
        pd.layer.layer = null;
        context.paintChild(child, offset + pd.offset);
      } else {
        pd.layer.layer = context.pushTransform(
          needsCompositing,
          offset,
          _transform(child),
          (ctx, at) => ctx.paintChild(painting, at),
          oldLayer: pd.layer.layer,
        );
      }
      child = pd.nextSibling;
    }
  }

  @override
  void dropChild(RenderObject child) {
    (child.parentData! as _HandoffData).layer.layer = null;
    super.dropChild(child);
  }

  @override
  void dispose() {
    visitChildren((child) {
      (child.parentData! as _HandoffData).layer.layer = null;
    });
    super.dispose();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) =>
      transform.multiply(_transform(child));
  // These are two visual renderings of one non-interactive parent Semantics.
  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      false;
}
