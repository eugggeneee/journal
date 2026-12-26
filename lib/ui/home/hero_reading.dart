import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/foundation/journal_theme.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/tab_switcher.dart';
import '../kit/components/shapes.dart';

/// The focal point between a phase heading and the metrics strip. Only verified
/// quantities use the Journal numeral; a missing timetable gets an illustration.
class HomeHeroReading extends StatelessWidget {
  const HomeHeroReading({
    super.key,
    required this.tone,
    required this.caption,
    this.value,
    this.detail,
    this.motif = HomeHeroMotif.planner,
  });
  final Tone tone;
  final String caption;
  final String? value, detail;
  final HomeHeroMotif motif;

  @override
  Widget build(BuildContext context) {
    final figure = value == null
        ? ExcludeSemantics(
            child: CustomPaint(
              size: const Size(114, 94),
              painter: _PaperEmblem(tone, motif),
            ),
          )
        : Text(
            value!,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: 'JournalTimerDigits',
              fontSize: 106,
              height: 1,
              letterSpacing: -2,
              color: tone.fg,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          );
    final plainCaption = Text(
      caption,
      style: context.tt.titleMedium?.copyWith(
        color: tone.fg,
        height: 1.24,
        fontWeight: JournalType.emphasis,
      ),
    );
    final annotation = detail == null
        ? plainCaption
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: tone.fg,
                  borderRadius: const BorderRadiusDirectional.only(
                    topStart: Radius.circular(14),
                    topEnd: Radius.circular(14),
                    bottomStart: Radius.circular(5),
                    bottomEnd: Radius.circular(14),
                  ),
                ),
                child: Padding(
                  padding: const JournalInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  child: Text(
                    caption,
                    style: context.tt.labelMedium?.copyWith(
                      color: tone.bg,
                      fontWeight: JournalType.emphasis,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: JournalLayout.space1),
              Text(
                detail!,
                style: context.tt.labelLarge?.copyWith(color: tone.fg),
              ),
            ],
          );
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        // On narrow phones the explanation gets its own line at large type.
        if (box.maxWidth < scaler.scale(218)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: box.maxWidth,
                  maxHeight: 76,
                ),
                child: FittedBox(fit: BoxFit.scaleDown, child: figure),
              ),
              const SizedBox(height: JournalLayout.space2),
              annotation,
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Flexible(
              flex: detail != null
                  ? 8
                  : value != null && value!.contains(':')
                  ? 6
                  : 4,
              fit: FlexFit.loose,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: figure,
              ),
            ),
            const SizedBox(width: JournalLayout.space3),
            Expanded(flex: 5, child: annotation),
          ],
        );
      },
    );
  }
}

enum HomeHeroMotif { planner, sun, horizon, disconnected }

/// A single cut-paper leaf, drawn in the same foreground and offset edge as
/// the timer numerals. Its grid, horizon or interrupted stroke signals the
/// state without a second panel, an invented number or weather information.
class _PaperEmblem extends CustomPainter {
  const _PaperEmblem(this.tone, this.motif);
  final Tone tone;
  final HomeHeroMotif motif;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 114, size.height / 94);
    final body = RRect.fromRectAndRadius(
      const Rect.fromLTWH(13, 11, 80, 65),
      const Radius.circular(15),
    );
    final front = Paint()..color = tone.fg;
    final shadow = Paint()
      ..color = Color.alphaBlend(tone.fg.withValues(alpha: .28), tone.bg);
    final ink = Paint()..color = tone.bg;
    final pen = Paint()
      ..color = tone.bg
      ..strokeWidth = 3.2
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    canvas.translate(55, 45);
    canvas.rotate(-.11);
    canvas.translate(-55, -45);
    canvas.drawRRect(body.shift(const Offset(6, 8)), shadow);
    canvas.drawRRect(body, front);
    canvas.drawLine(const Offset(14, 30), const Offset(92, 30), pen);
    for (final x in [32.0, 72.0]) {
      canvas.drawCircle(Offset(x, 20.5), 3.8, ink);
      canvas.drawLine(Offset(x, 10), Offset(x, 20.5), pen);
    }
    switch (motif) {
      case HomeHeroMotif.sun:
        // A whole sun on the same calendar leaf as the inferred day's sunrise.
        // Rotate the ray, not the emblem, to preserve its folded-paper edge.
        canvas.save();
        canvas.translate(53, 53);
        canvas.drawCircle(Offset.zero, 8.5, ink);
        for (var ray = 0; ray < 8; ray++) {
          canvas.drawLine(const Offset(0, -13), const Offset(0, -17), pen);
          canvas.rotate(math.pi / 4);
        }
        canvas.restore();
      case HomeHeroMotif.horizon:
        canvas.drawArc(
          const Rect.fromLTWH(40, 43, 26, 26),
          math.pi,
          math.pi,
          false,
          pen,
        );
        canvas.drawLine(const Offset(30, 56), const Offset(77, 56), pen);
        canvas.drawLine(const Offset(43, 62), const Offset(64, 62), pen);
        canvas.drawLine(const Offset(53, 35), const Offset(53, 38), pen);
        canvas.drawLine(const Offset(35, 40), const Offset(38, 43), pen);
        canvas.drawLine(const Offset(69, 43), const Offset(72, 40), pen);
      case HomeHeroMotif.planner:
        for (final x in [35.0, 53.0, 71.0]) {
          canvas.drawCircle(Offset(x, 46), 4.1, ink);
        }
        canvas.drawLine(const Offset(35, 58), const Offset(53, 58), pen);
      case HomeHeroMotif.disconnected:
        canvas.drawLine(const Offset(28, 57), const Offset(42, 57), pen);
        canvas.drawLine(const Offset(63, 45), const Offset(77, 45), pen);
        canvas.drawLine(const Offset(56, 38), const Offset(47, 63), pen);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PaperEmblem old) =>
      old.motif != motif || old.tone.fg != tone.fg || old.tone.bg != tone.bg;
}

/// Same optical footprint across phases; silhouette changes, layout does not.
class HomePhaseBadge extends StatelessWidget {
  const HomePhaseBadge({
    super.key,
    required this.tone,
    required this.shape,
    required this.child,
  });
  final Tone tone;
  final JournalShape shape;
  final Widget child;
  @override
  Widget build(BuildContext context) =>
      HomeMorphMark(extent: 48, fill: tone.fg, shape: shape, child: child);
}

/// A single material silhouette for the focal lesson badge and schedule
/// availability. Icon, semantics and tap geometry never stretch or duplicate.
class HomeMorphMark extends StatefulWidget {
  const HomeMorphMark({
    super.key,
    required this.extent,
    required this.fill,
    required this.shape,
    required this.child,
  });
  final double extent;
  final Color fill;
  final JournalShape shape;
  final Widget child;

  @override
  State<HomeMorphMark> createState() => _HomeMorphMarkState();
}

class _HomeMorphMarkState extends State<HomeMorphMark> {
  late Map<int, JournalShape> _stops = {0: widget.shape};
  double _position = 0;
  int _target = 0;

  @override
  void didUpdateWidget(HomeMorphMark oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.shape == oldWidget.shape) return;
    final lo = _position.floor(), hi = _position.ceil();
    final live = {lo: _stops[lo]!, hi: _stops[hi]!};
    // Два конца текущего нативного морфа остаются на месте при реверсе.
    // Для третьей формы проходим через ближайший конец; не подменяем
    // незаконченный контур новым полигоном. Все устаревшие точки забываем.
    final previous = _target;
    final existing = live.entries
        .where((e) => e.value == widget.shape)
        .firstOrNull;
    if (existing != null) {
      _target = existing.key;
    } else {
      final anchor = _position.round();
      final step = lo == hi
          ? (previous < anchor ? -1 : 1)
          : (anchor == lo ? -1 : 1);
      _target = anchor + step;
      live[_target] = widget.shape;
    }
    _stops = live;
  }

  ShapeBorder _interpolate(double coordinate) {
    final lo = coordinate.floor(), hi = coordinate.ceil();
    if (lo == hi) return expressiveShape(_stops[lo]!);
    ShapeBorder polygon(JournalShape shape) => shape == JournalShape.pill
        ? MaterialShapeBorder(shape: MaterialShapes.circle)
        : expressiveShape(shape);
    final p = coordinate - lo;
    // Нулевая скорость контура на общем конце: разные пары полигонов
    // могут иметь разные соответствия кривых, но стык остаётся гладким.
    final blend = p * p * (3 - 2 * p);
    return ShapeBorder.lerp(polygon(_stops[lo]!), polygon(_stops[hi]!), blend)!;
  }

  @override
  Widget build(BuildContext context) => MotionValue(
    target: _target.toDouble(),
    speed: MotionSpeed.standard,
    bounds: (
      _stops.keys.reduce(math.min).toDouble(),
      _stops.keys.reduce(math.max).toDouble(),
    ),
    enabled:
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true),
    child: widget.child,
    builder: (_, value, child) {
      _position = value;
      return Container(
        width: widget.extent,
        height: widget.extent,
        alignment: Alignment.center,
        decoration: ShapeDecoration(
          shape: _interpolate(value),
          color: widget.fill,
        ),
        child: child,
      );
    },
  );
}
