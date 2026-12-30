import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// The digits own an invariant, start-aligned coordinate system. The caption
/// makes space only for the hour format; minute-only readings keep the
/// original composition and the same large face.
class CountdownLane extends MultiChildRenderObjectWidget {
  CountdownLane({
    super.key,
    required this.progress,
    required this.clockHeight,
    required this.minuteWidth,
    required this.hourWidth,
    required this.longHourWidth,
    required this.direction,
    required Widget face,
    required Widget caption,
    required Widget deadline,
  }) : super(children: [face, caption, deadline]);

  /// 0 = minutes, 1 = h:mm, 2 = hh:mm. One spring drives the two
  /// changes in footprint and can reverse without exchanging children.
  final double progress;
  final double clockHeight, minuteWidth, hourWidth, longHourWidth;
  final TextDirection direction;

  @override
  RenderObject createRenderObject(BuildContext context) => _Lane(this);

  @override
  void updateRenderObject(BuildContext context, covariant _Lane renderObject) {
    renderObject.config = this;
  }
}

class _LaneData extends ContainerBoxParentData<RenderBox> {}

class _Lane extends RenderBox
    with
        ContainerRenderObjectMixin<RenderBox, _LaneData>,
        RenderBoxContainerDefaultsMixin<RenderBox, _LaneData> {
  _Lane(this._config);
  CountdownLane _config;
  set config(CountdownLane value) {
    final old = _config;
    _config = value;
    if (old.progress != value.progress ||
        old.clockHeight != value.clockHeight ||
        old.minuteWidth != value.minuteWidth ||
        old.hourWidth != value.hourWidth ||
        old.longHourWidth != value.longHourWidth ||
        old.direction != value.direction) {
      markNeedsLayout();
    }
  }

  @override
  void setupParentData(RenderBox child) {
    if (child.parentData is! _LaneData) child.parentData = _LaneData();
  }

  // Make room for incoming ink before it opens. The paused or departing
  // face keeps the entire two-hour-digit coordinate system.
  double _reveal(double value) {
    final t = value.clamp(0.0, 1.0);
    return t * (2 - t);
  }

  @override
  void performLayout() {
    final face = firstChild!;
    final caption = childAfter(face)!;
    final deadline = childAfter(caption)!;
    final c = _config;
    final w = constraints.maxWidth;
    const gap = 9.0;
    final x =
        c.minuteWidth +
        gap +
        (c.hourWidth - c.minuteWidth) * _reveal(c.progress) +
        (c.longHourWidth - c.hourWidth) * _reveal(c.progress - 1);
    final width = math.max(1.0, w - x);
    deadline.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);
    caption.layout(BoxConstraints(maxWidth: width), parentUsesSize: true);

    // In this regular-density lane both caption variants fit below the top of
    // the numeral. The timeline and every sibling retain a fixed vertical
    // origin throughout the motion, rather than following the caption.
    face.layout(
      BoxConstraints.tight(Size(c.longHourWidth, c.clockHeight)),
      parentUsesSize: true,
    );
    final h = math.max(
      c.clockHeight,
      caption.size.height + 5 + deadline.size.height + gap,
    );
    size = constraints.constrain(Size(w, h));
    final dy = h - gap - deadline.size.height;
    final cy = dy - 5 - caption.size.height;
    final faceY = h - c.clockHeight;
    void place(RenderBox child, double x, double y) {
      (child.parentData! as _LaneData)
        ..offset = Offset(
          c.direction == TextDirection.rtl ? w - x - child.size.width : x,
          y,
        );
    }

    place(face, 0, faceY);
    place(caption, x, cy);
    place(deadline, x, dy);
  }

  @override
  void paint(PaintingContext context, Offset offset) =>
      defaultPaint(context, offset);

  @override
  bool hitTestChildren(BoxHitTestResult result, {required Offset position}) =>
      defaultHitTestChildren(result, position: position);
}
