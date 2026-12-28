import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import 'home_fold.dart';

/// The same cut-paper edge as the clock, but with symbols instead of numbers
/// when no actual timed quantity exists. Each symbol has a separate meaning.
enum HomeHeroEmblemKind {
  loading,
  waiting,
  group,
  chooseGroup,
  offline,
  error,
  archive,
  confirmedRest,
  possibleRest,
  finished,
  noBells,
  planner,
}

/// A single illustration on the hero surface. The text alongside it supplies
/// the meaning; neither the artwork nor its smaller folded tab is interactive.
class HomeHeroEmblem extends StatelessWidget {
  const HomeHeroEmblem({
    super.key,
    required this.kind,
    required this.tone,
    this.extent = 148,
  });

  final HomeHeroEmblemKind kind;
  final Tone tone;
  final double extent;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: IgnorePointer(
      child: CustomPaint(
        size: Size(extent, extent * 340 / 356),
        painter: _PaperEmblemPainter(
          kind,
          tone,
          MediaQuery.highContrastOf(context),
        ),
      ),
    ),
  );
}

/// One shared reading lane for all non-countdown outcomes. At normal phone
/// widths its text begins at the same optical column as the clock annotation.
/// A real action or truth-bearing status sits directly under the copy.
class HomeHeroStatusReading extends StatelessWidget {
  const HomeHeroStatusReading({
    super.key,
    required this.tone,
    required this.kind,
    required this.caption,
    this.statusLabel,
    this.action,
    this.compactCaption,
    this.expansion = 1,
  });

  final Tone tone;
  final HomeHeroEmblemKind kind;
  final String caption;
  final String? statusLabel, compactCaption;
  final Widget? action;
  final double expansion;

  @override
  Widget build(BuildContext context) {
    final textStyle = context.tt.titleMedium?.copyWith(
      color: tone.fg,
      height: 1.24,
      fontWeight: JournalType.emphasis,
    );
    final open = expansion.clamp(0.0, 1.0).toDouble();
    final expandedCopy = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (caption.isNotEmpty) Text(caption, style: textStyle),
        if (statusLabel case final String label when label.isNotEmpty) ...[
          if (caption.isNotEmpty) const SizedBox(height: JournalLayout.space2),
          DecoratedBox(
            decoration: BoxDecoration(
              color: Color.alphaBlend(tone.fg.withValues(alpha: .13), tone.bg),
              borderRadius: const BorderRadiusDirectional.only(
                topStart: Radius.circular(14),
                topEnd: Radius.circular(14),
                bottomStart: Radius.circular(7),
                bottomEnd: Radius.circular(14),
              ),
            ),
            child: Padding(
              padding: const JournalInsets.symmetric(
                horizontal: JournalLayout.space2,
                vertical: 6,
              ),
              child: Text(
                label,
                style: context.tt.labelLarge?.copyWith(
                  color: tone.fg,
                  fontWeight: JournalType.emphasis,
                ),
              ),
            ),
          ),
        ],
      ],
    );
    final brief = compactCaption ?? caption;
    final sameCopy = brief == caption && statusLabel == null;
    // The fold owns one coordinate. Only the illustrative lane and secondary
    // text collapse; the real action remains in the same accessible subtree
    // and is usable even during a reversal or in the fully folded state.
    final annotation = Column(
      key: const ValueKey('home-status-annotation'),
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (sameCopy)
          expandedCopy
        else if (open > 0)
          HomeFoldReveal(amount: open, child: expandedCopy),
        if (!sameCopy && open < 1 && brief.isNotEmpty)
          HomeFoldReveal(
            amount: 1 - open,
            child: Text(brief, style: textStyle),
          ),
        if (action != null) ...[
          if (caption.isNotEmpty || statusLabel != null || brief.isNotEmpty)
            const SizedBox(height: JournalLayout.space2),
          action!,
        ],
      ],
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        // Keep words and the action at their requested text scale. On narrow
        // or large-type layouts the figure yields its lane, not the text.
        if (box.maxWidth < scaler.scale(318)) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (open > 0)
                HomeFoldReveal(
                  amount: open,
                  fit: true,
                  alignment: AlignmentDirectional.topStart,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      HomeHeroEmblem(
                        kind: kind,
                        tone: tone,
                        extent: math.min(
                          box.maxWidth,
                          scaler.scale(1) >= 1.5 ? 116.0 : 132.0,
                        ),
                      ),
                      const SizedBox(height: JournalLayout.space3),
                    ],
                  ),
                ),
              annotation,
            ],
          );
        }
        final lane = math.min(164.0, box.maxWidth * .46);
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            if (open > 0) ...[
              ClipRect(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  widthFactor: open,
                  child: SizedBox(
                    width: lane,
                    child: HomeFoldReveal(
                      amount: open,
                      fit: true,
                      alignment: AlignmentDirectional.topStart,
                      child: Center(
                        child: HomeHeroEmblem(
                          kind: kind,
                          tone: tone,
                          extent: math.min(148.0, lane),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              SizedBox(width: JournalLayout.space3 * open),
            ],
            Expanded(child: annotation),
          ],
        );
      },
    );
  }
}

/// Painted like the clock's deadline chip, but with a native Material button,
/// independent 48-dp hit target, keyboard focus and a label that can wrap.
class HomeHeroReadingAction extends StatelessWidget {
  const HomeHeroReadingAction({
    super.key,
    required this.tone,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final Tone tone;
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => FilledButton(
    onPressed: onPressed,
    style:
        FilledButton.styleFrom(
          foregroundColor: tone.bg,
          backgroundColor: tone.fg,
          minimumSize: const Size(48, 32),
          visualDensity: VisualDensity.standard,
          tapTargetSize: MaterialTapTargetSize.padded,
          textStyle: context.tt.labelLarge?.copyWith(
            fontWeight: JournalType.emphasis,
          ),
          padding: const JournalInsets.symmetric(
            horizontal: JournalLayout.space2,
            vertical: 6,
          ),
        ).copyWith(
          // Preserve the native press morph and application motion duration while
          // matching the asymmetric deadline chip at rest.
          shape: WidgetStateProperty.resolveWith<OutlinedBorder>(
            (states) => states.contains(WidgetState.pressed)
                ? const RoundedRectangleBorder(
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: Radius.elliptical(8, 12),
                      bottomEnd: Radius.elliptical(8, 12),
                      topEnd: Radius.circular(20),
                      bottomStart: Radius.circular(20),
                    ),
                  )
                : const RoundedRectangleBorder(
                    borderRadius: BorderRadiusDirectional.only(
                      topStart: Radius.circular(14),
                      topEnd: Radius.circular(14),
                      bottomStart: Radius.circular(7),
                      bottomEnd: Radius.circular(14),
                    ),
                  ),
          ),
        ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: JournalLayout.space1),
        Flexible(child: Text(label)),
      ],
    ),
  );
}

enum _EmblemGlyph {
  people,
  search,
  plus,
  refresh,
  hourglass,
  clock,
  offline,
  error,
  archive,
  check,
  question,
}

class _PaperEmblemPainter extends CustomPainter {
  const _PaperEmblemPainter(this.kind, this.tone, this.highContrast);

  final HomeHeroEmblemKind kind;
  final Tone tone;
  final bool highContrast;

  Color get _face => tone.bg;
  Color get _ink => tone.fg;
  Color get _tab => highContrast
      ? _ink
      : Color.alphaBlend(_ink.withValues(alpha: .53), _face);

  Paint _fill(Color color) => Paint()
    ..color = color
    ..style = PaintingStyle.fill;

  Paint _stroke(Color color, double width) => Paint()
    ..color = color
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  void _line(Canvas canvas, List<Offset> points, Color color, double width) {
    final path = Path()..moveTo(points.first.dx, points.first.dy);
    for (final p in points.skip(1)) {
      path.lineTo(p.dx, p.dy);
    }
    canvas.drawPath(path, _stroke(color, width));
  }

  void _arc(
    Canvas canvas,
    Rect bounds,
    double start,
    double sweep,
    Color color,
    double width,
  ) => canvas.drawArc(bounds, start, sweep, false, _stroke(color, width));

  void _glyph(
    Canvas canvas,
    _EmblemGlyph glyph,
    Offset center,
    double extent,
    Color color,
  ) {
    canvas.save();
    canvas.translate(center.dx, center.dy);
    canvas.scale(extent / 64);
    void line(List<Offset> points, [double width = 5]) =>
        _line(canvas, points, color, width);
    void circle(Offset point, double radius, [bool outline = false]) =>
        canvas.drawCircle(
          point,
          radius,
          outline ? _stroke(color, 4.5) : _fill(color),
        );
    void arc(Rect bounds, double start, double sweep, [double width = 5]) =>
        _arc(canvas, bounds, start, sweep, color, width);

    switch (glyph) {
      case _EmblemGlyph.people:
        circle(const Offset(-17, -10), 6, true);
        circle(const Offset(17, -10), 6, true);
        circle(const Offset(0, -18), 8, true);
        arc(const Rect.fromLTRB(-18, -4, 18, 30), math.pi, math.pi);
        arc(const Rect.fromLTRB(-31, -1, -5, 23), math.pi, math.pi, 4);
        arc(const Rect.fromLTRB(5, -1, 31, 23), math.pi, math.pi, 4);
        line(const [Offset(-16, 16), Offset(16, 16)], 4);
      case _EmblemGlyph.search:
        circle(const Offset(-5, -5), 17, true);
        line(const [Offset(8, 8), Offset(26, 26)], 6);
      case _EmblemGlyph.plus:
        line(const [Offset(-18, 0), Offset(18, 0)], 6);
        line(const [Offset(0, -18), Offset(0, 18)], 6);
      case _EmblemGlyph.refresh:
        arc(const Rect.fromLTRB(-23, -23, 23, 23), -.12, math.pi * 1.68, 6);
        line(const [Offset(10, -24), Offset(25, -24), Offset(25, -9)], 6);
      case _EmblemGlyph.hourglass:
        line(const [Offset(-20, -25), Offset(20, -25)], 5);
        line(const [Offset(-20, 25), Offset(20, 25)], 5);
        line(const [
          Offset(-15, -23),
          Offset(-15, -12),
          Offset(0, 0),
          Offset(15, 12),
          Offset(15, 23),
        ]);
        line(const [
          Offset(15, -23),
          Offset(15, -12),
          Offset(0, 0),
          Offset(-15, 12),
          Offset(-15, 23),
        ]);
      case _EmblemGlyph.clock:
        circle(Offset.zero, 25, true);
        line(const [Offset(0, -14), Offset(0, 0), Offset(12, 7)]);
      case _EmblemGlyph.offline:
        for (final radius in [27.0, 18.0, 9.0]) {
          arc(
            Rect.fromCircle(center: const Offset(0, 11), radius: radius),
            -math.pi * .78,
            math.pi * .56,
          );
        }
        circle(const Offset(0, 11), 3.5);
        line(const [Offset(-26, -25), Offset(26, 23)], 6);
      case _EmblemGlyph.error:
        line(const [Offset(0, -23), Offset(0, 6)], 7);
        circle(const Offset(0, 19), 4.5);
      case _EmblemGlyph.archive:
        arc(const Rect.fromLTRB(-25, -25, 25, 25), -2.3, math.pi * 1.7);
        line(const [Offset(-28, -18), Offset(-28, -2), Offset(-13, -2)]);
        line(const [Offset(0, -13), Offset(0, 0), Offset(12, 7)]);
      case _EmblemGlyph.check:
        line(const [Offset(-16, 0), Offset(-4, 12), Offset(21, -16)], 6);
      case _EmblemGlyph.question:
        arc(const Rect.fromLTRB(-12, -24, 12, 0), math.pi, math.pi * 1.55, 6);
        line(const [Offset(1, -3), Offset(0, 3), Offset(0, 8)], 6);
        circle(const Offset(0, 21), 3.5);
    }
    canvas.restore();
  }

  Path _shape(JournalShape shape, Rect rect) =>
      expressiveShape(shape).getOuterPath(rect);

  void _foldedTab(
    Canvas canvas,
    Offset center,
    double extent,
    JournalShape shape,
    _EmblemGlyph glyph,
  ) {
    canvas.drawPath(
      _shape(
        shape,
        Rect.fromCenter(center: center, width: extent, height: extent),
      ),
      _fill(_tab),
    );
    _glyph(canvas, glyph, center, extent * .58, _face);
  }

  void _calendar(Canvas canvas) {
    // Paper shifted forward/down and turned as a single object, not a card
    // shadow. The face is filled by the hero's own color.
    const leaf = Rect.fromLTWH(37, 44, 223, 215);
    final paper = RRect.fromRectAndRadius(leaf, const Radius.circular(43));
    canvas.save();
    canvas.translate(8, 5);
    canvas.translate(170, 160);
    canvas.rotate(-8 * math.pi / 180);
    canvas.translate(-170, -160);
    canvas.drawRRect(paper.shift(const Offset(19, 17)), _fill(_ink));
    canvas.drawRRect(paper, _fill(_face));
    canvas.drawRRect(paper, _stroke(_ink, 4));
    canvas.save();
    canvas.clipRRect(paper, doAntiAlias: true);
    canvas.drawRect(const Rect.fromLTRB(37, 44, 260, 103), _fill(_ink));
    canvas.restore();
    for (final x in [89.0, 207.0]) {
      _line(canvas, [Offset(x, 29), Offset(x, 66)], _face, 10);
      canvas.drawCircle(Offset(x, 65), 8, _fill(_face));
    }
    for (final point in const [
      Offset(77, 133),
      Offset(112, 133),
      Offset(77, 168),
    ]) {
      canvas.drawCircle(point, 7, _fill(_ink));
    }
    final (glyph, tab, shape, size) = switch (kind) {
      HomeHeroEmblemKind.group => (
        _EmblemGlyph.people,
        _EmblemGlyph.search,
        JournalShape.clover,
        78.0,
      ),
      HomeHeroEmblemKind.chooseGroup => (
        _EmblemGlyph.people,
        _EmblemGlyph.plus,
        JournalShape.clover,
        78.0,
      ),
      HomeHeroEmblemKind.loading => (
        _EmblemGlyph.refresh,
        _EmblemGlyph.clock,
        JournalShape.softCookie,
        101.0,
      ),
      HomeHeroEmblemKind.waiting => (
        _EmblemGlyph.hourglass,
        _EmblemGlyph.clock,
        JournalShape.softCookie,
        101.0,
      ),
      HomeHeroEmblemKind.offline => (
        _EmblemGlyph.offline,
        _EmblemGlyph.error,
        JournalShape.clover,
        108.0,
      ),
      HomeHeroEmblemKind.error => (
        _EmblemGlyph.error,
        _EmblemGlyph.refresh,
        JournalShape.softCookie,
        104.0,
      ),
      HomeHeroEmblemKind.archive => (
        _EmblemGlyph.archive,
        _EmblemGlyph.clock,
        JournalShape.clover,
        104.0,
      ),
      HomeHeroEmblemKind.noBells => (
        _EmblemGlyph.clock,
        _EmblemGlyph.error,
        JournalShape.clover,
        108.0,
      ),
      _ => (_EmblemGlyph.clock, _EmblemGlyph.check, JournalShape.clover, 100.0),
    };
    if (kind == HomeHeroEmblemKind.planner) {
      for (final point in const [
        Offset(147, 133),
        Offset(112, 168),
        Offset(147, 168),
        Offset(77, 203),
        Offset(112, 203),
        Offset(147, 203),
      ]) {
        canvas.drawCircle(point, 7, _fill(_ink));
      }
    } else {
      _glyph(canvas, glyph, const Offset(158, 177), size, _ink);
      _foldedTab(canvas, const Offset(250, 231), 100, shape, tab);
    }
    canvas.restore();
  }

  void _medallion(Canvas canvas) {
    final (shape, bounds) = switch (kind) {
      HomeHeroEmblemKind.confirmedRest => (
        JournalShape.sunny,
        const Rect.fromLTWH(42, 41, 238, 238),
      ),
      HomeHeroEmblemKind.possibleRest => (
        JournalShape.softCookie,
        const Rect.fromLTWH(47, 47, 234, 224),
      ),
      _ => (JournalShape.cookie, const Rect.fromLTWH(37, 35, 244, 244)),
    };
    final outline = _shape(shape, bounds);
    canvas.drawPath(outline.shift(const Offset(22, 21)), _fill(_ink));
    canvas.drawPath(outline, _fill(_face));
    canvas.drawPath(outline, _stroke(_ink, 4));
    switch (kind) {
      case HomeHeroEmblemKind.confirmedRest:
        const center = Offset(161, 160);
        canvas.drawCircle(center, 64, _fill(_ink));
        canvas.drawCircle(center, 38, _fill(_face));
        for (var ray = 0; ray < 8; ray++) {
          final a = ray * math.pi / 4;
          final direction = Offset(math.cos(a), math.sin(a));
          _line(
            canvas,
            [center + direction * 73, center + direction * 94],
            _ink,
            8,
          );
        }
        _foldedTab(
          canvas,
          const Offset(278, 244),
          102,
          JournalShape.clover,
          _EmblemGlyph.check,
        );
      case HomeHeroEmblemKind.possibleRest:
        _arc(
          canvas,
          const Rect.fromLTRB(89, 73, 239, 222),
          math.pi,
          math.pi,
          _ink,
          10,
        );
        _line(canvas, const [Offset(76, 151), Offset(252, 151)], _ink, 9);
        _line(canvas, const [Offset(109, 181), Offset(219, 181)], _ink, 8);
        _line(canvas, const [Offset(138, 210), Offset(190, 210)], _ink, 7);
        canvas.drawCircle(const Offset(164, 111), 12, _fill(_ink));
        _foldedTab(
          canvas,
          const Offset(275, 245),
          96,
          JournalShape.clover,
          _EmblemGlyph.question,
        );
      case HomeHeroEmblemKind.finished:
        _line(canvas, const [Offset(99, 222), Offset(99, 89)], _ink, 13);
        final flag = Path()
          ..moveTo(99, 92)
          ..lineTo(245, 92)
          ..lineTo(216, 133)
          ..lineTo(246, 177)
          ..lineTo(99, 177)
          ..close();
        canvas.drawPath(flag, _fill(_ink));
        _line(
          canvas,
          const [Offset(131, 133), Offset(153, 153), Offset(193, 111)],
          _face,
          9,
        );
        _foldedTab(
          canvas,
          const Offset(275, 245),
          94,
          JournalShape.clover,
          _EmblemGlyph.check,
        );
      default:
        break;
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    canvas.save();
    final scale = math.min(size.width / 356, size.height / 340);
    canvas.translate(
      (size.width - 356 * scale) / 2,
      (size.height - 340 * scale) / 2,
    );
    canvas.scale(scale);
    switch (kind) {
      case HomeHeroEmblemKind.confirmedRest:
      case HomeHeroEmblemKind.possibleRest:
      case HomeHeroEmblemKind.finished:
        _medallion(canvas);
      default:
        _calendar(canvas);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_PaperEmblemPainter old) =>
      old.kind != kind ||
      old.tone.fg != tone.fg ||
      old.tone.bg != tone.bg ||
      old.highContrast != highContrast;
}
