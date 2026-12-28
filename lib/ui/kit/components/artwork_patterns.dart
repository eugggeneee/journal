import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/painting.dart';

/// The vector motifs are exclusively decoration. Paths are normalized,
/// immutable by convention, and built lazily once for each selected family.
/// No additional controller, timer, data observation or semantics is attached.
abstract final class JournalArtPatterns {
  static final _hero = <int, List<_ArtLayer>>{};
  static final _metrics = <(int, int), List<_ArtLayer>>{};
  static final _lesson = <int, List<_ArtLayer>>{};
  static final _empty = <int, List<_ArtLayer>>{};

  static void hero(
    Canvas canvas,
    Size size, {
    required int variant,
    required Color ink,
    required double open,
    required double strain,
  }) {
    if (variant == 0 || size.isEmpty) return;
    final layers = _hero.putIfAbsent(variant, () => _heroLayers(variant));
    final expansion = open.clamp(0.0, 1.0);
    final flex = strain.clamp(0.0, 1.0);
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    for (final (index, layer) in layers.indexed) {
      final alpha = layer.alpha * (layer.companion ? expansion : 1);
      if (alpha <= 0) continue;
      // The fold already presents a spring coordinate. Borrow it for the
      // ornamental shoulder; both endpoints have precisely zero deformation.
      final dx =
          (layer.companion
              ? -.032
              : index.isEven
              ? .027
              : -.014) *
          size.width *
          flex;
      final dy = (layer.companion ? .016 : -.02) * size.height * flex;
      _draw(
        canvas,
        layer,
        size,
        ink.withValues(alpha: alpha),
        offset: Offset(dx, dy),
        scaleY: 1 + .045 * flex,
        strokeScale: size.width,
      );
    }
    canvas.restore();
  }

  static void metric(
    Canvas canvas,
    Size size, {
    required int category,
    required int variant,
    required Color ink,
    required double visibility,
  }) {
    if (variant == 0 || size.isEmpty || visibility <= 0) return;
    final layers = _metrics.putIfAbsent((
      category,
      variant,
    ), () => _metricLayers(category, variant));
    for (final layer in layers) {
      _draw(
        canvas,
        layer,
        size,
        ink.withValues(alpha: layer.alpha * visibility.clamp(0.0, 1.0)),
      );
    }
  }

  static void lesson(
    Canvas canvas,
    Size size, {
    required int variant,
    required Color base,
    required Color ink,
    required double bow,
  }) {
    if (variant == 0 || size.isEmpty) return;
    final layers = _lesson.putIfAbsent(variant, () => _lessonLayers(variant));
    final flex = bow.clamp(0.0, 1.0);
    final drift = math.min(size.width * .11, 40.0) * flex;
    // The existing HeaderPainter clips to the active card. The two sheets
    // are opaque colors blended with the exact base, so overlapping faces
    // never accumulate contrast or alter the selected/ordinary card palette.
    for (final (index, layer) in layers.indexed) {
      final alpha = math.min(.125, layer.alpha + .012 * flex);
      _draw(
        canvas,
        layer,
        size,
        Color.alphaBlend(ink.withValues(alpha: alpha), base),
        offset: Offset(index == 0 ? drift : -drift * .65, 0),
        scaleY: 1 + .055 * flex,
      );
    }
  }

  static void empty(
    Canvas canvas,
    Size size, {
    required int variant,
    required Color ink,
    required bool rtl,
    required bool tonal,
  }) {
    if (variant == 0 || size.isEmpty) return;
    final layers = _empty.putIfAbsent(variant, () => _emptyLayers(variant));
    // The original art occupies the top end of the card. Only the decorative
    // lane is repainted, not the semantic marker, title or action.
    final extent = Size(size.width * .75, math.min(185, size.height));
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (rtl) {
      canvas.translate(extent.width, 0);
      canvas.scale(-1, 1);
    } else {
      canvas.translate(size.width - extent.width, 0);
    }
    for (final layer in layers) {
      final alpha = layer.alpha * (tonal ? 1.65 : 1.0);
      _draw(canvas, layer, extent, ink.withValues(alpha: alpha));
    }
    canvas.restore();
  }

  static void _draw(
    Canvas canvas,
    _ArtLayer layer,
    Size size,
    Color color, {
    Offset offset = Offset.zero,
    double scaleY = 1,
    double? strokeScale,
  }) {
    final matrix = Float64List.fromList([
      size.width,
      0,
      0,
      0,
      0,
      size.height * scaleY,
      0,
      0,
      0,
      0,
      1,
      0,
      offset.dx,
      offset.dy + size.height * (1 - scaleY) / 2,
      0,
      1,
    ]);
    final path = layer.path.transform(matrix);
    final paint = Paint()..color = color;
    if (layer.stroke > 0) {
      paint
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth =
            layer.stroke * (strokeScale ?? math.min(size.width, size.height));
    }
    canvas.drawPath(path, paint);
  }
}

class _ArtLayer {
  const _ArtLayer(
    this.path,
    this.alpha, {
    this.stroke = 0,
    this.companion = false,
  });
  final Path path;
  final double alpha, stroke;
  final bool companion;
}

/// Smooth periodic contour: cubic Catmull–Rom interpolation of a small,
/// cached array of parametric points. Never a bitmap or a polygonal edge.
Path _smoothContour(Offset Function(double) point) {
  const count = 64;
  final points = List.generate(count, (i) => point(i * 2 * math.pi / count));
  final path = Path()..moveTo(points.first.dx, points.first.dy);
  for (var i = 0; i < count; i++) {
    final a = points[(i + count - 1) % count];
    final b = points[i];
    final c = points[(i + 1) % count];
    final d = points[(i + 2) % count];
    final p1 = b + (c - a) / 6;
    final p2 = c - (d - b) / 6;
    path.cubicTo(p1.dx, p1.dy, p2.dx, p2.dy, c.dx, c.dy);
  }
  return path..close();
}

Path _blob(
  double cx,
  double cy,
  double rx,
  double ry, {
  int lobes = 5,
  double amplitude = .10,
  double phase = 0,
  double skew = 0,
}) => _smoothContour((t) {
  final r =
      1 +
      amplitude * math.sin(lobes * t + phase) +
      amplitude * .27 * math.cos(3 * t - phase);
  final x = r * rx * math.cos(t), y = r * ry * math.sin(t);
  return Offset(cx + x + skew * y, cy + y);
});

Offset _rotate(double cx, double cy, double x, double y, double rot) => Offset(
  cx + x * math.cos(rot) - y * math.sin(rot),
  cy + x * math.sin(rot) + y * math.cos(rot),
);

Path _heroBlob(
  double cx,
  double cy,
  double rx,
  double ry,
  int lobes,
  double amplitude,
  double phase,
  double rotation,
) => _smoothContour((t) {
  final r = 1 + amplitude * math.cos(lobes * (t - phase));
  return _rotate(cx, cy, rx * r * math.cos(t), ry * r * math.sin(t), rotation);
});

Path _superellipse(
  double cx,
  double cy,
  double rx,
  double ry,
  double degree,
  double rotation,
) => _smoothContour((t) {
  final c = math.cos(t), s = math.sin(t);
  final x = rx * c.sign * math.pow(c.abs(), 2 / degree).toDouble();
  final y = ry * s.sign * math.pow(s.abs(), 2 / degree).toDouble();
  return _rotate(cx, cy, x, y, rotation);
});

Path _orbit(double radius) => Path()
  ..addArc(
    Rect.fromCenter(
      center: const Offset(.98, .48),
      width: 2 * radius,
      height: 2 * radius * .81,
    ),
    101 * math.pi / 180,
    173 * math.pi / 180,
  );

// 01 is the existing _HeroEcho. 02–10 are the approved Home motif paths.
List<_ArtLayer> _heroLayers(int variant) => switch (variant) {
  1 => [
    _ArtLayer(_heroBlob(1.05, .34, .61, .52, 1, 0, 0, -.28), .053),
    _ArtLayer(_orbit(.37), .125, stroke: .013),
    _ArtLayer(_orbit(.43), .096, stroke: .013),
    _ArtLayer(
      _heroBlob(-.08, .97, .45, .27, 1, 0, 0, -.2),
      .052,
      companion: true,
    ),
  ],
  2 => [
    _ArtLayer(_heroBlob(.84, .43, .42, .34, 4, .24, .68, -.16), .115),
    _ArtLayer(
      _heroBlob(-.07, 1.05, .36, .33, 4, .14, .1, .25),
      .064,
      companion: true,
    ),
  ],
  3 => [
    _ArtLayer(
      Path()
        ..moveTo(-.1, .84)
        ..cubicTo(.17, .55, .39, .55, .63, .68)
        ..cubicTo(.84, .80, .93, .68, 1.1, .36)
        ..cubicTo(1.24, .76, 1.2, 1.12, 1.06, 1.17)
        ..cubicTo(.65, 1.16, .18, 1.18, -.1, .84)
        ..close(),
      .077,
      companion: true,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.41, -.09)
        ..cubicTo(.67, .13, .62, .27, .84, .34)
        ..cubicTo(.97, .38, 1.14, .28, 1.16, .22)
        ..cubicTo(1.28, -.05, 1.04, -.18, .41, -.09)
        ..close(),
      .112,
    ),
  ],
  4 => [
    _ArtLayer(_superellipse(1.02, .37, .46, .56, 2.4, -.23), .108),
    _ArtLayer(_superellipse(1.06, .38, .32, .40, 2.5, -.23), .050),
    _ArtLayer(
      _superellipse(-.07, 1.12, .46, .33, 3.8, .21),
      .060,
      companion: true,
    ),
  ],
  5 => [
    _ArtLayer(
      Path()
        ..moveTo(.76, -.10)
        ..cubicTo(.62, .1, .89, .18, .81, .37)
        ..cubicTo(.72, .60, .43, .64, .49, .81)
        ..cubicTo(.55, .94, .85, .96, 1.06, .86)
        ..cubicTo(1.14, .55, 1.13, .14, .76, -.10)
        ..close(),
      .100,
    ),
    _ArtLayer(
      Path()
        ..moveTo(-.1, .94)
        ..cubicTo(.26, .65, .3, .80, .67, .91)
        ..cubicTo(.86, .95, 1.02, .84, 1.12, .71)
        ..cubicTo(1.13, 1.18, .38, 1.26, -.1, .94)
        ..close(),
      .056,
      companion: true,
    ),
  ],
  6 => [
    _ArtLayer(_heroBlob(.96, .27, .39, .39, 8, .105, .25, .08), .115),
    _ArtLayer(_heroBlob(.96, .27, .27, .27, 8, .055, .25, .08), .065),
    _ArtLayer(
      _heroBlob(-.12, 1.02, .35, .30, 6, .12, .02, .25),
      .057,
      companion: true,
    ),
  ],
  7 => [
    _ArtLayer(_heroBlob(.88, .52, .44, .30, 3, .24, .7, -.26), .113),
    _ArtLayer(
      _heroBlob(-.06, .95, .43, .24, 3, .14, .08, .2),
      .062,
      companion: true,
    ),
  ],
  8 => [
    _ArtLayer(
      Path()
        ..moveTo(1.03, -.12)
        ..cubicTo(.57, .03, .51, .28, .72, .50)
        ..cubicTo(.88, .65, .99, .74, 1.13, .91)
        ..cubicTo(1.34, .40, 1.21, .09, 1.03, -.12)
        ..close(),
      .113,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.98, .02)
        ..cubicTo(.92, .25, .68, .32, .72, .48)
        ..cubicTo(.82, .62, .96, .67, 1.1, .73)
        ..cubicTo(1.2, .35, 1.10, .09, .98, .02)
        ..close(),
      .052,
    ),
    _ArtLayer(
      _heroBlob(-.05, 1.03, .37, .26, 2, .08, .5, .5),
      .059,
      companion: true,
    ),
  ],
  9 => [
    _ArtLayer(_superellipse(.92, .35, .40, .38, 4.2, -.38), .107),
    _ArtLayer(_superellipse(1.14, .79, .43, .37, 4.2, -.36), .071),
    _ArtLayer(
      _superellipse(-.04, 1.09, .39, .39, 3.6, .33),
      .061,
      companion: true,
    ),
  ],
  _ => const [],
};
// Original vector path bank ported from the approved artwork previews.
List<_ArtLayer> _metricLayers(int category, int variant) => switch ((
  category,
  variant,
)) {
  (0, 1) => [
    _ArtLayer(
      _blob(
        .88,
        .86,
        .53,
        .62,
        lobes: 4,
        amplitude: .16,
        phase: 1.2,
        skew: -.16,
      ),
      .115,
    ),
  ],
  (0, 2) => [
    _ArtLayer(
      Path()
        ..moveTo(.18, 1.03)
        ..cubicTo(.2, .48, .51, .63, .66, .49)
        ..cubicTo(.9, .22, 1.05, .44, 1.07, .49)
        ..lineTo(1.07, 1.04)
        ..close(),
      .105,
    ),
    _ArtLayer(
      _blob(1.0, .85, .44, .49, lobes: 3, amplitude: .16, phase: 2.4, skew: 0),
      .055,
    ),
  ],
  (0, 3) => [
    _ArtLayer(
      _blob(
        .88,
        .86,
        .53,
        .62,
        lobes: 5,
        amplitude: .12,
        phase: .3,
        skew: -.16,
      ),
      .115,
    ),
    _ArtLayer(
      _blob(1.09, .91, .3, .38, lobes: 4, amplitude: .14, phase: 1.3, skew: 0),
      .052,
    ),
  ],
  (0, 4) => [
    _ArtLayer(
      _blob(.88, .86, .53, .62, lobes: 3, amplitude: .19, phase: .4, skew: .12),
      .115,
    ),
  ],
  (0, 5) => [
    _ArtLayer(
      _blob(
        .88,
        .86,
        .53,
        .62,
        lobes: 4,
        amplitude: .17,
        phase: 2.8,
        skew: -.16,
      ),
      .115,
    ),
  ],
  (0, 6) => [
    _ArtLayer(
      Path()
        ..moveTo(.18, 1.03)
        ..cubicTo(.2, .48, .51, .63, .66, .49)
        ..cubicTo(.9, .22, 1.05, .44, 1.07, .49)
        ..lineTo(1.07, 1.04)
        ..close(),
      .105,
    ),
    _ArtLayer(
      _blob(1.0, .85, .44, .49, lobes: 2, amplitude: .13, phase: 1.3, skew: 0),
      .055,
    ),
  ],
  (0, 7) => [
    _ArtLayer(
      _blob(
        .88,
        .86,
        .53,
        .62,
        lobes: 3,
        amplitude: .21,
        phase: 1.6,
        skew: -.16,
      ),
      .115,
    ),
    _ArtLayer(
      _blob(1.09, .91, .3, .38, lobes: 4, amplitude: .14, phase: 2.6, skew: 0),
      .052,
    ),
  ],
  (0, 8) => [
    _ArtLayer(
      Path()
        ..moveTo(.18, 1.03)
        ..cubicTo(.2, .48, .51, .63, .66, .49)
        ..cubicTo(.9, .22, 1.05, .44, 1.07, .49)
        ..lineTo(1.07, 1.04)
        ..close(),
      .105,
    ),
    _ArtLayer(
      _blob(1.0, .85, .44, .49, lobes: 5, amplitude: .09, phase: 2.1, skew: 0),
      .055,
    ),
  ],
  (0, 9) => [
    _ArtLayer(
      _blob(
        .88,
        .86,
        .53,
        .62,
        lobes: 6,
        amplitude: .13,
        phase: 1.2,
        skew: -.16,
      ),
      .115,
    ),
    _ArtLayer(
      _blob(1.09, .91, .3, .38, lobes: 4, amplitude: .14, phase: 2.2, skew: 0),
      .052,
    ),
  ],
  (1, 1) => [
    _ArtLayer(
      Path()
        ..moveTo(.21, 1.04)
        ..quadraticBezierTo(.1, .37, .5, .3)
        ..quadraticBezierTo(.78, .12, 1.08, .32),
      .11,
      stroke: .06,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.33, 1.04)
        ..quadraticBezierTo(.22, .37, .62, .3)
        ..quadraticBezierTo(.9, .12, 1.2, .32),
      .085,
      stroke: .06,
    ),
  ],
  (1, 2) => [
    _ArtLayer(
      Path()
        ..moveTo(.11, 1.04)
        ..cubicTo(.35, .33, .38, .53, .78, .34)
        ..cubicTo(.91, .27, 1.03, .22, 1.07, .14),
      .11,
      stroke: .08,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.28, 1.04)
        ..cubicTo(.48, .45, .63, .62, .91, .44)
        ..lineTo(1.11, .31),
      .07,
      stroke: .05,
    ),
  ],
  (1, 3) => [
    _ArtLayer(
      Path()
        ..moveTo(.21, 1.04)
        ..quadraticBezierTo(.1, .29, .5, .22)
        ..quadraticBezierTo(.78, .12, 1.08, .32),
      .11,
      stroke: .06,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.35, 1.04)
        ..quadraticBezierTo(.24, .29, .64, .22)
        ..quadraticBezierTo(.92, .12, 1.22, .32),
      .085,
      stroke: .06,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.48, 1.04)
        ..quadraticBezierTo(.37, .29, .77, .22)
        ..quadraticBezierTo(1.05, .12, 1.35, .32),
      .085,
      stroke: .06,
    ),
  ],
  (1, 4) => [
    _ArtLayer(
      Path()
        ..moveTo(.19, 1.03)
        ..cubicTo(.24, .57, .75, .23, 1.07, .54),
      .115,
      stroke: .08,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.4, 1.05)
        ..cubicTo(.42, .73, .77, .51, 1.1, .68),
      .07,
      stroke: .07,
    ),
  ],
  (1, 5) => [
    _ArtLayer(
      Path()
        ..moveTo(.15, 1.06)
        ..cubicTo(.3, .73, .54, .93, .61, .57)
        ..cubicTo(.67, .3, .89, .29, 1.11, .4),
      .113,
      stroke: .07,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.39, 1.06)
        ..cubicTo(.55, .89, .72, .86, .79, .63)
        ..quadraticBezierTo(.88, .44, 1.11, .53),
      .069,
      stroke: .06,
    ),
  ],
  (1, 6) => [
    _ArtLayer(
      Path()
        ..moveTo(.21, 1.04)
        ..quadraticBezierTo(.1, .29, .5, .22)
        ..quadraticBezierTo(.78, .12, 1.08, .32),
      .11,
      stroke: .06,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.33, 1.04)
        ..quadraticBezierTo(.22, .29, .62, .22)
        ..quadraticBezierTo(.9, .12, 1.2, .32),
      .085,
      stroke: .06,
    ),
  ],
  (1, 7) => [
    _ArtLayer(
      Path()
        ..moveTo(.28, 1.05)
        ..cubicTo(.1, .73, .34, .32, .63, .29)
        ..cubicTo(.87, .27, 1.05, .45, 1.11, .68),
      .112,
      stroke: .08,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.48, 1.05)
        ..cubicTo(.34, .79, .49, .56, .69, .55)
        ..quadraticBezierTo(.9, .55, 1.11, .79),
      .071,
      stroke: .06,
    ),
  ],
  (1, 8) => [
    _ArtLayer(
      Path()
        ..moveTo(.21, 1.04)
        ..quadraticBezierTo(.1, .45, .5, .38)
        ..quadraticBezierTo(.78, .12, 1.08, .32),
      .11,
      stroke: .06,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.33, 1.04)
        ..quadraticBezierTo(.22, .45, .62, .38)
        ..quadraticBezierTo(.9, .12, 1.2, .32),
      .085,
      stroke: .06,
    ),
  ],
  (1, 9) => [
    _ArtLayer(
      Path()
        ..moveTo(.17, 1.04)
        ..quadraticBezierTo(.6, .24, 1.1, .58),
      .1,
      stroke: .1,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.39, 1.04)
        ..quadraticBezierTo(.77, .43, 1.1, .71),
      .065,
      stroke: .06,
    ),
  ],
  (2, 1) => [
    _ArtLayer(
      Path()
        ..moveTo(.14, 1.04)
        ..cubicTo(.14, .64, .43, .69, .55, .47)
        ..cubicTo(.69, .16, .92, .27, 1.11, .12)
        ..lineTo(1.11, 1.04)
        ..close(),
      .112,
    ),
    _ArtLayer(
      _blob(.99, .8, .4, .4, lobes: 4, amplitude: .13, phase: 1.3, skew: -.13),
      .055,
    ),
  ],
  (2, 2) => [
    _ArtLayer(
      Path()
        ..moveTo(.16, 1.04)
        ..cubicTo(.23, .68, .62, .69, .68, .35)
        ..cubicTo(.73, .11, .96, .1, 1.09, -.03)
        ..lineTo(1.09, 1.04)
        ..close(),
      .11,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.53, 1.04)
        ..cubicTo(.77, .8, .67, .48, 1.09, .32)
        ..lineTo(1.09, 1.04)
        ..close(),
      .065,
    ),
  ],
  (2, 3) => [
    _ArtLayer(
      Path()
        ..moveTo(.12, 1.04)
        ..cubicTo(.23, .64, .58, .77, .74, .6)
        ..cubicTo(.9, .45, .91, .31, 1.1, .27)
        ..lineTo(1.1, 1.04)
        ..close(),
      .112,
    ),
  ],
  (2, 4) => [
    _ArtLayer(
      _blob(
        1.04,
        .85,
        .66,
        .61,
        lobes: 3,
        amplitude: .18,
        phase: 2.1,
        skew: -.12,
      ),
      .111,
    ),
  ],
  (2, 5) => [
    _ArtLayer(
      _blob(
        .89,
        1.01,
        .47,
        .45,
        lobes: 4,
        amplitude: .17,
        phase: 1.4,
        skew: -.17,
      ),
      .11,
    ),
    _ArtLayer(
      _blob(
        1.12,
        .6,
        .37,
        .42,
        lobes: 4,
        amplitude: .14,
        phase: 3.8,
        skew: .12,
      ),
      .059,
    ),
  ],
  (2, 6) => [
    _ArtLayer(
      Path()
        ..moveTo(.01, 1.04)
        ..cubicTo(.24, .72, .37, .85, .55, .58)
        ..cubicTo(.7, .38, .77, .6, 1.1, .24)
        ..lineTo(1.1, 1.04)
        ..close(),
      .111,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.32, 1.04)
        ..cubicTo(.63, .7, .62, .95, .85, .67)
        ..quadraticBezierTo(1.0, .55, 1.1, .57)
        ..lineTo(1.1, 1.04)
        ..close(),
      .055,
    ),
  ],
  (2, 7) => [
    _ArtLayer(
      Path()
        ..moveTo(.35, 1.05)
        ..cubicTo(.16, .62, .51, .28, .83, .22)
        ..cubicTo(1.1, .16, 1.25, .45, 1.11, .7)
        ..lineTo(1.1, 1.05)
        ..close(),
      .114,
    ),
  ],
  (2, 8) => [
    _ArtLayer(
      Path()
        ..moveTo(.18, 1.06)
        ..cubicTo(.23, .47, .65, .21, 1.11, .29),
      .113,
      stroke: .17,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.47, 1.05)
        ..quadraticBezierTo(.71, .6, 1.11, .54),
      .064,
      stroke: .11,
    ),
  ],
  (2, 9) => [
    _ArtLayer(
      _blob(.68, 1.02, .39, .33, lobes: 5, amplitude: .11, phase: 1.3, skew: 0),
      .107,
    ),
    _ArtLayer(
      _blob(
        1.1,
        .66,
        .39,
        .43,
        lobes: 4,
        amplitude: .14,
        phase: 3.0,
        skew: -.12,
      ),
      .07,
    ),
  ],
  _ => const [],
};
List<_ArtLayer> _lessonLayers(int variant) => switch (variant) {
  1 => [
    _ArtLayer(
      Path()
        ..moveTo(.43, -.02)
        ..lineTo(.64, -.02)
        ..cubicTo(.61, .15, .71, .49, .77, .36)
        ..quadraticBezierTo(.92, .44, .92, .3)
        ..lineTo(.78, 1.02)
        ..lineTo(.61, 1.02)
        ..cubicTo(.55, .81, .62, .26, .43, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.68, -.02)
        ..lineTo(.95, -.02)
        ..cubicTo(.89, .18, .94, .67, .83, .82)
        ..quadraticBezierTo(.81, .95, .78, 1.02)
        ..lineTo(.68, 1.02)
        ..cubicTo(.78, .79, .76, .32, .68, -.02)
        ..close(),
      .064,
    ),
  ],
  2 => [
    _ArtLayer(
      Path()
        ..moveTo(.36, -.02)
        ..lineTo(.57, -.02)
        ..cubicTo(.62, .15, .64, .49, .7, .61)
        ..quadraticBezierTo(.8, .69, .8, .45)
        ..lineTo(.79, 1.02)
        ..lineTo(.56, 1.02)
        ..cubicTo(.52, .81, .48, .26, .36, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.61, -.02)
        ..lineTo(.85, -.02)
        ..cubicTo(.75, .18, .91, .67, .92, .55)
        ..quadraticBezierTo(.9, .95, .84, 1.02)
        ..lineTo(.67, 1.02)
        ..cubicTo(.7, .79, .78, .32, .61, -.02)
        ..close(),
      .064,
    ),
  ],
  3 => [
    _ArtLayer(
      Path()
        ..moveTo(.51, -.02)
        ..lineTo(.71, -.02)
        ..cubicTo(.65, .15, .65, .49, .77, .55)
        ..quadraticBezierTo(.88, .63, .88, .51)
        ..lineTo(.76, 1.02)
        ..lineTo(.63, 1.02)
        ..cubicTo(.56, .81, .57, .26, .51, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.75, -.02)
        ..lineTo(.96, -.02)
        ..cubicTo(.85, .18, .92, .67, .81, .84)
        ..quadraticBezierTo(.79, .95, .75, 1.02)
        ..lineTo(.65, 1.02)
        ..cubicTo(.8, .79, .8, .32, .75, -.02)
        ..close(),
      .064,
    ),
  ],
  4 => [
    _ArtLayer(
      Path()
        ..moveTo(.39, -.02)
        ..lineTo(.6, -.02)
        ..cubicTo(.55, .15, .82, .49, .84, .43)
        ..quadraticBezierTo(.93, .51, .93, .45)
        ..lineTo(.84, 1.02)
        ..lineTo(.64, 1.02)
        ..cubicTo(.44, .81, .68, .26, .39, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.7, -.02)
        ..lineTo(1.0, -.02)
        ..cubicTo(.95, .18, .84, .67, .78, .7)
        ..quadraticBezierTo(.76, .95, .68, 1.02)
        ..lineTo(.6, 1.02)
        ..cubicTo(.8, .79, .78, .32, .7, -.02)
        ..close(),
      .064,
    ),
  ],
  5 => [
    _ArtLayer(
      Path()
        ..moveTo(.49, -.02)
        ..lineTo(.68, -.02)
        ..cubicTo(.7, .15, .56, .49, .65, .66)
        ..quadraticBezierTo(.83, .74, .83, .7)
        ..lineTo(.81, 1.02)
        ..lineTo(.58, 1.02)
        ..cubicTo(.52, .81, .54, .26, .49, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.62, -.02)
        ..lineTo(.88, -.02)
        ..cubicTo(.86, .18, .98, .67, .92, .5)
        ..quadraticBezierTo(.9, .95, .91, 1.02)
        ..lineTo(.76, 1.02)
        ..cubicTo(.79, .79, .73, .32, .62, -.02)
        ..close(),
      .064,
    ),
  ],
  6 => [
    _ArtLayer(
      Path()
        ..moveTo(.31, -.02)
        ..lineTo(.5, -.02)
        ..cubicTo(.61, .15, .57, .49, .72, .48)
        ..quadraticBezierTo(.8, .56, .8, .31)
        ..lineTo(.64, 1.02)
        ..lineTo(.46, 1.02)
        ..cubicTo(.4, .81, .43, .26, .31, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.6, -.02)
        ..lineTo(.86, -.02)
        ..cubicTo(.76, .18, .84, .67, .72, .78)
        ..quadraticBezierTo(.7, .95, .82, 1.02)
        ..lineTo(.65, 1.02)
        ..cubicTo(.7, .79, .72, .32, .6, -.02)
        ..close(),
      .064,
    ),
  ],
  7 => [
    _ArtLayer(
      Path()
        ..moveTo(.54, -.02)
        ..lineTo(.73, -.02)
        ..cubicTo(.64, .15, .9, .49, .95, .4)
        ..quadraticBezierTo(1.0, .48, 1.0, .3)
        ..lineTo(.91, 1.02)
        ..lineTo(.71, 1.02)
        ..cubicTo(.63, .81, .75, .26, .54, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.76, -.02)
        ..lineTo(1.0, -.02)
        ..cubicTo(.88, .18, .94, .67, .88, .72)
        ..quadraticBezierTo(.86, .95, .81, 1.02)
        ..lineTo(.72, 1.02)
        ..cubicTo(.77, .79, .82, .32, .76, -.02)
        ..close(),
      .064,
    ),
  ],
  8 => [
    _ArtLayer(
      Path()
        ..moveTo(.45, -.02)
        ..lineTo(.64, -.02)
        ..cubicTo(.73, .15, .67, .49, .7, .51)
        ..quadraticBezierTo(.91, .59, .91, .48)
        ..lineTo(.84, 1.02)
        ..lineTo(.6, 1.02)
        ..cubicTo(.48, .81, .55, .26, .45, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.69, -.02)
        ..lineTo(.94, -.02)
        ..cubicTo(.89, .18, .79, .67, .81, .85)
        ..quadraticBezierTo(.79, .95, .66, 1.02)
        ..lineTo(.62, 1.02)
        ..cubicTo(.83, .79, .71, .32, .69, -.02)
        ..close(),
      .064,
    ),
  ],
  9 => [
    _ArtLayer(
      Path()
        ..moveTo(.34, -.02)
        ..lineTo(.55, -.02)
        ..cubicTo(.64, .15, .58, .49, .81, .59)
        ..quadraticBezierTo(.9, .67, .9, .35)
        ..lineTo(.87, 1.02)
        ..lineTo(.66, 1.02)
        ..cubicTo(.45, .81, .49, .26, .34, -.02)
        ..close(),
      .115,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.67, -.02)
        ..lineTo(.91, -.02)
        ..cubicTo(.83, .18, .95, .67, .86, .73)
        ..quadraticBezierTo(.84, .95, .78, 1.02)
        ..lineTo(.64, 1.02)
        ..cubicTo(.82, .79, .74, .32, .67, -.02)
        ..close(),
      .064,
    ),
  ],
  _ => const [],
};
List<_ArtLayer> _emptyLayers(int variant) => switch (variant) {
  1 => [
    _ArtLayer(
      _blob(
        .91,
        .04,
        .44,
        .58,
        lobes: 4,
        amplitude: .17,
        phase: 1.3,
        skew: .14,
      ),
      .078,
    ),
  ],
  2 => [
    _ArtLayer(
      Path()
        ..moveTo(.53, -.05)
        ..cubicTo(.77, -.07, .91, .13, .87, .35)
        ..cubicTo(.81, .58, 1.0, .55, 1.09, .46)
        ..lineTo(1.09, -.05)
        ..close(),
      .075,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.82, .54)
        ..cubicTo(.72, .35, .88, .26, 1.04, .2)
        ..lineTo(1.06, .64)
        ..close(),
      .045,
    ),
  ],
  3 => [
    _ArtLayer(
      _blob(.89, -.02, .36, .53, lobes: 3, amplitude: 0, phase: 0, skew: 0),
      .075,
    ),
    _ArtLayer(
      _blob(1.05, .41, .23, .3, lobes: 3, amplitude: 0, phase: 0, skew: 0),
      .045,
    ),
  ],
  4 => [
    _ArtLayer(
      _blob(.9, .03, .47, .51, lobes: 3, amplitude: .18, phase: .4, skew: -.14),
      .078,
    ),
  ],
  5 => [
    _ArtLayer(
      _blob(
        .94,
        .12,
        .43,
        .62,
        lobes: 4,
        amplitude: .18,
        phase: 2.2,
        skew: -.12,
      ),
      .077,
    ),
  ],
  6 => [
    _ArtLayer(
      Path()
        ..moveTo(.53, -.05)
        ..cubicTo(.69, .2, .65, .41, .87, .42)
        ..cubicTo(1.05, .43, 1.07, .58, 1.12, .67)
        ..lineTo(1.12, -.05)
        ..close(),
      .076,
    ),
  ],
  7 => [
    _ArtLayer(
      Path()
        ..moveTo(.72, -.05)
        ..cubicTo(.55, .22, .65, .58, .91, .58)
        ..cubicTo(1.24, .58, 1.17, .06, 1.04, -.05)
        ..close(),
      .077,
    ),
  ],
  8 => [
    _ArtLayer(
      Path()
        ..moveTo(.62, -.04)
        ..cubicTo(.52, .24, .76, .55, 1.01, .46)
        ..cubicTo(1.2, .4, 1.26, .17, 1.18, -.04),
      .08,
      stroke: .13,
    ),
    _ArtLayer(
      Path()
        ..moveTo(.78, -.04)
        ..cubicTo(.73, .18, .89, .35, 1.08, .27),
      .044,
      stroke: .09,
    ),
  ],
  9 => [
    _ArtLayer(
      _blob(.78, -.02, .27, .38, lobes: 4, amplitude: .12, phase: 1.3, skew: 0),
      .079,
    ),
    _ArtLayer(
      _blob(1.01, .35, .24, .33, lobes: 5, amplitude: .11, phase: 2.8, skew: 0),
      .05,
    ),
  ],
  _ => const [],
};
