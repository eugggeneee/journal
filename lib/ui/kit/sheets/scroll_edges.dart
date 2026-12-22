import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Затухает только край, за которым есть содержимое. Короткий список
/// и последняя видимая строка не теряют контраст; жесты остаются у списка.
class EdgeFade extends StatelessWidget {
  const EdgeFade({super.key, required this.child, this.extent = 12})
    : assert(extent >= 0);
  final Widget child;
  final double extent;

  @override
  Widget build(BuildContext context) {
    void update(ScrollMetrics metrics, int depth) {
      if (depth != 0 || metrics.axis != Axis.vertical) return;
      final render = context.findRenderObject();
      if (render is! _RenderEdgeMask) return;
      final before = metrics.extentBefore > .5;
      final after = metrics.extentAfter > .5;
      final reverse = metrics.axisDirection == AxisDirection.up;
      render.setEdges(reverse ? after : before, reverse ? before : after);
    }

    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (event) {
        update(event.metrics, event.depth);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (event) {
          update(event.metrics, event.depth);
          return false;
        },
        child: _EdgeMask(extent: extent, child: child),
      ),
    );
  }
}

class _EdgeMask extends SingleChildRenderObjectWidget {
  const _EdgeMask({required this.extent, required super.child});
  final double extent;

  @override
  _RenderEdgeMask createRenderObject(BuildContext context) =>
      _RenderEdgeMask(extent);

  @override
  void updateRenderObject(BuildContext context, _RenderEdgeMask renderObject) =>
      renderObject.extent = extent;
}

class _RenderEdgeMask extends RenderProxyBox {
  _RenderEdgeMask(this._extent);
  double _extent;
  bool _top = false, _bottom = false;

  set extent(double value) {
    if (value == _extent) return;
    _extent = value;
    markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  void setEdges(bool top, bool bottom) {
    if (top == _top && bottom == _bottom) return;
    final wasActive = alwaysNeedsCompositing;
    _top = top;
    _bottom = bottom;
    if (wasActive != alwaysNeedsCompositing) markNeedsCompositingBitsUpdate();
    markNeedsPaint();
  }

  @override
  bool get alwaysNeedsCompositing => _extent > 0 && (_top || _bottom);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (!alwaysNeedsCompositing || size.isEmpty || child == null) {
      layer = null;
      super.paint(context, offset);
      return;
    }
    const ink = Color(0xFF000000), clear = Color(0x00000000);
    final f = (_extent / size.height).clamp(0.0, .5);
    final mask = layer as ShaderMaskLayer? ?? ShaderMaskLayer();
    layer = mask;
    mask
      ..shader = LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [_top ? clear : ink, ink, ink, _bottom ? clear : ink],
        stops: [0, f, 1 - f, 1],
      ).createShader(Offset.zero & size)
      ..maskRect = offset & size
      ..blendMode = BlendMode.dstIn;
    context.pushLayer(mask, super.paint, offset);
  }
}
