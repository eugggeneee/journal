import 'dart:math' as math;
import 'dart:ui' as ui show ImageFilter;

import 'package:flutter/physics.dart';
import 'package:flutter/rendering.dart'
    show PipelineOwner, RenderAbstractViewport, RenderParagraph, RenderProxyBox;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';

/// The real final Text always controls sizing and semantics. Moving ink
/// turns over as elastic glyph silhouettes; there is no rectangular reel
/// aperture, background overlay, or hidden duplicate accessibility value.
class CountdownRoll extends StatefulWidget {
  const CountdownRoll({
    super.key,
    required this.value,
    required this.minutes,
    required this.style,
    this.suffix = '',
    this.unit = '',
    this.textKey,
    this.textScaler,
    this.opticalWidth,
    this.face,
    this.keepFaceHeight = false,
    this.minuteWidth,
    this.baselineShift = 0,
  });
  final String value;

  /// Inline unit including its leading space, e.g. ' мин' or ' ч:мин'.
  final String unit;

  /// Stable inline reason, e.g. ' до конца пары'.
  final String suffix;

  /// Slot width in the unscaled coordinates of the reference numeral.
  /// Shared with the parent fit so both faces use the same height cap.
  final double? opticalWidth;

  /// A fixed expanded face keeps the repaint boundary and its transform
  /// independent of the current number, even when changing format twice.
  final ({Size size, Alignment alignment})? face;

  /// Use the available side-by-side lane without reducing the numeral height.
  /// Only unusually wide readings receive a horizontal fit.
  final bool keepFaceHeight;

  /// Unscaled two-digit lane. A single minute occupies the units column
  /// instead of leaving an empty digit between the number and its label.
  final double? minuteWidth;

  /// Parent translation inside the fitted slot, in unscaled text units.
  /// Its effective screen distance varies when hours enter or leave.
  final double baselineShift;
  final int minutes;
  final TextStyle style;
  final Key? textKey;
  final TextScaler? textScaler;
  @override
  State<CountdownRoll> createState() => _CountdownRollState();
}

String _at(String s, int column) =>
    column < s.length ? s[s.length - 1 - column] : '';

/// One physical coordinate, sampled in seconds. Only the residual tail
/// receives a Hermite correction so x and dx land exactly at rest.
class _Axis {
  _Axis(this.from, this.to, this.duration, double velocity, {bool edge = false})
    : _spring = SpringSimulation(
        (Motion.level == 1
                ? Motion.digitCalm
                : edge
                ? Motion.digitRim
                : Motion.digit)
            .description,
        from,
        to,
        velocity,
      );
  final double from, to, duration;
  final SpringSimulation _spring;

  static const _tail = .79;
  (double, double) _sample(double t) {
    if (t <= 0) return (from, _spring.dx(0));
    if (t >= 1) return (to, 0);
    final seconds = t * duration;
    final x = _spring.x(seconds), v = _spring.dx(seconds);
    if (t <= _tail) return (x, v);
    final span = duration * (1 - _tail);
    final u = (t - _tail) / (1 - _tail), u2 = u * u, u3 = u2 * u;
    final error = to - _spring.x(duration);
    final tangent = -_spring.dx(duration) * span;
    final correction = (3 * u2 - 2 * u3) * error + (u3 - u2) * tangent;
    final slope =
        ((6 * u - 6 * u2) * error + (3 * u2 - 2 * u) * tangent) / span;
    return (x + correction, v + slope);
  }
}

/// The body and the rim share a clock and destination, but have different
/// inertia. Both positions and velocities survive every interruption.
class _Wheel<T> {
  _Wheel(
    double from,
    this.to,
    this.glyphs, {
    required double duration,
    double velocity = 0,
    (double, double)? edge,
  }) : _axis = _Axis(from, to, duration, velocity),
       _edge = _Axis(
         edge?.$1 ?? from,
         to,
         duration,
         edge?.$2 ?? velocity,
         edge: true,
       );
  final _Axis _axis, _edge;
  final double to;
  final Map<double, T> glyphs;
  (double, double) sample(double t) {
    final x = _axis._sample(t).$1;
    return (x, x - _edge._sample(t).$1);
  }

  _Wheel<T> continueAt(double t, double nextDuration) {
    final (x, v) = _axis._sample(t);
    return _Wheel<T>(
      x,
      to,
      glyphs,
      duration: nextDuration,
      velocity: v,
      edge: _edge._sample(t),
    );
  }

  _Wheel<T> retarget(
    double t,
    T target,
    int direction,
    double nextDuration, {
    T Function(T)? carry,
  }) {
    final (x, v) = _axis._sample(t);
    final near = {
      for (final e in glyphs.entries)
        if ((e.key - x).abs() < 1 || (e.key == to && e.value == target))
          e.key: carry == null ? e.value : carry(e.value),
    };
    final existing = near.entries.where((e) => e.value == target).firstOrNull;
    // Give the newcomer one full optical pitch beyond the visible edge.
    // The spring may already have crossed the old destination. Rounding
    // such a pose to integer cells skipped an empty station: during the
    // next turn neither digit was visible. Fractional stations preserve
    // the exact outgoing ink/velocity and start the new ink at zero alpha.
    final edge = near.keys.fold<double>(x, direction > 0 ? math.max : math.min);
    final dest = existing?.key ?? edge + direction;
    return _Wheel<T>(
      x,
      dest,
      {...near, if (existing == null) dest: target},
      duration: nextDuration,
      velocity: v,
      edge: _edge._sample(t),
    );
  }
}

/// A station owns a number, including any wheels still moving inside it.
/// Returning to that number must reuse its ink, even mid-turn. Both the
/// outer and inner springs are rebased onto the same clock before a restart.
class _NumberPose {
  const _NumberPose(this.value, this.unit, {this.wheels = const {}});
  final String value, unit;
  final Map<int, _Wheel<String>> wheels;

  _NumberPose continueAt(double t, double duration) => wheels.isEmpty
      ? this
      : _NumberPose(
          value,
          unit,
          wheels: {
            for (final entry in wheels.entries)
              entry.key: entry.value.continueAt(t, duration),
          },
        );

  @override
  bool operator ==(Object other) =>
      other is _NumberPose && value == other.value;
  @override
  int get hashCode => value.hashCode;
}

// The settled Text and every in-flight pose share one optical anchor,
// including the first frame of an interrupted reverse 9 → 10 → 9.
Alignment _anchorFor(
  Alignment anchor,
  int length,
  double available,
  double width,
  double? minuteWidth,
) {
  if (length != 1 || minuteWidth == null || available <= width) return anchor;
  final shift = ((minuteWidth - width) / (available - width)).clamp(0.0, 1.0);
  return Alignment(anchor.x * (1 - 2 * shift), anchor.y);
}

// The colon advances half a digit in JournalTimerDigits. Preserve the
// original cap height through 10:00 on regular phones. A four-digit
// clock has room for 7/16 of the line height per digit at 390 dp, but
// a 320 dp pane at large type needs proportional fitting.
bool _keepHeight(bool keep, String value, Size slot) {
  if (!keep || !value.contains(':')) return keep;
  return slot.width >= slot.height * (value.length - .5) * 7 / 16;
}

class _CountdownRollState extends State<CountdownRoll>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late final _clock = AnimationController(vsync: this, value: 1);
  Map<int, _Wheel<String>> _wheels = const {};
  _Wheel<_NumberPose>? _format;
  int _level = Motion.level;
  bool _enabled = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  bool get _inView {
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed)
      return false;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.attached || !box.hasSize) return false;
    final view = RenderAbstractViewport.maybeOf(box);
    return view == null ||
        MatrixUtils.transformRect(
          box.getTransformTo(view),
          box.paintBounds,
        ).overlaps(view.paintBounds);
  }

  void _snap() {
    _wheels = const {};
    _format = null;
    _clock.value = 1;
  }

  void _syncEnabled() {
    _enabled =
        !context.reduceMotion &&
        TabWorkMode.activeOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_enabled || (_level != Motion.level && Motion.level != 0)) _snap();
    _level = Motion.level;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncEnabled();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _snap();
  }

  @override
  void didUpdateWidget(CountdownRoll old) {
    super.didUpdateWidget(old);
    _syncEnabled();
    if (old.value == widget.value) {
      if ((old.suffix != widget.suffix || old.unit != widget.unit) &&
          _clock.isAnimating)
        _snap();
      return;
    }
    final dir = widget.minutes <= old.minutes ? 1 : -1;
    final station = dir.toDouble();
    final now = _clock.value;
    // Enough physical settling time for the glyph to return to its original
    // baseline and alpha. At this duration the residual error is subpixel.
    final span = Motion.digitTravel;
    final seconds = span.inMicroseconds / Duration.microsecondsPerSecond;
    final next = <int, _Wheel<String>>{};
    final runningFormat = _clock.isAnimating ? _format : null;
    _Wheel<_NumberPose>? nextFormat;
    if (_enabled && _inView) {
      final number = _NumberPose(widget.value, widget.unit);
      final differentFormat =
          old.value.length != widget.value.length ||
          old.value.indexOf(':') != widget.value.indexOf(':');
      if (runningFormat != null) {
        nextFormat = runningFormat.retarget(
          now,
          number,
          dir,
          seconds,
          carry: (pose) => pose.continueAt(now, seconds),
        );
      } else if (differentFormat) {
        nextFormat = _Wheel<_NumberPose>(0, station, {
          0: _NumberPose(
            old.value,
            old.unit,
            wheels: _clock.isAnimating ? _wheels : const {},
          ).continueAt(now, seconds),
          station: number,
        }, duration: seconds);
      } else {
        for (var i = 0; i < widget.value.length; i++) {
          final before = _at(old.value, i), after = _at(widget.value, i);
          if (after == ':') continue;
          final running = _wheels[i];
          if (_clock.isAnimating && running != null) {
            next[i] = running.retarget(now, after, dir, seconds);
          } else if (before != after) {
            next[i] = _Wheel<String>(0, station, {
              0: before,
              station: after,
            }, duration: seconds);
          }
        }
      }
    }
    _wheels = next;
    _format = nextFormat;
    if (next.isEmpty && nextFormat == null) {
      _clock.value = 1;
    } else {
      _clock.duration = span;
      _clock.forward(from: 0);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = Text(
      widget.value + widget.unit + widget.suffix,
      style: widget.style,
      key: widget.textKey,
      textScaler: widget.textScaler,
    );
    final face = widget.face;
    Widget fittedFace() {
      if (!_keepHeight(widget.keepFaceHeight, widget.value, face!.size)) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: face.alignment,
          child: text,
        );
      }
      final measure = TextPainter(
        text: TextSpan(
          text: widget.value + widget.unit + widget.suffix,
          style: DefaultTextStyle.of(context).style.merge(widget.style),
        ),
        textDirection: Directionality.of(context),
        textScaler: widget.textScaler ?? MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout();
      final fitted = Size(
        math.min(measure.width, face.size.width),
        math.min(measure.height, face.size.height),
      );
      measure.dispose();
      return Align(
        alignment: _anchorFor(
          face.alignment,
          widget.value.length,
          face.size.width,
          fitted.width,
          widget.minuteWidth,
        ),
        child: SizedBox.fromSize(
          size: fitted,
          child: FittedBox(fit: BoxFit.fill, child: text),
        ),
      );
    }

    return _RollingInk(
      clock: _clock,
      wheels: _wheels,
      format: _format,
      opticalWidth: face?.size.width ?? widget.opticalWidth,
      alignment: face?.alignment,
      keepFaceHeight: widget.keepFaceHeight,
      minuteWidth: widget.minuteWidth,
      baselineShift: widget.baselineShift,
      direction: Directionality.of(context),
      opticalSeparator: face != null && widget.value.contains(':'),
      numericLength: widget.value.length,
      caption: widget.suffix,
      child: face == null
          ? text
          : SizedBox.fromSize(size: face.size, child: fittedFace()),
    );
  }
}

class _RollingInk extends SingleChildRenderObjectWidget {
  const _RollingInk({
    required this.clock,
    required this.wheels,
    required this.format,
    required this.opticalWidth,
    required this.alignment,
    required this.keepFaceHeight,
    required this.minuteWidth,
    required this.baselineShift,
    required this.direction,
    required this.opticalSeparator,
    required this.numericLength,
    required this.caption,
    required super.child,
  });
  final Animation<double> clock;
  final Map<int, _Wheel<String>> wheels;
  final _Wheel<_NumberPose>? format;
  final double? opticalWidth;
  final Alignment? alignment;
  final bool keepFaceHeight;
  final double? minuteWidth;
  final double baselineShift;
  final TextDirection direction;
  final bool opticalSeparator;
  final int numericLength;
  final String caption;
  bool get inline => caption.isNotEmpty;
  @override
  _RollBox createRenderObject(BuildContext context) => _RollBox(this);
  @override
  void updateRenderObject(BuildContext context, _RollBox renderObject) =>
      renderObject.config = this;
}

class _RollBox extends RenderProxyBox {
  _RollBox(this._config);
  _RollingInk _config;
  final _glyphs = <(String, int, int, bool), TextPainter>{};
  Object? _layoutKey;
  @override
  bool get isRepaintBoundary => true;

  // Allow the disappearing extra digit to occupy the already reserved
  // optical slot, even though the final paragraph now has one character.
  // This is paint bounds only: the real Text still supplies the layout.
  @override
  Rect get paintBounds {
    final extra = math.max(
      0.0,
      (_config.opticalWidth ?? size.width) - size.width,
    );
    final left = _config.direction == TextDirection.rtl ? -extra : 0.0;
    // When 60 becomes 1:01 the old, taller digits temporarily extend above
    // the new paragraph. Tell the compositor about their entire footprint.
    final slot = _config.opticalWidth;
    final rise = slot != null && slot > 0 && _config.format != null
        ? math.max(0.0, size.width / slot - 1) *
              (size.height + _config.baselineShift.abs())
        : 0.0;
    return Rect.fromLTWH(left, -rise, size.width + extra, size.height + rise);
  }

  void _clear() {
    for (final p in _glyphs.values) {
      p.dispose();
    }
    _glyphs.clear();
  }

  void _prepare(RenderParagraph paragraph) {
    final layoutKey = (
      paragraph.text,
      paragraph.constraints,
      paragraph.textScaler,
      paragraph.textDirection,
      paragraph.locale,
      paragraph.textAlign,
      paragraph.textHeightBehavior,
      paragraph.textWidthBasis,
      paragraph.strutStyle,
      paragraph.hyphens,
    );
    if (_layoutKey != layoutKey) {
      _clear();
      _layoutKey = layoutKey;
    }
  }

  void _tick() {
    // Drop outgoing paragraphs at rest instead of holding the previous
    // minute's full set of masks until the next tick.
    if (_config.clock.value == 1) _clear();
    if (_config.inline && _config.format != null) markNeedsLayout();
    markNeedsPaint();
  }

  // The compact pill has intrinsic width. Its outside edge and the
  // fitted caption must follow the same position as the changing digits.
  // Never run layout for ordinary ticks or the larger Home numeral.
  @override
  void performLayout() {
    super.performLayout();
    final wheel = _config.format;
    if (!_config.inline ||
        wheel == null ||
        _config.clock.value >= 1 ||
        child == null) {
      return;
    }
    final p = _paragraph(child!);
    if (p == null) return;
    _prepare(p);
    final (x, _) = wheel.sample(_config.clock.value);
    var total = 0.0, width = 0.0;
    for (final e in wheel.glyphs.entries) {
      final d = (e.key - x).abs();
      if (d >= 1) continue;
      final v = e.value;
      final weight = 1 - d * d * (3 - 2 * d);
      final ink = _ink(
        p,
        v.value + v.unit + _config.caption,
        0,
        numericLength: v.value.length,
        freeWidth: true,
      );
      width += weight * ink.width;
      total += weight;
    }
    if (total > 0) {
      size = constraints.constrain(Size(width / total, size.height));
    }
  }

  set config(_RollingInk c) {
    final old = _config;
    if (attached && c.clock != old.clock) {
      old.clock.removeListener(_tick);
      c.clock.addListener(_tick);
    }
    _config = c;
    if ((old.inline && old.format != null) || (c.inline && c.format != null))
      markNeedsLayout();
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.clock.addListener(_tick);
  }

  @override
  void detach() {
    _config.clock.removeListener(_tick);
    super.detach();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  // Shape every moving glyph in its real paragraph, not a standalone Text:
  // fallback faces, tracking, baseline and pixel snapping depend on context.
  TextPainter _ink(
    RenderParagraph p,
    String body,
    int hiddenMask, {
    int? numericLength,
    bool freeWidth = false,
  }) {
    final length = numericLength ?? _config.numericLength;
    return _glyphs.putIfAbsent((body, hiddenMask, length, freeWidth), () {
      final runs = <InlineSpan>[];
      var start = 0;
      bool hidden(int i) =>
          i < length ? (hiddenMask & (1 << i)) != 0 : hiddenMask < 0;
      while (start < body.length) {
        final invisible = hidden(start);
        var end = start + 1;
        while (end < body.length && hidden(end) == invisible) {
          end++;
        }
        runs.add(
          TextSpan(
            text: body.substring(start, end),
            style: invisible ? const TextStyle(color: Color(0x00000000)) : null,
          ),
        );
        start = end;
      }
      final source = p.text;
      return TextPainter(
        text: TextSpan(
          children: runs,
          style: source.style,
          locale: source is TextSpan ? source.locale : null,
        ),
        textAlign: p.textAlign,
        textScaler: p.textScaler,
        textDirection: p.textDirection,
        locale: p.locale,
        maxLines: p.maxLines,
        strutStyle: p.strutStyle,
        textHeightBehavior: p.textHeightBehavior,
        textWidthBasis: p.textWidthBasis,
        hyphens: p.hyphens,
        ellipsis: p.overflow == TextOverflow.ellipsis ? '\u2026' : null,
      )..layout(
        minWidth: freeWidth ? 0 : p.constraints.minWidth,
        maxWidth: freeWidth
            ? double.infinity
            : p.softWrap || p.overflow == TextOverflow.ellipsis
            ? p.constraints.maxWidth
            : double.infinity,
      );
    });
  }

  RenderParagraph? _paragraph(RenderObject r) {
    if (r is RenderParagraph) return r;
    RenderParagraph? found;
    r.visitChildren((child) {
      found ??= _paragraph(child);
    });
    return found;
  }

  // Adjacent stations divide the same height: smoothstep(d) and
  // smoothstep(1-d) sum to one. Each face turns about the shared edge.
  // Change the projection of the native shaped text, never rasterise it
  // into a temporary texture or disturb the stationary tabular columns.
  void _feather(
    Canvas canvas,
    Rect optical,
    double position,
    double lag,
    VoidCallback paint, {
    double? lift,
    int column = 0,
  }) {
    final d = position.abs();
    if (d >= 1) return;
    if (d < .00001 && lag.abs() < .00001) {
      paint();
      return;
    }

    final w = optical.width, h = optical.height;
    if (w <= 0 || h <= 0) return;
    final center = optical.center;
    final side = position.sign;
    final t = d * d * (3 - 2 * d);
    final alpha = (255 * (1 - t * t * (2 - t))).round();
    if (alpha == 0) return;
    final wave = math.sin(math.pi * t);
    final response = Motion.level == 1
        ? .23
        : (_config.opticalWidth == null ? .47 : 1.0);
    final lean = (column.isEven ? 1.0 : -.68) * response;
    // Bounded, differentiable even on rapid reversal. The delayed rim
    // keeps unfolding as the centre brakes and passes through its target.
    final flex = lag / math.sqrt(1 + 8 * lag * lag);
    final bend = flex * (1 - .75 * wave);
    final q = (side * wave * .6 + 1.15 * bend) * response;
    final shift = side * .48 * h * t - (position < 0 ? (lift ?? 0) * t : 0.0);
    final k = math.sqrt(q * q + .0004) - .02;
    final sy = (1 - t) * (1 - .09 * wave - .21 * bend * response);
    final sx = 1 - .48 * k - .13 * t - .04 * wave;
    final arc = (side * .085 * wave - .28 * bend) * lean * math.min(w, h);
    // Homogeneous division by 1 + q*y/h gives the two shoulders different
    // widths. The q*h/4 term pins the top and bottom at y = ±h/2 before
    // tilt. Adjacent changing digits lean into one another on the carry.
    final m = Matrix4.identity()
      ..setEntry(0, 0, sx)
      ..setEntry(0, 1, arc / h)
      ..setEntry(
        1,
        0,
        (.094 * wave * side + .155 * bend) * lean * h / w * (1 - t),
      )
      ..setEntry(1, 1, sy)
      ..setEntry(1, 3, sy * q * h * .25)
      ..setEntry(3, 1, q / h);
    canvas.save();
    canvas.translate(center.dx, center.dy + shift);
    if (alpha < 255) {
      final blur = math.min(2.2, h * .016 * t * t);
      final layer = Paint()..color = Color.fromARGB(alpha, 255, 255, 255);
      if (blur > .24) {
        layer.imageFilter = ui.ImageFilter.blur(
          sigmaX: 0,
          sigmaY: blur,
          tileMode: TileMode.decal,
        );
      }
      // Follow the moving baseline, including the much shorter hour face.
      // No aperture or stationary frame cuts through the old ink.
      canvas.saveLayer(
        Rect.fromCenter(center: Offset.zero, width: w + 20, height: h + 20),
        layer,
      );
    }
    canvas.transform(m.storage);
    canvas.translate(-center.dx, -center.dy);
    paint();
    if (alpha < 255) canvas.restore();
    canvas.restore();
  }

  Rect _glyphBounds(TextPainter ink, int index, Offset offset, double height) {
    final boxes = ink.getBoxesForSelection(
      TextSelection(baseOffset: index, extentOffset: index + 1),
    );
    if (boxes.isEmpty)
      return Rect.fromLTWH(offset.dx, offset.dy, ink.width, height);
    final box = boxes.first.toRect();
    return Rect.fromLTWH(offset.dx + box.left, offset.dy, box.width, height);
  }

  Rect _numericBounds(TextPainter ink, int length) {
    // Exactly the width used by FittedBox for the expanded, suffix-free
    // Journal digit face. Selection boxes may omit a trailing advance.
    if (ink.text?.toPlainText().length == length) {
      return Rect.fromLTWH(0, 0, ink.width, ink.height);
    }
    final boxes = ink.getBoxesForSelection(
      TextSelection(baseOffset: 0, extentOffset: length),
    );
    if (boxes.isEmpty) return Rect.fromLTWH(0, 0, ink.width, ink.height);
    var left = boxes.first.left, right = boxes.first.right;
    for (final box in boxes.skip(1)) {
      left = math.min(left, box.left);
      right = math.max(right, box.right);
    }
    return Rect.fromLTWH(left, 0, right - left, ink.height);
  }

  int _maskFor(Map<int, _Wheel<String>> wheels, int length) {
    var mask = 0;
    for (final col in wheels.keys) {
      mask |= 1 << (length - 1 - col);
    }
    return mask;
  }

  // JournalTimerDigits has 1000 units per em. The bounds of 0 are
  // [-66, 789], while the colon's are [-65, 519]. Raise only the two
  // dots to the optical centre of the numerals. Preserve the font's
  // tracking, the real text baseline, and the original compact UI font.
  void _paintFixed(
    Canvas canvas,
    RenderParagraph paragraph,
    String body,
    int hiddenMask,
    int length,
    Offset offset, {
    bool freeWidth = false,
  }) {
    final separator = _config.alignment == null ? -1 : body.indexOf(':');
    final shift = separator >= 0 && separator < length;
    final ink = _ink(
      paragraph,
      body,
      shift ? hiddenMask | (1 << separator) : hiddenMask,
      numericLength: length,
      freeWidth: freeWidth,
    );
    ink.paint(canvas, offset);
    if (!shift) return;
    _ink(
      paragraph,
      body,
      ~(1 << separator),
      numericLength: length,
      freeWidth: freeWidth,
    ).paint(canvas, offset.translate(0, -.1345 * ink.height));
  }

  /// Paint one complete numeric pose. When it contains a moving wheel (rapid
  /// 11→10→9, for example), reproduce the exact visible old glyphs instead
  /// of resetting to the previous final numeric string.
  void _paintNumericPose(
    Canvas canvas,
    RenderParagraph paragraph,
    _NumberPose pose,
    String suffix,
    Offset offset, {
    required bool freeWidth,
  }) {
    final length = pose.value.length;
    final body = pose.value + suffix;
    final all = (1 << length) - 1;
    final moving = _maskFor(pose.wheels, length);
    _paintFixed(
      canvas,
      paragraph,
      body,
      ~all | moving,
      length,
      offset,
      freeWidth: freeWidth,
    );
    for (final e in pose.wheels.entries) {
      final k = length - 1 - e.key, wheel = e.value;
      final (x, lag) = wheel.sample(_config.clock.value);
      for (final g in wheel.glyphs.entries) {
        final pos = g.key - x;
        if (pos.abs() >= 1 || g.value.isEmpty) continue;
        final ink = _ink(
          paragraph,
          body.replaceRange(k, k + 1, g.value),
          ~(1 << k),
          numericLength: length,
          freeWidth: freeWidth,
        );
        final optical = _glyphBounds(ink, k, offset, ink.height);
        _feather(
          canvas,
          optical,
          pos,
          lag,
          () => ink.paint(canvas, offset),
          column: e.key,
        );
      }
    }
  }

  void _paintFormat(
    Canvas canvas,
    RenderParagraph paragraph,
    Offset offset,
    String original,
    _Wheel<_NumberPose> wheel,
    double time,
  ) {
    final length = _config.numericLength;
    final inline = _config.inline;
    final (x, lag) = wheel.sample(time);

    // A unit is separate from the phrase it precedes. Keep the phrase
    // aligned at the trailing edge while the number gives up width.
    // Only the two currently visible stations can own a unit. Adding an
    // invisible third destination must not regroup the text being painted.
    final units = inline
        ? {
            for (final g in wheel.glyphs.entries)
              if ((g.key - x).abs() < 1) g.value.unit,
          }
        : const <String>{};
    final turningUnit = units.length > 1;
    var painted = false;
    final currentInk = _ink(paragraph, original, 0, numericLength: length);
    final currentBounds = _numericBounds(currentInk, length);
    final currentWidth = currentBounds.width;
    final reserve = _config.opticalWidth;
    // Width is relative to the reference height, not the current text.
    // 40 and 1:40 use the same fit wherever the full hour slot fits.
    // For longer values reconstruct the old fit about the same anchor.
    double fit(double width) => inline
        ? 1
        : reserve == null
        ? math.min(1, currentWidth / math.max(width, .001))
        : math.min(1, reserve / math.max(width, .001));
    final anchor = _config.alignment;
    // In a fixed face the canvas already uses reference coordinates.
    // Other callers are fitted by their parent around the *new* reading.
    final currentFit = anchor == null ? fit(currentWidth) : 1.0;
    for (final g in wheel.glyphs.entries) {
      final pos = g.key - x;
      if (pos.abs() >= 1) continue;
      final pose = g.value;
      final poseLength = pose.value.length;
      final suffix = pose.unit + _config.caption;

      final oldInk = _ink(
        paragraph,
        pose.value + suffix,
        0,
        numericLength: poseLength,
        freeWidth: true,
      );
      final oldBounds = _numericBounds(oldInk, poseLength);
      if (inline) {
        final body = pose.value + suffix;
        final end = poseLength + pose.unit.length;
        final tail = offset + Offset(size.width - oldInk.width, 0);
        if (!painted) {
          final keep = turningUnit ? end : poseLength;
          _ink(
            paragraph,
            body,
            (1 << keep) - 1,
            numericLength: keep,
            freeWidth: true,
          ).paint(canvas, tail);
          painted = true;
        }

        // The departing time and unit share only the space remaining
        // before the anchored phrase. Compress both around the same edge
        // instead of letting the unit run into the last digit.
        final right = turningUnit
            ? _numericBounds(oldInk, end).right
            : oldBounds.right;
        final scaleX = right > 0
            ? ((right + size.width - oldInk.width) / right).clamp(.01, 1.0)
            : 1.0;
        canvas.save();
        canvas.translate(offset.dx, 0);
        canvas.scale(scaleX, 1);
        canvas.translate(-offset.dx, 0);
        if (turningUnit && pose.unit.isNotEmpty) {
          final unit = _ink(
            paragraph,
            body,
            ~((1 << end) - (1 << poseLength)),
            numericLength: end,
            freeWidth: true,
          );
          final at = scaleX < 1 ? offset : tail;
          final lane = Rect.fromLTRB(
            at.dx + oldBounds.right,
            at.dy,
            at.dx + right,
            at.dy + oldInk.height,
          );
          // Keep the unit upright as the digit's own rim rebounds.
          _feather(canvas, lane, pos, 0, () => unit.paint(canvas, at));
        }
      }
      final ratio = fit(oldBounds.width) / currentFit;
      final width = oldBounds.width * ratio;
      final verticalRatio =
          _keepHeight(_config.keepFaceHeight, pose.value, size) ? 1.0 : ratio;
      final height = oldBounds.height * verticalRatio;
      // Preserve the fitted horizontal anchor through format reversals.
      final dx = inline
          ? oldBounds.left
          : anchor != null
          ? _anchorFor(
              anchor,
              poseLength,
              size.width,
              width,
              _config.minuteWidth,
            ).alongSize(Size(size.width - width, 0)).dx
          : currentBounds.left +
                (_config.direction == TextDirection.rtl
                    ? currentWidth - width
                    : 0.0);
      final dy =
          currentBounds.height -
          height +
          _config.baselineShift * (verticalRatio - 1);
      final optical = Rect.fromLTWH(
        offset.dx + dx,
        offset.dy + dy,
        width,
        height,
      );
      _feather(
        canvas,
        optical,
        pos,
        lag,
        () {
          canvas.save();
          canvas.translate(optical.left, optical.top);
          canvas.scale(ratio, verticalRatio);
          _paintNumericPose(
            canvas,
            paragraph,
            pose,
            suffix,
            Offset(-oldBounds.left, 0),

            freeWidth: true,
          );
          canvas.restore();
        },
        lift:
            currentBounds.height / currentFit -
            height +
            _config.baselineShift * (verticalRatio - 1 / currentFit),
      );
      if (inline) canvas.restore();
    }
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = _config;
    final resting =
        c.clock.value >= 1 || (c.wheels.isEmpty && c.format == null);
    if (child == null || (resting && !c.opticalSeparator)) {
      super.paint(context, offset);
      return;
    }
    final paragraph = _paragraph(child!);
    if (paragraph == null) {
      super.paint(context, offset);
      return;
    }
    _prepare(paragraph);
    final original = paragraph.text.toPlainText();
    final canvas = context.canvas;
    final t = c.clock.value;
    if (!resting && c.format != null) {
      _paintFormat(canvas, paragraph, offset, original, c.format!, t);
      return;
    }
    if (c.alignment != null) {
      // A regular tick stays in the same format. Use exactly the matrix
      // used to paint the settled Text (including RTL and a tight fit).
      canvas.save();
      canvas.translate(offset.dx, offset.dy);
      canvas.transform(paragraph.getTransformTo(this).storage);
      offset = Offset.zero;
    }
    final wheels = resting ? const <int, _Wheel<String>>{} : c.wheels;
    final movingMask = _maskFor(wheels, c.numericLength);
    _paintFixed(
      canvas,
      paragraph,
      original,
      movingMask,
      c.numericLength,
      offset,
    );
    for (final e in wheels.entries) {
      final k = c.numericLength - 1 - e.key, wheel = e.value;
      final (x, lag) = wheel.sample(t);
      for (final g in wheel.glyphs.entries) {
        final pos = g.key - x;
        if (pos.abs() >= 1 || g.value.isEmpty) continue;
        final body = original.replaceRange(k, k + 1, g.value);
        final ink = _ink(paragraph, body, ~(1 << k));
        final optical = _glyphBounds(ink, k, offset, size.height);
        _feather(
          canvas,
          optical,
          pos,
          lag,
          () => ink.paint(canvas, offset),
          column: e.key,
        );
      }
    }
    if (c.alignment != null) canvas.restore();
  }
}
