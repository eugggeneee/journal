import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'tab_journey.dart';

/// The native bar owns selection, focus, ink responses and hit testing.
/// The two icon centres already account for insets, font metrics and RTL.
class NavigationInk extends StatefulWidget {
  const NavigationInk({
    super.key,
    required this.index,
    required this.count,
    required this.enabled,
    required this.bar,
  }) : assert(count >= 2 && index >= 0 && index < count);
  final int index, count;
  final bool enabled;
  final Widget Function(Key first, Key last, bool paintsIndicator) bar;

  @override
  State<NavigationInk> createState() => _NavigationInkState();
}

class _NavigationInkState extends State<NavigationInk>
    with SingleTickerProviderStateMixin {
  final _first = GlobalKey(), _last = GlobalKey(), _surface = GlobalKey();
  TabDrive? _local;
  TabDrive get _drive =>
      TabJourney.maybeOf(context) ?? (_local ??= TabDrive(this, widget.index));
  // Material runs a private 100 ms fade even with a zero bar duration.
  // A policy change retires that fade and any in-flight splash, unless
  // remounting would detach the keyboard focus from its destination.
  final _focus = FocusNode(skipTraversal: true, canRequestFocus: false);
  int _generation = 0;
  void _sync() {
    if (TabJourney.maybeOf(context) == null) {
      _drive.select(
        widget.index,
        animate:
            widget.enabled &&
            !context.reduceMotion &&
            !MediaQuery.accessibleNavigationOf(context) &&
            TickerMode.valuesOf(context).enabled,
        calm: MotionPolicy.levelOf(context) != 0,
      );
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(NavigationInk oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled && !_focus.hasFocus) _generation++;
    _sync();
  }

  @override
  void dispose() {
    _local?.dispose();
    _focus.dispose();
    super.dispose();
  }

  (Offset, double) _track() {
    final ancestor = _surface.currentContext!.findRenderObject();
    Offset center(GlobalKey key) {
      final box = key.currentContext!.findRenderObject()! as RenderBox;
      return box.localToGlobal(
        box.size.center(Offset.zero),
        ancestor: ancestor,
      );
    }

    final start = center(_first);
    return (start, (center(_last).dx - start.dx) / (widget.count - 1));
  }

  @override
  Widget build(BuildContext context) {
    final color =
        NavigationBarTheme.of(context).indicatorColor ??
        Theme.of(context).colorScheme.secondaryContainer;
    return CustomPaint(
      key: _surface,
      painter: _Indicator(_track, color, _drive),
      child: Focus.withExternalFocusNode(
        focusNode: _focus,
        includeSemantics: false,
        child: TickerMode(
          key: ValueKey(_generation),
          enabled: widget.enabled && !context.reduceMotion,
          child: widget.bar(_first, _last, true),
        ),
      ),
    );
  }
}

class _Indicator extends CustomPainter {
  _Indicator(this.track, this.color, this.drive) : super(repaint: drive);
  final (Offset, double) Function() track;
  final Color color;
  final TabDrive drive;

  @override
  void paint(Canvas canvas, Size size) {
    final (origin, pitch) = track();
    final x = origin.dx + drive.value * pitch;
    final center = Offset(
      size.width < 60 ? size.width / 2 : x.clamp(30.0, size.width - 30),
      origin.dy,
    );
    final rect = Rect.fromCenter(center: center, width: 60, height: 32);
    canvas.drawRRect(
      RRect.fromRectAndRadius(rect, const Radius.circular(16)),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Indicator old) =>
      color != old.color || drive != old.drive;
}
