import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../foundation/journal_artwork.dart';
import 'overview.dart';
import 'shapes.dart';

/// The illustration is a decorative, non-interactive layer in exactly the
/// original hero's square. The grade value, charts, controls and gauge rings
/// are never painted by this component. Main and subject use the same family.
enum RecordMotifFamily {
  grades('grades.hero', 224, .075),
  absence('absence.hero', 230, .065);

  const RecordMotifFamily(this.selector, this.extent, this.opacity);
  final String selector;
  final double extent, opacity;
}

class RecordMotif extends StatelessWidget {
  const RecordMotif({super.key, required this.family, required this.ink});

  final RecordMotifFamily family;
  final Color ink;
  int get variant => JournalArtwork.variant(family.selector);

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: family.extent,
    child: ExcludeSemantics(
      child: IgnorePointer(
        child: variant == 0
            // Original 01: preserve the exact resting shape, palette mix,
            // and existing presence morph when records first appear/undo.
            ? DecoratedBox(
                decoration: ShapeDecoration(
                  color: ink.withValues(alpha: family.opacity),
                  shape: RecordPresence.shapeOf(
                    context,
                    expressiveShape(JournalShape.softCookie),
                  ),
                ),
              )
            : RepaintBoundary(
                child: CustomPaint(
                  painter: _RecordMotifPainter(
                    family,
                    variant,
                    ink,
                    Directionality.of(context),
                  ),
                ),
              ),
      ),
    ),
  );
}

typedef _InkLayer = (Path, double);

/// Preview vectors are normalized to the original 224/230dp frame. Later
/// faces replace earlier faces, instead of accumulating opacity at overlaps.
/// Compile non-overlapping filled paths once so no saveLayer, bitmap, or
/// per-frame path Boolean operation is required.
class _RecordMotifPainter extends CustomPainter {
  const _RecordMotifPainter(
    this.family,
    this.variant,
    this.ink,
    this.direction,
  );
  final RecordMotifFamily family;
  final int variant;
  final Color ink;

  final TextDirection direction;

  static final _compiled = <(RecordMotifFamily, int), List<_InkLayer>>{};

  List<_InkLayer> get layers => _compiled.putIfAbsent((family, variant), () {
    final faces = (family == RecordMotifFamily.grades
        ? _grades
        : _absence)[variant - 1];
    final out = <_InkLayer>[];
    for (var i = 0; i < faces.length; i++) {
      final face = faces[i];
      if (face.$2 <= 0) continue;
      var path = face.$1;
      for (final over in faces.skip(i + 1)) {
        path = Path.combine(PathOperation.difference, path, over.$1);
      }
      out.add((path, face.$2));
    }
    return out;
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    canvas.clipRect(Offset.zero & size);
    if (direction == TextDirection.rtl) {
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    canvas.scale(size.width, size.height);
    final brush = Paint()..isAntiAlias = true;
    for (final (path, opacity) in layers) {
      brush.color = ink.withValues(alpha: family.opacity * opacity);
      canvas.drawPath(path, brush);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_RecordMotifPainter old) =>
      old.family != family ||
      old.variant != variant ||
      old.ink != ink ||
      old.direction != direction;

  static Path _ellipse(double x, double y, double rx, double ry) => Path()
    ..addOval(
      Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
    );
  static Path _rounded(double l, double t, double r, double b, double radius) =>
      Path()..addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)));
  static Path _blob(
    double x,
    double y,
    double rx,
    double ry,
    int lobes,
    double amp,
    double rotate,
  ) {
    final path = Path();
    for (var i = 0; i < 400; i++) {
      final t = 2 * math.pi * i / 400;
      final q = 1 + amp * math.cos(lobes * t + rotate);
      final px = x + rx * q * math.cos(t), py = y + ry * q * math.sin(t);
      if (i == 0) {
        path.moveTo(px, py);
      } else {
        path.lineTo(px, py);
      }
    }
    return path..close();
  }

  // 02–10, corresponding to approved vector concepts. 01 is the original.
  static final List<List<_InkLayer>> _grades = [
    [
      (
        Path()
          ..moveTo(.08, .02)
          ..cubicTo(.55, .05, .39, .55, .78, .89)
          ..cubicTo(.98, 1.08, 1.15, .85, 1.21, .67)
          ..lineTo(1.18, -.03)
          ..close(),
        .62,
      ),
      (
        Path()
          ..moveTo(.45, -.03)
          ..cubicTo(.92, .1, .61, .48, .93, .64)
          ..cubicTo(1.2, .8, 1.07, 1.02, .88, .96)
          ..cubicTo(.51, .91, .61, .42, .45, -.03)
          ..close(),
        1,
      ),
    ],
    [
      (_ellipse(.59, .43, .32, .49), .6),
      (_ellipse(.77, .61, .43, .29), 1),
      (_ellipse(.77, .2, .43, .24), .84),
    ],
    [
      (_rounded(.1, .1, 1.11, .47, .23), .55),
      (_rounded(.36, .31, 1.12, .73, .27), .87),
      (_rounded(.61, .59, 1.2, .96, .2), 1),
    ],
    [
      (
        Path()
          ..moveTo(.06, -.02)
          ..cubicTo(.06, .41, .56, .23, .54, .57)
          ..cubicTo(.53, .81, .82, 1.03, 1.12, .71)
          ..lineTo(1.18, -.02)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(.18, -.02)
          ..cubicTo(.18, .28, .78, .19, .72, .49)
          ..cubicTo(.66, .8, 1.06, .78, 1.16, .65)
          ..lineTo(1.18, -.02)
          ..close(),
        .4,
      ),
    ],
    [
      (_blob(.76, .43, .53, .44, 4, .23, math.pi), 1),
      (
        Path()
          ..moveTo(.74, -.05)
          ..cubicTo(.78, .33, .99, .48, 1.18, .54)
          ..cubicTo(.88, .59, .8, .8, .75, 1.08)
          ..cubicTo(.68, .75, .72, .6, .44, .49)
          ..cubicTo(.7, .39, .65, .22, .74, -.05)
          ..close(),
        .52,
      ),
    ],
    [
      (_blob(.7, .45, .51, .51, 4, .3, math.pi / 2), 1),
      (_blob(.93, .4, .36, .33, 4, .25, .6), .54),
    ],
    [
      (
        Path()
          ..moveTo(.15, -.02)
          ..cubicTo(.42, .11, .22, .38, .54, .5)
          ..cubicTo(.76, .6, .45, .87, .98, .94)
          ..lineTo(1.16, .8)
          ..cubicTo(.62, .67, .91, .34, .65, .24)
          ..cubicTo(.45, .13, .62, .08, .61, -.02)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(.54, -.01)
          ..cubicTo(.76, .1, .72, .25, .95, .37)
          ..cubicTo(1.17, .49, .98, .59, 1.22, .72)
          ..lineTo(1.24, -.02)
          ..close(),
        .52,
      ),
    ],
    [
      (
        Path()
          ..moveTo(.19, .1)
          ..cubicTo(.61, .18, .39, .7, .35, .76)
          ..cubicTo(.07, .91, .18, .33, .19, .1)
          ..close(),
        .68,
      ),
      (
        Path()
          ..moveTo(.64, -.02)
          ..cubicTo(.97, .24, .89, .81, .57, .94)
          ..cubicTo(.39, .89, .49, .41, .64, -.02)
          ..close(),
        1,
      ),
      (_ellipse(.98, .4, .26, .42), .55),
    ],
    [
      (_blob(.76, .45, .5, .5, 9, .095, .35), 1),
      (_blob(.82, .43, .35, .36, 9, .095, .35), .48),
    ],
  ];
  static final List<List<_InkLayer>> _absence = [
    [
      (
        Path()
          ..moveTo(.02, .07)
          ..cubicTo(.38, .29, .74, .27, .84, .5)
          ..cubicTo(.97, .82, .53, .78, .45, .57)
          ..cubicTo(.35, .45, .74, .43, 1.09, .75)
          ..cubicTo(1.2, .92, .96, 1.05, .69, 1.02)
          ..cubicTo(.32, .83, .25, .51, .04, .37)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(.24, .02)
          ..cubicTo(.53, .12, .85, .2, 1.17, .08)
          ..lineTo(1.17, .52)
          ..cubicTo(.76, .22, .53, .32, .24, .02)
          ..close(),
        .52,
      ),
    ],
    [
      (
        Path()
          ..moveTo(.06, -.02)
          ..cubicTo(.25, .36, .64, .1, .88, .39)
          ..cubicTo(1.06, .53, 1.08, .72, 1.2, .83)
          ..lineTo(1.2, -.02)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(.03, -.02)
          ..cubicTo(.04, .46, .48, .41, .64, .66)
          ..cubicTo(.7, .77, .95, .96, 1.18, .83)
          ..lineTo(1.2, -.02)
          ..close(),
        .71,
      ),
      (
        Path()
          ..moveTo(.18, -.02)
          ..cubicTo(.37, .16, .6, .17, .84, .1)
          ..cubicTo(.99, .1, 1.06, .24, 1.2, .35)
          ..lineTo(1.22, -.02)
          ..close(),
        .4,
      ),
    ],
    [
      (
        Path()
          ..moveTo(.32, .02)
          ..cubicTo(.81, -.03, 1.03, .22, .88, .55)
          ..cubicTo(.71, .91, .3, .87, .2, .6)
          ..cubicTo(.11, .33, .28, .11, .32, .02)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(.71, .22)
          ..cubicTo(1, .04, 1.18, .36, 1.13, .56)
          ..cubicTo(1.07, .75, .84, .75, .71, .62)
          ..cubicTo(.58, .47, .59, .39, .71, .22)
          ..close(),
        .56,
      ),
    ],
    [
      (_ellipse(.81, .37, .57, .56), 1),
      (_ellipse(.57, .24, .48, .42), 0),
      (_ellipse(.95, .53, .26, .43), .44),
    ],
    [
      (_blob(.72, .4, .52, .45, 6, .12, .6), 1),
      (_ellipse(.9, .17, .27, .26), .49),
    ],
    [
      (
        Path()
          ..moveTo(.05, .13)
          ..cubicTo(.48, .03, .79, .24, .89, .47)
          ..cubicTo(.99, .69, .78, .8, .55, .63)
          ..cubicTo(.3, .46, .48, .32, .83, .4)
          ..cubicTo(1.04, .47, 1.2, .77, 1.2, .94)
          ..lineTo(1.2, .43)
          ..cubicTo(.95, .15, .3, -.1, .05, .13)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(.17, .02)
          ..cubicTo(.25, .31, .49, .51, .67, .61)
          ..cubicTo(.81, .72, .91, .97, 1.19, 1.02)
          ..lineTo(1.2, .79)
          ..cubicTo(.97, .77, .86, .47, .59, .32)
          ..cubicTo(.42, .23, .34, .08, .33, .02)
          ..close(),
        .6,
      ),
    ],
    [
      (_blob(.63, .39, .45, .46, 4, .2, math.pi), 1),
      (_blob(.95, .66, .28, .29, 4, .19, math.pi), .64),
    ],
    [
      (_blob(.48, .22, .29, .29, 6, .065, 0), .6),
      (_blob(.73, .43, .32, .34, 6, .065, 0), 1),
      (_blob(1, .62, .31, .32, 6, .065, 0), .68),
    ],
    [
      (
        Path()
          ..moveTo(.77, .14)
          ..cubicTo(.44, .1, .15, .43, .17, .58)
          ..cubicTo(.28, .73, .73, .55, .95, .17)
          ..lineTo(1.16, -.02)
          ..close(),
        .65,
      ),
      (
        Path()
          ..moveTo(.85, .14)
          ..cubicTo(.43, .34, .45, .78, .66, .84)
          ..cubicTo(.85, .86, 1.14, .42, 1.2, .14)
          ..close(),
        1,
      ),
      (
        Path()
          ..moveTo(1.06, .22)
          ..cubicTo(.85, .52, .88, .92, 1.15, .93)
          ..lineTo(1.21, .11)
          ..close(),
        .5,
      ),
    ],
  ];
}
