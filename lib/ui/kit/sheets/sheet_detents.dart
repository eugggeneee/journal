import 'dart:math' as math;

import 'package:flutter/physics.dart';
import 'package:material_ui/material_ui.dart';

import '../animation/motion.dart';

/// The route owns presentation, scrim, back and focus. Inside the route,
/// one vertical coordinate is shared by the handle and all content lists.
/// Existing list controllers, lazy delegates and horizontal gestures survive.
class JournalDetents extends StatefulWidget {
  const JournalDetents({
    super.key,
    required this.child,
    this.allowDragDismiss = true,
  });
  final Widget child;
  final bool allowDragDismiss;

  @override
  State<JournalDetents> createState() => _JournalDetentsState();
}

enum _InitialDetent { short, medium, large }

class _JournalDetentsState extends State<JournalDetents>
    with SingleTickerProviderStateMixin {
  late final _extent = AnimationController.unbounded(vsync: this, value: 1);
  double _large = 1;
  static const _medium = .5;
  bool _bodyDragging = false;
  double _origin = 1;
  double _target = 1;
  bool _quiet = false;
  bool _interacted = false;
  _InitialDetent _initial = _InitialDetent.large;
  bool _measurementQueued = false;
  bool _keyboard = false;
  ScrollMetrics? _drag;
  bool _closing = false;

  // Wrap-content sheets may grow after an async load. Until the first
  // gesture, their logical extent is only a ceiling, not a measured size.
  void _measureInitialHeight() {
    if (_measurementQueued) return;
    _measurementQueued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _measurementQueued = false;
      if (!mounted || _interacted || _keyboard) return;
      final height = context.size!.height;
      final initial = height < _large * _medium - .5
          ? _InitialDetent.short
          : height <= _large * _medium + .5
          ? _InitialDetent.medium
          : _InitialDetent.large;
      if (_initial != initial) setState(() => _initial = initial);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _quiet =
        context.reduceMotion ||
        MediaQuery.accessibleNavigationOf(context) ||
        !TickerMode.valuesOf(context).enabled;
    final keyboard = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (keyboard && !_keyboard) {
      _target = 1;
      _extent.value = 1;
    }
    _keyboard = keyboard;
    if (_quiet && _extent.isAnimating) _extent.value = _target;
  }

  @override
  void dispose() {
    _extent.dispose();
    super.dispose();
  }

  void _begin() {
    if (_closing) return;
    _extent.stop();
    if (!_interacted) {
      // A short, wrap-content sheet can open below its maximum. Start
      // with the actual painted height so the first drag never jumps.
      _interacted = true;
      _extent.value = (context.size!.height / _large).clamp(.0, 1.0);
    }
    _origin = _extent.value;
  }

  /// Positive delta is a finger moving towards the bottom. Return only
  /// what the sheet did not consume, in the original pointer's units.
  double _move(double delta) {
    if (_closing || _keyboard) return 0;
    final current = _extent.value.clamp(0.0, 1.0) * _large;
    final next = (current - delta).clamp(1.0, _large);
    if (current != next) _extent.value = next / _large;
    return math.min(0.0, delta + next - current);
  }

  double _content(ScrollMetrics position, double delta) {
    if (!identical(position, _drag)) {
      _drag = position;
      _begin();
    }
    if (_keyboard) return delta;
    if (delta > 0 && _extent.value >= 1) {
      final list = math.min(position.extentBefore, delta);
      if (list < delta) _move(delta - list);
      return list;
    }
    return _move(delta);
  }

  bool _endContent(ScrollMetrics position, double scrollVelocity) {
    if (!identical(_drag, position)) return false;
    _drag = null;
    if (_keyboard ||
        _extent.value >= 1 &&
            (position.extentBefore > 0 || scrollVelocity >= 0))
      return false;
    _end(-scrollVelocity);
    return true;
  }

  void _end(double velocity) {
    _drag = null;
    if (_keyboard || _closing) return;
    final y = _extent.value;
    final projected = y - velocity.clamp(-2000.0, 2000.0) * .125 / _large;
    if (widget.allowDragDismiss &&
        _origin - y > math.min(.10, 56 / _large) &&
        y < _medium - .04 &&
        projected < _medium * .63) {
      _dismiss();
    } else {
      _settle(projected < (_medium + 1) * .5 ? _medium : 1, velocity);
    }
  }

  Future<void> _dismiss() async {
    if (_closing || ModalRoute.of(context)?.isCurrent != true) return;
    _closing = true;
    // maybePop honours editor/confirmation PopScopes, including nested
    // routes which may appear while a drag is ending.
    await Navigator.of(context).maybePop();
    if (mounted && ModalRoute.of(context)?.isCurrent == true) {
      _closing = false;
      _settle(_medium, 0);
    }
  }

  void _settle(double target, double velocity) {
    if (!_interacted) _begin();
    _target = target;
    if (_quiet || (_extent.value - target).abs() < .0001) {
      _extent.value = target;
      return;
    }
    _extent.animateWith(
      SpringSimulation(
        Motion.sheetSettle,
        _extent.value,
        target,
        (-velocity / _large).clamp(-4.0, 4.0),
        snapToEnd: true,
        tolerance: const Tolerance(distance: .0004, velocity: .008),
      ),
    );
  }

  Widget _handle(BuildContext context, double height) {
    final short = !_interacted && _initial == _InitialDetent.short;
    final expanded = _interacted
        ? height > (_medium + 1) * _large * .5
        : _initial == _InitialDetent.large;
    final theme = Theme.of(context);
    void expand() => _settle(short ? _medium : 1, 0);
    void collapse() => _settle(_medium, 0);
    return Semantics(
      key: const ValueKey('journal-sheet-handle'),
      container: true,
      button: true,
      expanded: _keyboard ? null : expanded,
      label: _keyboard
          ? 'Скрыть клавиатуру'
          : expanded
          ? 'Свернуть панель'
          : 'Развернуть панель',
      onCollapse: expanded && !_keyboard ? collapse : null,
      onExpand: !expanded && !_keyboard ? expand : null,
      onDismiss: widget.allowDragDismiss ? _dismiss : null,
      child: InkWell(
        onTap: _keyboard
            ? () => FocusScope.of(context).unfocus()
            : expanded
            ? collapse
            : expand,
        child: SizedBox(
          height: 48,
          width: double.infinity,
          child: Center(
            child: Container(
              height: 4,
              width: 32,
              decoration: BoxDecoration(
                color:
                    theme.bottomSheetTheme.dragHandleColor ??
                    theme.colorScheme.onSurfaceVariant.withValues(alpha: .4),
                borderRadius: BorderRadius.circular(2),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final behavior = ScrollConfiguration.of(context);
    final body = ScrollConfiguration(
      behavior: behavior.copyWith(
        physics: _DetentPhysics(
          this,
          parent: behavior.getScrollPhysics(context),
        ),
      ),
      child: NotificationListener<SizeChangedLayoutNotification>(
        onNotification: (_) {
          if (!_interacted) _measureInitialHeight();
          return false;
        },
        child: SizeChangedLayoutNotifier(child: widget.child),
      ),
    );
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: (_) {
        _bodyDragging = true;
        _begin();
      },
      onVerticalDragUpdate: (d) => _move(d.primaryDelta!),
      onVerticalDragEnd: (d) {
        _bodyDragging = false;
        _end(d.primaryVelocity ?? 0);
      },
      onVerticalDragCancel: () {
        if (_bodyDragging) _end(0);
        _bodyDragging = false;
      },
      child: LayoutBuilder(
        builder: (context, box) {
          _large = math.max(1.0, box.maxHeight - 8);
          if (!_interacted) _measureInitialHeight();

          return AnimatedBuilder(
            animation: _extent,
            child: body,
            builder: (context, body) {
              final fraction = _keyboard ? 1.0 : _extent.value.clamp(0.0, 1.0);
              final height = _large * fraction;
              // Below medium translate the entire panel. Never squeeze the
              // keyboard, pinned footer or text as the panel is pulled away.
              final layout = math.max(height, _large * _medium);
              return ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: height / layout,
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: _interacted ? layout : 0,
                      maxHeight: layout,
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _handle(context, height),
                        Flexible(child: body!),
                      ],
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Taking the delta before setPixels avoids an overscroll notification,
/// a bounce, and the lost frame of a second gesture at the boundary.
class _DetentPhysics extends ScrollPhysics {
  const _DetentPhysics(this.owner, {super.parent});
  final _JournalDetentsState owner;
  @override
  _DetentPhysics applyTo(ScrollPhysics? ancestor) =>
      _DetentPhysics(owner, parent: buildParent(ancestor));

  bool _vertical(ScrollMetrics position) =>
      position.axisDirection == AxisDirection.down;
  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      _vertical(position) || super.shouldAcceptUserOffset(position);

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (!_vertical(position) ||
        position is ScrollPosition &&
            position.context.notificationContext
                    ?.findAncestorWidgetOfExactType<EditableText>() !=
                null)
      return super.applyPhysicsToUserOffset(position, offset);
    return super.applyPhysicsToUserOffset(
      position,
      owner._content(position, offset),
    );
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (_vertical(position) && owner._endContent(position, velocity))
      return null;
    return super.createBallisticSimulation(position, velocity);
  }
}
