import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import 'tour_steps.dart';

/// Ключи принадлежат экземплярам якорей (страницы могут менять даты и раскладку).
class TourAnchors {
  final _keys = <TourTarget, Set<GlobalKey>>{};

  void add(TourTarget target, GlobalKey key) => (_keys[target] ??= {}).add(key);

  void remove(TourTarget target, GlobalKey key) {
    _keys[target]?.remove(key);
    if (_keys[target]?.isEmpty ?? false) _keys.remove(target);
  }

  BuildContext? contextFor(TourTarget target) {
    for (final key in _keys[target] ?? <GlobalKey>{}) {
      final context = key.currentContext;
      final box = context?.findRenderObject();
      if (box is RenderBox &&
          box.attached &&
          box.hasSize &&
          !box.size.isEmpty) {
        return context;
      }
    }
    return null;
  }

  Rect? rectFor(TourTarget target, RenderBox overlay) {
    final context = contextFor(target);
    if (context == null) return null;
    final box = context.findRenderObject()! as RenderBox;
    Rect bounds(RenderBox b) => Rect.fromPoints(
      overlay.globalToLocal(b.localToGlobal(Offset.zero)),
      overlay.globalToLocal(b.localToGlobal(b.size.bottomRight(Offset.zero))),
    );
    var rect = bounds(box);
    if (!rect.isFinite) return null;
    if (target == TourTarget.tabs) {
      final second = contextFor(TourTarget.tabsEnd)?.findRenderObject();
      if (second is RenderBox && second.hasSize) {
        final other = bounds(second);
        final horizontal = (rect.center.dx - other.center.dx).abs() > 12;
        final full = rect.expandToInclude(other);
        rect = horizontal
            ? full.deflate(7)
            : Rect.fromLTRB(
                full.left - 3,
                full.top - 41,
                full.right + 3,
                full.bottom + 5,
              );
      }
    }
    // Обрезаем цель по всем окнам прокрутки, включая ленту соседних дней.
    for (
      var ancestor = box.parent;
      ancestor != null;
      ancestor = ancestor.parent
    ) {
      if (ancestor is RenderBox &&
          ancestor is RenderAbstractViewport &&
          ancestor.hasSize) {
        rect = rect.intersect(bounds(ancestor));
      }
      if (rect.isEmpty || ancestor == overlay) break;
    }
    rect = rect.intersect(Offset.zero & overlay.size);
    return rect.isEmpty ? null : rect;
  }
}

class TourScope extends InheritedWidget {
  const TourScope({
    super.key,
    required this.anchors,
    required this.active,
    required super.child,
  });

  final TourAnchors anchors;
  final bool active;

  static TourScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<TourScope>();

  @override
  bool updateShouldNotify(TourScope oldWidget) =>
      anchors != oldWidget.anchors || active != oldWidget.active;
}

class TourAnchor extends StatefulWidget {
  const TourAnchor({
    super.key,
    required this.target,
    required this.child,
    this.enabled = true,
  });
  final TourTarget target;
  final Widget child;
  final bool enabled;

  @override
  State<TourAnchor> createState() => _TourAnchorState();
}

class _TourAnchorState extends State<TourAnchor> {
  final _key = GlobalKey();
  TourAnchors? _anchors;

  void _attach() {
    _anchors = TourScope.maybeOf(context)?.anchors;
    if (widget.enabled) _anchors?.add(widget.target, _key);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _anchors?.remove(widget.target, _key);
    _attach();
  }

  @override
  void didUpdateWidget(TourAnchor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.target == oldWidget.target &&
        widget.enabled == oldWidget.enabled)
      return;
    _anchors?.remove(oldWidget.target, _key);
    if (widget.enabled) _anchors?.add(widget.target, _key);
  }

  @override
  void dispose() {
    _anchors?.remove(widget.target, _key);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      KeyedSubtree(key: _key, child: widget.child);
}
