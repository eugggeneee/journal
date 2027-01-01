import 'dart:math' as math;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/gestures.dart' show kPrimaryButton, kTouchSlop;
import 'package:material_ui/material_ui.dart';

import 'contact_drive.dart';
import 'motion.dart';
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
        (.39 * push + 1.08 * shear + .15 * strain) / math.max(1.0, scaler);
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
  final List<ContactDrive> _choice = [];
  late Listenable _changes;

  @override
  void initState() {
    super.initState();
    _allocate();
  }

  void _allocate() {
    for (final drive in _load.followedBy(_choice)) {
      drive.dispose();
    }
    _load.clear();
    _choice.clear();
    for (var i = 0; i < widget.available.length; i++) {
      _load.add(ContactDrive(this));
      if (widget.selected >= 0) {
        _choice.add(
          ContactDrive(this)..resetContact(selected: widget.selected == i),
        );
      }
    }
    _changes = Listenable.merge([..._load, ..._choice]);
  }

  @override
  void dispose() {
    for (final drive in _load.followedBy(_choice)) {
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
    for (final (i, drive) in _choice.indexed) {
      drive.resetContact(selected: widget.selected == i);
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
    if (widget.available.length != oldWidget.available.length ||
        (widget.selected < 0) != (oldWidget.selected < 0)) {
      _allocate();
      _pointer = null;
      _pressed = -1;
      return;
    }
    if (!_enabled ||
        widget.extent != oldWidget.extent ||
        (_pressed >= 0 && !widget.available[_pressed])) {
      _reset();
      return;
    }
    if (widget.selected != oldWidget.selected) {
      for (final (i, drive) in _choice.indexed) {
        if (widget.selected == i) {
          drive.press();
        } else if (oldWidget.selected == i) {
          drive.release(cancelled: true);
        }
      }
    }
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
    // От края вся ширина уходит внутрь, в середине делится пополам.
    // 15% при обычном размере, меньше при крупном тексте и на планшете.
    final reach =
        math.min(24.0, widget.extent * Motion.groupExpansion) /
        math.max(1.0, scale);

    // Снимаем все стыки за один проход. Касание и выбор независимы,
    // кинетика выбора затухает сама после выравнивания обоих плеч.
    List<double> positions() {
      if (!active || n < 2) return List.filled(n + 1, 0.0);
      double push(int i) {
        final outside = i == 0 || i == n - 1;
        final pressure = _load[i].value * (outside ? 1 : .5);
        return pressure + (_choice.isEmpty ? 0 : .38 * _choice[i].shear);
      }

      final offsets = <double>[0];
      var previous = push(0);
      for (int j = 1; j < n; j++) {
        final next = push(j);
        final echo =
            .27 *
            ((j >= 2 ? _load[j - 2].core : 0) -
                (j + 1 < n ? _load[j + 1].core : 0));
        final d = previous - next + echo;
        // Мягко ограничиваем повторные импульсы за пределами одного нажатия.
        final extra = math.max(0.0, d.abs() - 1);
        offsets.add(reach * (d - d.sign * extra * extra / (extra + .16)));
        previous = next;
      }
      return offsets..add(0);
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
      child: AnimatedBuilder(
        animation: _changes,
        child: widget.child,
        builder: (_, child) => _Edges(offsets: positions(), child: child!),
      ),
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
