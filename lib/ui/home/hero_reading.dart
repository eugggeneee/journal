import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/foundation/journal_theme.dart';
import '../kit/animation/motion.dart';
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
class HomePhaseBadge extends StatefulWidget {
  const HomePhaseBadge({
    super.key,
    required this.tone,
    required this.shape,
    required this.child,
    this.size = 48,
  });
  final Tone tone;
  final JournalShape shape;
  final Widget child;
  final double size;
  @override
  State<HomePhaseBadge> createState() => _HomePhaseBadgeState();
}

class _HomePhaseBadgeState extends State<HomePhaseBadge> {
  late JournalShape _from = widget.shape;
  late JournalShape _to = widget.shape;
  bool _moving = false;
  bool get _animate =>
      !context.reduceMotion &&
      TabWorkMode.activeOf(context) &&
      TickerMode.valuesOf(context).enabled &&
      (ModalRoute.isCurrentOf(context) ?? true);
  void _snap() {
    _from = _to = widget.shape;
    _moving = false;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_animate) _snap();
  }

  @override
  void didUpdateWidget(HomePhaseBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_animate) {
      _snap();
    } else if (widget.shape != _to) {
      // A third silhouette waits for the current Material morph rather than snapping halfway.
      if (!_moving || widget.shape == _from) {
        _from = _to;
        _to = widget.shape;
        _moving = true;
      }
    }
  }

  void _landed() {
    if (!_moving || !mounted) return;
    setState(() {
      _from = _to;
      _moving = false;
      if (_animate && widget.shape != _to) {
        _to = widget.shape;
        _moving = true;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final decoration = ShapeDecoration(
      shape: expressiveShape(_to),
      color: widget.tone.fg,
    );
    return SizedBox.square(
      dimension: widget.size,
      child: _animate
          ? AnimatedContainer(
              alignment: Alignment.center,
              duration: Motion.medium,
              curve: Motion.effects,
              onEnd: _landed,
              decoration: decoration,
              child: widget.child,
            )
          : Container(
              alignment: Alignment.center,
              decoration: decoration,
              child: widget.child,
            ),
    );
  }
}
