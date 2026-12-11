import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'tour_steps.dart';

/// Рисует движение пальца, но никогда не отправляет указатели под тур.
void paintTourCue(
  Canvas canvas,
  Rect target,
  TourCue cue,
  double phase,
  Color dot,
  Color border,
) {
  if (cue == TourCue.none) return;
  final cx = target.center.dx;
  final cy = target.center.dy;
  final travel = math.min(target.width * .23, 56.0);
  final pullTravel = math.min(math.max(target.height * .7, 20), 48.0);
  final (a, b) = switch (cue) {
    TourCue.swipeH => (Offset(cx - travel, cy), Offset(cx + travel, cy)),
    TourCue.swipeL => (Offset(cx + travel, cy), Offset(cx - travel, cy)),
    TourCue.pull => (Offset(cx, cy - pullTravel), Offset(cx, cy)),
    _ => (target.center, target.center),
  };
  final t = Curves.easeInOut.transform(phase.clamp(0.0, 1.0));
  final fill = Paint()..color = dot;
  final ring = Paint()
    ..color = border
    ..style = PaintingStyle.stroke
    ..strokeWidth = 2;
  final point = Offset.lerp(a, b, t)!;
  if (a != b) {
    for (var i = 1; i <= 4; i++) {
      final trail = Offset.lerp(a, b, (t - .13 * i).clamp(0.0, 1.0))!;
      if ((point - trail).distance < 7) continue;
      canvas.drawCircle(
        trail,
        8 - i.toDouble(),
        Paint()..color = dot.withValues(alpha: .36 - i * .055),
      );
    }
  } else if (cue == TourCue.tap) {
    canvas.drawCircle(
      point,
      12 + 16 * phase,
      Paint()
        ..color = dot.withValues(alpha: .75 * (1 - phase))
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke,
    );
  } else {
    canvas.drawArc(
      Rect.fromCircle(center: point, radius: 17),
      -math.pi / 2,
      2 * math.pi * phase,
      false,
      Paint()
        ..color = dot
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke,
    );
  }
  canvas.drawCircle(point, 11, fill);
  canvas.drawCircle(point, 11, ring);
}
