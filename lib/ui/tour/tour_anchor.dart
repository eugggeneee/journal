import 'package:flutter/rendering.dart'
    show
        RenderAbstractViewport,
        RenderClipRRect,
        RenderDecoratedBox,
        RenderParagraph,
        RenderPhysicalModel,
        RenderPhysicalShape;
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

  /// Фактические контуры берутся из уже разложенных виджетов, а не из
  /// прямоугольника точки привязки. У составной цели каждый элемент свой.
  TourContour? contourFor(TourTarget target, RenderBox overlay) {
    final paths = <Path>[];
    final targets = target == TourTarget.tabs
        ? [target, TourTarget.tabsEnd]
        : [target];
    for (final item in targets) {
      final context = contextFor(item);
      if (context == null) continue;
      final root = context.findRenderObject()! as RenderBox;
      final direction = Directionality.of(context);

      void record(RenderBox box, Path path) {
        var transformed = path.transform(box.getTransformTo(overlay).storage);
        if (!transformed.getBounds().isFinite) return;
        var viewport = Offset.zero & overlay.size;
        for (
          var ancestor = box.parent;
          ancestor != null;
          ancestor = ancestor.parent
        ) {
          if (ancestor is RenderBox &&
              ancestor is RenderAbstractViewport &&
              ancestor.hasSize) {
            final bounds = MatrixUtils.transformRect(
              ancestor.getTransformTo(overlay),
              Offset.zero & ancestor.size,
            );
            viewport = viewport.intersect(bounds);
          }
          if (viewport.isEmpty || ancestor == overlay) break;
        }
        if (viewport.isEmpty) return;
        final bounds = transformed.getBounds();
        if (viewport.intersect(bounds) != bounds) {
          transformed = Path.combine(
            PathOperation.intersect,
            transformed,
            Path()..addRect(viewport),
          );
        }
        if (!transformed.getBounds().isEmpty) paths.add(transformed);
      }

      if (target == TourTarget.tabs) {
        // У нижней панели используем штатный виджет индикатора Material:
        // его ширину, высоту, форму и реальный центр в обеих вкладках.
        Element? indicator;
        void findIndicator(Element element) {
          if (indicator != null) return;
          if (element.widget is NavigationIndicator) {
            indicator = element;
          } else {
            element.visitChildren(findIndicator);
          }
        }

        (context as Element).visitChildren(findIndicator);
        final widget = indicator?.widget;
        final render = indicator?.findRenderObject();
        if (widget is NavigationIndicator &&
            render is RenderBox &&
            render.hasSize) {
          final shape =
              widget.shape ??
              RoundedRectangleBorder(borderRadius: widget.borderRadius);
          final rect = Rect.fromCenter(
            center: render.size.center(Offset.zero),
            width: widget.width,
            height: widget.height,
          );
          record(render, shape.getOuterPath(rect, textDirection: direction));
        } else {
          // В рейке якорь на иконке, в центре 56 × 32 dp индикатора.
          final shape =
              NavigationRailTheme.of(context).indicatorShape ??
              const StadiumBorder();
          final rect = Rect.fromCenter(
            center: root.size.center(Offset.zero),
            width: 56,
            height: 32,
          );
          record(root, shape.getOuterPath(rect, textDirection: direction));
        }
        continue;
      }

      void visit(RenderObject node) {
        if (node is RenderBox && node.hasSize && !node.size.isEmpty) {
          final rect = Offset.zero & node.size;
          Path? path;
          if (target == TourTarget.pullRefresh) {
            // Заголовок не имеет фона. Подсвечиваем реальные строки, не
            // выдумывая широкую карточку там, где на экране один текст.
            if (node is RenderParagraph) {
              final length = node.text.toPlainText().length;
              for (final line in node.getBoxesForSelection(
                TextSelection(baseOffset: 0, extentOffset: length),
              )) {
                final bounds = line.toRect().inflate(4);
                record(
                  node,
                  Path()..addRRect(
                    RRect.fromRectAndRadius(bounds, const Radius.circular(8)),
                  ),
                );
              }
              return;
            }
          } else if (node is RenderClipRRect) {
            final round =
                node.clipper?.getClip(node.size) ??
                node.borderRadius.resolve(direction).toRRect(rect);
            path = Path()..addRRect(round);
          } else if (node is RenderPhysicalShape && node.color.a > 0) {
            path = node.clipper?.getClip(node.size);
          } else if (node is RenderPhysicalModel && node.color.a > 0) {
            if (node.shape == BoxShape.circle) {
              path = Path()
                ..addOval(
                  Rect.fromCircle(
                    center: rect.center,
                    radius: rect.shortestSide / 2,
                  ),
                );
            } else if (node.borderRadius case final radius?
                when radius != BorderRadius.zero) {
              path = Path()..addRRect(radius.toRRect(rect));
            }
          } else if (node is RenderDecoratedBox) {
            final decoration = node.decoration;
            if (decoration is ShapeDecoration ||
                decoration is BoxDecoration &&
                    (decoration.shape == BoxShape.circle ||
                        decoration.borderRadius != null)) {
              path = decoration.getClipPath(rect, direction);
            }
          }
          if (path != null) {
            record(node, path);
            return;
          }
        }
        node.visitChildren(visit);
      }

      visit(root);
    }
    if (paths.isEmpty) return null;
    return TourContour(
      paths.reduce((a, b) => Path.combine(PathOperation.union, a, b)),
    );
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

class TourContour {
  TourContour(this.path) : bounds = path.getBounds();
  final Path path;
  final Rect bounds;

  late final Offset badge = _findBadge();

  Offset _findBadge() {
    final corner = bounds.topLeft;
    var nearest = bounds.topCenter;
    var distance = double.infinity;
    for (final metric in path.computeMetrics()) {
      final steps = (metric.length / 8).ceil().clamp(1, 256);
      for (var i = 0; i < steps; i++) {
        final position = metric
            .getTangentForOffset(metric.length * i / steps)
            ?.position;
        if (position == null) continue;
        final score =
            (position - (corner + const Offset(10, 0))).distanceSquared;
        if (score < distance) {
          nearest = position;
          distance = score;
        }
      }
    }
    return nearest;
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
