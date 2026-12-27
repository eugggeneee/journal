import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:material_ui/material_ui.dart';

import 'contact_drive.dart';
import 'motion.dart';
import 'physical_motion.dart';
import 'reveal.dart';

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

  static Widget actions({required int count, required Widget child}) =>
      LayoutBuilder(
        builder: (context, box) => ConnectedBand(
          selected: -1,
          available: List.filled(count, true),
          extent: box.maxWidth / count,
          child: child,
        ),
      );

  static bool respondsToTouch(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_Edges>() != null &&
      MotionPolicy.levelOf(context) == 0 &&
      !context.reduceMotion;

  static BoxDecoration fill(
    BuildContext context,
    int index,
    Color color,
    BorderRadius border,
  ) {
    final (start, end) = edgesOf(context, index);
    final skin = context.dependOnInheritedWidgetOfExactType<ContactInk>();
    final push = skin?.pressure ?? 0, shear = skin?.shear ?? 0;
    final strain = (end - start) / 18;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final bias = (skin?.bias ?? 0) + (rtl ? -1 : 1) * (end + start) / 32;
    final scaler = MediaQuery.textScalerOf(context).scale(14) / 14;
    final load =
        (.88 * push + .85 * shear + .34 * strain) / math.max(1.0, scaler);
    if (load == 0) return BoxDecoration(color: color, borderRadius: border);
    // Opposed top and bottom curves give back the extra width. The
    // adjacent tile receives a smaller echo at its shared shoulder.
    return _BandFill(color, border, load, bias);
  }

  static Widget paintCell(
    BuildContext context,
    int index,
    Color color,
    BorderRadius border,
    Widget content,
  ) {
    final rail = context.dependOnInheritedWidgetOfExactType<_Edges>();
    if (rail == null) {
      return Material(
        color: color,
        animationDuration: Duration.zero,
        borderRadius: border,
        clipBehavior: Clip.antiAlias,
        child: content,
      );
    }
    return Stack(
      clipBehavior: Clip.none,
      fit: StackFit.passthrough,
      children: [
        PositionedDirectional(
          start: rail.offsets[index],
          end: -rail.offsets[index + 1],
          top: 0,
          bottom: 0,
          child: IgnorePointer(
            child: DecoratedBox(
              decoration: fill(context, index, color, border),
            ),
          ),
        ),
        Material(type: MaterialType.transparency, child: content),
      ],
    );
  }

  static (double, double) edgesOf(BuildContext context, int index) {
    final rail = context.dependOnInheritedWidgetOfExactType<_Edges>()!;
    return (rail.offsets[index], rail.offsets[index + 1]);
  }
}

class _ConnectedBandState extends State<ConnectedBand>
    with TickerProviderStateMixin {
  final List<ContactDrive> _load = [];
  late Listenable _changes;

  @override
  void initState() {
    super.initState();
    _allocate();
  }

  void _allocate() {
    for (final drive in _load) {
      drive.dispose();
    }
    _load.clear();
    for (var i = 0; i < widget.available.length; i++) {
      _load.add(ContactDrive(this));
    }
    _changes = Listenable.merge(_load.toList());
  }

  @override
  void dispose() {
    for (final drive in _load) {
      drive.dispose();
    }
    super.dispose();
  }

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
    for (final drive in _load) {
      drive.resetContact();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_enabled) _reset();
  }

  @override
  void didUpdateWidget(ConnectedBand oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.available.length != oldWidget.available.length) _allocate();
    if (widget.extent != oldWidget.extent ||
        widget.available.length != oldWidget.available.length ||
        (_pressed >= 0 && !widget.available[_pressed]))
      _reset();
  }

  void _release(PointerEvent e) {
    if (_pointer != e.pointer) return;
    _load[_pressed].release(cancelled: e is! PointerUpEvent);
    _pointer = null;
    _pressed = -1;
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.available.length;
    final active = _enabled;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final reach =
        math.min(23.0, widget.extent * (n == 2 ? .14 : .082)) /
        math.max(1.0, scale);
    Widget joint(int i, List<double> offsets) {
      if (i >= n)
        return AnimatedBuilder(
          animation: _changes,
          child: widget.child,
          builder: (_, child) {
            final positions = <double>[0];
            double push(int k, {bool distant = false}) =>
                (distant ? _load[k].core : _load[k].value) *
                (n > 2 && (k == 0 || k == n - 1) ? 1.53 : 1);
            // The second neighbour also yields when an outside cap is held.
            for (int j = 1; j < n; j++) {
              final wave =
                  push(j - 1) -
                  push(j) +
                  .32 *
                      ((j >= 2 ? push(j - 2, distant: true) : 0) -
                          (j + 1 < n ? push(j + 1, distant: true) : 0));
              final d = offsets[j] + wave;
              positions.add(
                active ? reach * 1.22 * d / (1 + .22 * d.abs()) : 0,
              );
            }
            return _Edges(offsets: [...positions, 0], child: child!);
          },
        );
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
        target: .72 * choice,
        speed: MotionSpeed.fast,
        builder: (_, front, _) => MotionValue(
          enabled: active,
          target: .72 * choice,
          speed: MotionSpeed.slow,
          builder: (_, body, _) {
            return joint(i + 1, [...offsets, front - body]);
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
              _pressed = index;
              _load[index].press();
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

/// Reuse BoxDecoration's exact stationary RRect. Only a travelling load
/// changes the two long edges, leaving both shared sides and all text fixed.
class _BandFill extends BoxDecoration {
  _BandFill(Color ink, BorderRadius contour, this.load, this.bias)
    : super(color: ink, borderRadius: contour);
  final double load, bias;
  @override
  BoxPainter createBoxPainter([VoidCallback? onChanged]) => _BandPainter(this);
  @override
  bool operator ==(Object other) =>
      other is _BandFill &&
      super == other &&
      load == other.load &&
      bias == other.bias;
  @override
  int get hashCode => Object.hash(super.hashCode, load, bias);
}

class _BandPainter extends BoxPainter {
  _BandPainter(this.fill);
  final _BandFill fill;
  @override
  void paint(Canvas canvas, Offset offset, ImageConfiguration configuration) {
    final size = configuration.size!;
    final r = (fill.borderRadius! as BorderRadius)
        .toRRect(offset & size)
        .scaleRadii();
    final x = r.left, y = r.top, w = r.right, h = r.bottom;
    final v = fill.load;
    final depth = math.min(8.0, size.height * .12) * v * v / (.8 + v * v);
    final center = .5 + .24 * fill.bias / (1 + fill.bias.abs());
    final path = Path()..moveTo(x + r.tlRadiusX, y);
    void bow(double a, double b, double baseline, double amplitude) {
      final mid = a + (b - a) * center;
      final reach = (b - a) * .16;
      path
        ..cubicTo(
          a + reach,
          baseline,
          mid - reach,
          baseline + amplitude,
          mid,
          baseline + amplitude,
        )
        ..cubicTo(
          mid + reach,
          baseline + amplitude,
          b - reach,
          baseline,
          b,
          baseline,
        );
    }

    bow(x + r.tlRadiusX, w - r.trRadiusX, y, depth);
    path
      ..arcToPoint(Offset(w, y + r.trRadiusY), radius: r.trRadius)
      ..lineTo(w, h - r.brRadiusY)
      ..arcToPoint(Offset(w - r.brRadiusX, h), radius: r.brRadius);
    bow(w - r.brRadiusX, x + r.blRadiusX, h, -depth * .78);
    path
      ..arcToPoint(Offset(x, h - r.blRadiusY), radius: r.blRadius)
      ..lineTo(x, y + r.tlRadiusY)
      ..arcToPoint(Offset(x + r.tlRadiusX, y), radius: r.tlRadius)
      ..close();
    canvas.drawPath(path, Paint()..color = fill.color!);
  }
}
