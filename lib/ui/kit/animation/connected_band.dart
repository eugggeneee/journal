import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:material_ui/material_ui.dart';

import 'motion.dart';
import 'physical_motion.dart';

/// Стык принадлежит обеим кнопкам. Двигается только граница краски.
/// Ряд, подписи, семантика и области ввода сохраняют исходную геометрию.
class ConnectedBand extends StatefulWidget {
  const ConnectedBand({
    super.key,
    required this.selected,
    required this.available,
    required this.extent,
    required this.child,
  });

  final int selected;
  final List<bool> available;
  final double extent;
  final Widget child;

  @override
  State<ConnectedBand> createState() => _ConnectedBandState();

  static (double, double) edgesOf(BuildContext context, int index) {
    final rail = context.dependOnInheritedWidgetOfExactType<_Edges>()!;
    return (rail.offsets[index], rail.offsets[index + 1]);
  }
}

class _ConnectedBandState extends State<ConnectedBand> {
  int? _pointer;
  int _pressed = -1;
  Offset _origin = Offset.zero;

  bool get _enabled =>
      widget.extent > 0 &&
      MotionPolicy.levelOf(context) == 0 &&
      !context.reduceMotion &&
      TickerMode.valuesOf(context).enabled;

  void _reset() {
    _pointer = null;
    _pressed = -1;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enabled) _reset();
  }

  @override
  void didUpdateWidget(ConnectedBand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.extent != oldWidget.extent ||
        widget.available.length != oldWidget.available.length ||
        (_pressed >= 0 && !widget.available[_pressed]))
      _reset();
  }

  void _release(PointerEvent e) {
    if (_pointer == e.pointer) setState(_reset);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.available.length;
    final active = _enabled;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reach = math.min(9.0, widget.extent * .075);
    Widget joint(int i, List<double> offsets) {
      if (i >= n) return _Edges(offsets: [...offsets, 0], child: widget.child);
      double side(int index) => index == i - 1
          ? 1
          : index == i
          ? -1
          : 0;
      final choice = side(widget.selected);
      // Быстрая кромка под пальцем и более тяжёлая основа выбора.
      // При смене цели оба координатных канала сохраняют скорость.
      return MotionValue(
        enabled: active,
        target: side(_pressed) + .58 * choice,
        speed: MotionSpeed.fast,
        builder: (_, front, _) => MotionValue(
          enabled: active,
          target: .58 * choice,
          speed: MotionSpeed.slow,
          builder: (_, body, _) {
            final d = front - body;
            final shift = active ? reach * 1.4 * d / (1 + .4 * d.abs()) : 0.0;
            return joint(i + 1, [...offsets, shift]);
          },
        ),
      );
    }

    return Listener(
      onPointerDown: !active
          ? null
          : (e) {
              if (_pointer != null || e.buttons != kPrimaryButton) return;
              final hit = (e.localPosition.dx / widget.extent).floor();
              if (hit < 0 || hit >= n) return;
              final index = rtl ? n - 1 - hit : hit;
              if (!widget.available[index]) return;
              _origin = e.position;
              _pointer = e.pointer;
              setState(() => _pressed = index);
            },
      onPointerMove: (e) {
        if ((e.position - _origin).distanceSquared > kTouchSlop * kTouchSlop) {
          _release(e);
        }
      },
      onPointerCancel: _release,
      onPointerUp: _release,
      child: joint(1, const [0]),
    );
  }
}

class _Edges extends InheritedWidget {
  const _Edges({required this.offsets, required super.child});
  final List<double> offsets;

  @override
  bool updateShouldNotify(_Edges oldWidget) =>
      !listEquals(offsets, oldWidget.offsets);
}
