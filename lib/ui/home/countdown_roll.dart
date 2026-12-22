import 'package:flutter/rendering.dart'
    show PipelineOwner, RenderParagraph, RenderProxyBox;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';

/// The real, final Text always controls sizing and semantics. Only changed
/// digit cells are clipped and repainted while a minute turns over.
class CountdownRoll extends StatefulWidget {
  const CountdownRoll({
    super.key,
    required this.value,
    required this.minutes,
    required this.style,
    this.suffix = '',
    this.textKey,
    this.textScaler,
  });
  final String value, suffix;
  final int minutes;
  final TextStyle style;
  final Key? textKey;
  final TextScaler? textScaler;
  @override
  State<CountdownRoll> createState() => _CountdownRollState();
}

String _at(String s, int column) =>
    column < s.length ? s[s.length - 1 - column] : '';

class _Wheel {
  const _Wheel(this.from, this.to, this.glyphs);
  final double from;
  final int to;
  final Map<int, String> glyphs;
  double at(double t) => from + (to - from) * t;
  _Wheel retarget(double t, String target, int direction) {
    final x = at(t);
    if (glyphs[to] == target) return _Wheel(x, to, glyphs);
    final near = {
      for (final e in glyphs.entries)
        if ((e.key - x).abs() < 1.001) e.key: e.value,
    };
    // On reversal reuse the visible original glyph. On rapid retarget, never
    // replace a partly visible glyph; insert the new one outside the aperture.
    final existing = near.entries.where((e) => e.value == target).firstOrNull;
    final dest =
        existing?.key ??
        (direction > 0 ? (x + .999999).ceil() : (x - .999999).floor());
    return _Wheel(x, dest, {...near, dest: target});
  }
}

class _CountdownRollState extends State<CountdownRoll>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(vsync: this, value: 1);
  Map<int, _Wheel> _wheels = const {};
  bool _enabled = false;
  // A small spatial overshoot followed by a quiet landing; calm mode has
  // no overshoot, and Reduce Motion never starts the controller.
  static double _ease(double t) =>
      (Motion.level == 1 ? Motion.standard : const Cubic(.23, 1.24, .38, 1.0))
          .transform(t);
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        !context.reduceMotion &&
        TabWorkMode.activeOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        (ModalRoute.isCurrentOf(context) ?? true);
    if (!_enabled) {
      _wheels = const {};
      _clock.value = 1;
    }
  }

  @override
  void didUpdateWidget(CountdownRoll old) {
    super.didUpdateWidget(old);
    if (old.value == widget.value) return;
    final dir = widget.minutes <= old.minutes ? 1 : -1;
    final now = _ease(_clock.value);
    final next = <int, _Wheel>{};
    if (_enabled) {
      for (var i = 0; i < widget.value.length; i++) {
        final before = _at(old.value, i), after = _at(widget.value, i);
        if (after == ':') continue;
        final running = _wheels[i];
        if (_clock.isAnimating && running != null) {
          next[i] = running.retarget(now, after, dir);
        } else if (before != after) {
          next[i] = _Wheel(0, dir, {
            0: before == ':' ? '' : before,
            dir: after,
          });
        }
      }
    }
    _wheels = next;
    if (next.isEmpty) {
      _clock.value = 1;
    } else {
      _clock.duration = Motion.level == 1 ? Motion.short : Motion.ms(420);
      _clock.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return _RollingInk(
      clock: _clock,
      wheels: _wheels,
      numericLength: widget.value.length,
      child: Text(
        widget.value + widget.suffix,
        style: widget.style,
        key: widget.textKey,
        textScaler: widget.textScaler,
      ),
    );
  }
}

class _RollingInk extends SingleChildRenderObjectWidget {
  const _RollingInk({
    required this.clock,
    required this.wheels,
    required this.numericLength,
    required super.child,
  });
  final Animation<double> clock;
  final Map<int, _Wheel> wheels;
  final int numericLength;
  @override
  _RollBox createRenderObject(BuildContext context) => _RollBox(this);
  @override
  void updateRenderObject(BuildContext context, _RollBox renderObject) =>
      renderObject.config = this;
}

class _RollBox extends RenderProxyBox {
  _RollBox(this._config);
  _RollingInk _config;
  final _glyphs = <(String, int), TextPainter>{};
  Object? _layoutKey;
  @override
  bool get isRepaintBoundary => true;
  void _clear() {
    for (final p in _glyphs.values) {
      p.dispose();
    }
    _glyphs.clear();
  }

  set config(_RollingInk c) {
    final old = _config;
    if (attached && c.clock != old.clock) {
      old.clock.removeListener(markNeedsPaint);
      c.clock.addListener(markNeedsPaint);
    }
    _config = c;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _config.clock.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _config.clock.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void dispose() {
    _clear();
    super.dispose();
  }

  // Shape every moving glyph in its real paragraph, not a standalone Text:
  // fallback faces, tracking, baseline and pixel snapping depend on context.
  TextPainter _ink(RenderParagraph p, String body, int hiddenMask) =>
      _glyphs.putIfAbsent((body, hiddenMask), () {
        final runs = <InlineSpan>[];
        var start = 0;
        bool hidden(int i) => i < _config.numericLength
            ? (hiddenMask & (1 << i)) != 0
            : hiddenMask < 0;
        while (start < body.length) {
          final invisible = hidden(start);
          var end = start + 1;
          while (end < body.length && hidden(end) == invisible) {
            end++;
          }
          runs.add(
            TextSpan(
              text: body.substring(start, end),
              style: invisible
                  ? const TextStyle(color: Color(0x00000000))
                  : null,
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
          minWidth: p.constraints.minWidth,
          maxWidth: p.softWrap || p.overflow == TextOverflow.ellipsis
              ? p.constraints.maxWidth
              : double.infinity,
        );
      });
  RenderParagraph? _paragraph(RenderObject r) {
    if (r is RenderParagraph) return r;
    RenderParagraph? found;
    r.visitChildren((child) {
      found ??= _paragraph(child);
    });
    return found;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = _config;
    if (c.clock.value >= 1 || c.wheels.isEmpty || child == null) {
      super.paint(context, offset);
      return;
    }
    final paragraph = _paragraph(child!);
    if (paragraph == null) {
      super.paint(context, offset);
      return;
    }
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
    final original = paragraph.text.toPlainText();
    final canvas = context.canvas;
    var movingMask = 0;
    for (final col in c.wheels.keys) {
      movingMask |= 1 << (c.numericLength - 1 - col);
    }
    // Preserve stationary glyphs exactly: shape the entire original phrase and
    // hide just the turning glyphs by ink, not hard cell borders. In this font
    // optical overhang can cross even a tabular cell's geometric boundary.
    _ink(paragraph, original, movingMask).paint(canvas, offset);
    final t = _CountdownRollState._ease(c.clock.value);
    final bounds = offset & size;
    canvas.save();
    canvas.clipRect(bounds);
    for (final e in c.wheels.entries) {
      final k = c.numericLength - 1 - e.key, wheel = e.value;
      final x = wheel.at(t);
      for (final g in wheel.glyphs.entries) {
        final pos = g.key - x, d = pos.abs();
        if (d >= 1 || g.value.isEmpty) continue;
        final body = original.replaceRange(k, k + 1, g.value);
        final ink = _ink(paragraph, body, ~(1 << k));
        if (d < .00001) {
          ink.paint(canvas, offset);
          continue;
        }
        // A shorter throw and soft ingress/egress keep the numeral in the
        // open composition rather than sliding behind a rectangular mask.
        final visible = 1 - d;
        final alpha = (255 * visible * visible * (3 - 2 * visible)).round();
        if (alpha == 0) continue;
        final feather = (d * 4).clamp(0.0, 1.0);
        final edge = Color.fromARGB(
          (255 * (1 - feather)).round(),
          255,
          255,
          255,
        );
        canvas.saveLayer(
          bounds,
          Paint()..color = Color.fromARGB(alpha, 255, 255, 255),
        );
        ink.paint(canvas, offset + Offset(0, pos * size.height * .56));
        final fade = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [edge, const Color(0xFFFFFFFF), const Color(0xFFFFFFFF), edge],
          stops: const [0, .16, .84, 1],
        );
        canvas.drawRect(
          bounds,
          Paint()
            ..blendMode = BlendMode.dstIn
            ..shader = fade.createShader(bounds),
        );
        canvas.restore();
      }
    }
    canvas.restore();
  }
}
