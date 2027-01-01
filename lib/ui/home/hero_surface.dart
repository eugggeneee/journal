import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:flutter/rendering.dart'
    show RenderSliverToBoxAdapter, SliverGeometry;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/scene.dart';
import '../kit/components/shapes.dart';
import '../kit/components/artwork_patterns.dart';
import '../kit/foundation/journal_artwork.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/journal_depth.dart';

/// The first sliver of Home. During a pull the viewport exposes a negative
/// overlap above it. Give those pixels to the same hero, including its clip,
/// artwork and system icon annotation. Only the leading spacer rebuilds.
class HomeHeroSliver extends StatelessWidget {
  const HomeHeroSliver({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    Widget adapter(double extent) => _HeroAdapter(
      child: _HeroPull(extent: extent, child: child),
    );
    // Ordinary positive scrolling changes the sliver constraints on every
    // frame, but never needs a new adapter or inherited widget.
    final resting = adapter(0);
    return SliverLayoutBuilder(
      builder: (_, constraints) =>
          constraints.overlap < 0 ? adapter(-constraints.overlap) : resting,
    );
  }
}

class _HeroPull extends InheritedWidget {
  const _HeroPull({required this.extent, required super.child});
  final double extent;

  static Widget spacer(BuildContext context) {
    final pull = context.dependOnInheritedWidgetOfExactType<_HeroPull>();
    return SizedBox(height: pull?.extent ?? 0);
  }

  @override
  bool updateShouldNotify(_HeroPull oldWidget) => extent != oldWidget.extent;
}

class _HeroAdapter extends SliverToBoxAdapter {
  const _HeroAdapter({required super.child});

  @override
  RenderSliverToBoxAdapter createRenderObject(BuildContext context) =>
      _RenderHeroAdapter();
}

class _RenderHeroAdapter extends RenderSliverToBoxAdapter {
  @override
  void performLayout() {
    final box = child;
    final pull = -constraints.overlap;
    if (box == null || pull <= 0) {
      super.performLayout();
      return;
    }
    assert(constraints.axisDirection == AxisDirection.down);
    box.layout(constraints.asBoxConstraints(), parentUsesSize: true);
    // The spacer follows the finger, but it does not add scroll range or
    // move the following slivers twice. Paint begins at the physical top.
    final extent = math.max(0.0, box.size.height - pull);
    geometry = SliverGeometry(
      scrollExtent: extent,
      paintOrigin: -pull,
      paintExtent: math.min(
        box.size.height,
        constraints.viewportMainAxisExtent,
      ),
      layoutExtent: math.min(extent, constraints.remainingPaintExtent),
      maxPaintExtent: box.size.height,
      cacheExtent: calculateCacheOffset(constraints, from: 0, to: extent),
      hasVisualOverflow: true,
    );
    setChildParentData(box, constraints, geometry!);
  }
}

/// Верх главной: цветная поверхность во всю ширину с закруглением снизу. Шапка (приветствие, настройки)
/// стоит прямо на ней, поэтому экран читается как один цельный блок, а не набор карточек.
class HeroSurface extends StatefulWidget {
  const HeroSurface({
    super.key,
    required this.tone,
    required this.child,
    this.header,
    this.footer,
    this.lessonLayout = false,
    this.tight = false,
    this.expansion,
    this.revision,
  });
  final Object? revision;
  final Widget? footer;
  final bool lessonLayout, tight;
  final double? expansion;
  final Tone tone;
  final Widget child;

  /// Построена владельцем один раз для текущего состояния, не на каждом кадре.
  final Widget? header;

  @override
  State<HeroSurface> createState() => _HeroSurfaceState();
}

class _HeroSurfaceState extends State<HeroSurface> {
  // Sample the profile at rest; changing it mid-fold must not pop the skin.
  bool? _elastic;

  @override
  Widget build(BuildContext context) {
    final open = widget.expansion ?? 1.0;
    double between(double min, double max) => lerpDouble(min, max, open)!;

    // The fold spring already knows its presented position, including after a
    // reversal. Borrow that coordinate for one soft compression, not a second
    // animation. Both the strain and its derivative vanish at either rest.
    final expressive = MotionPolicy.levelOf(context) == 0;
    if (_elastic == null || open == 0 || open == 1) _elastic = expressive;
    final bend = _elastic! ? 4 * open * (1 - open) : 0.0;
    final strain = bend * bend;
    final corner = between(JournalLayout.shapeXl, JournalLayout.heroRadius);
    // The corner next to the handle carries the weight first. Keep
    // both shoulders inside the margin reserved by the metric tiles.
    final roll = 16 * strain * (1 - open);
    final radius = BorderRadius.only(
      bottomLeft: Radius.elliptical(corner - 18 * strain, corner - 7 * strain),
      bottomRight: Radius.elliptical(
        corner + roll + 6 * strain,
        corner + roll - 4 * strain,
      ),
    );
    final highContrast = MediaQuery.highContrastOf(context);
    final artwork = JournalArtwork.variant('home.hero');
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayForSurface(widget.tone.bg),
      child: MotionScene(
        revision: widget.revision,
        child: FocalSurface(
          borderRadius: radius,
          child: ClipRRect(
            borderRadius: radius,
            child: ClipPath(
              clipBehavior: strain == 0 ? Clip.none : Clip.antiAlias,
              clipper: _FoldSeam(open, strain),
              child: ColoredBox(
                color: widget.tone.bg,
                child: Stack(
                  children: [
                    if (!highContrast && artwork != 0)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              key: const ValueKey('home-hero-artwork'),
                              painter: _VariantHeroArtwork(
                                artwork,
                                widget.tone.fg,
                                open,
                                strain,
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (!highContrast && artwork == 0)
                      Positioned(
                        right: -66 + 34 * strain,
                        top: between(12, 84) - 25 * strain,
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: MotionPart(
                              role: MotionRole.ornament,
                              reverse: true,
                              child: _HeroEcho(
                                size: between(228, 328),
                                strain: strain * (1.45 + .85 * open),
                                color: widget.tone.fg.withValues(alpha: .115),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (open > 0 && !highContrast && artwork == 0)
                      Positioned(
                        left: -152 + 63 * strain,
                        bottom: -156 + 48 * strain,
                        child: IgnorePointer(
                          child: MotionPart(
                            stage: 3,
                            role: MotionRole.ornament,
                            child: _HeroEcho(
                              size: 320,
                              strain: strain * (2.1 - open),
                              color: widget.tone.fg.withValues(
                                alpha: open * .07,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Padding(
                      padding: JournalInsets.fromLTRB(
                        JournalLayout.inset,
                        MediaQuery.paddingOf(context).top + 4,
                        JournalLayout.inset,
                        widget.tight
                            ? 8
                            : between(widget.lessonLayout ? 12 : 8, 16),
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Builder(builder: _HeroPull.spacer),
                          if (widget.header != null) ...[
                            MotionPart(child: widget.header!),
                            SizedBox(
                              height: !widget.lessonLayout
                                  ? JournalLayout.space2
                                  : widget.tight
                                  ? JournalLayout.space3
                                  : JournalLayout.space4,
                            ),
                          ],
                          MotionPart(
                            stage: 1,
                            role: MotionRole.title,
                            child: widget.child,
                          ),
                          if (widget.footer != null)
                            MotionPart(
                              stage: 3,
                              role: MotionRole.row,
                              child: widget.footer!,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Bow the two exposed edges in the gutter. Neither the title nor the
/// countdown inherits this deformation. No second surface, no new clock.
class _FoldSeam extends CustomClipper<Path> {
  const _FoldSeam(this.open, this.flex);
  final double open, flex;
  @override
  Path getClip(Size size) {
    final w = size.width, h = size.height;
    final pull = 10 * flex;
    final joint = w * (.28 + .44 * open);
    return Path()
      ..moveTo(0, 0)
      ..lineTo(w, 0)
      ..cubicTo(w, h * .35, w - pull * 1.8, h * .58, w, h)
      ..lineTo(w * .84, h)
      ..cubicTo(
        joint + .08 * w,
        h,
        joint + .12 * w,
        h - pull * .66,
        joint,
        h - pull * .66,
      )
      ..cubicTo(joint - .12 * w, h - pull * .66, joint - .08 * w, h, .16 * w, h)
      ..lineTo(0, h)
      ..cubicTo(0, h * .66, pull, h * .6, 0, 0)
      ..close();
  }

  @override
  bool shouldReclip(_FoldSeam old) => open != old.open || flex != old.flex;
}

class _HeroEcho extends StatelessWidget {
  const _HeroEcho({required this.size, required this.color, this.strain = 0});
  final double size, strain;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: Transform(
      alignment: Alignment.center,
      transform: Matrix4.identity()
        ..rotateZ(strain * .37)
        ..scaleByDouble(1 + .10 * strain, 1 - .075 * strain, 1, 1),
      child: DecoratedBox(
        decoration: ShapeDecoration(
          gradient: JournalDepth.ornament(color),
          shape: strain == 0
              ? expressiveShape(JournalShape.softCookie)
              : ShapeBorder.lerp(
                  expressiveShape(JournalShape.softCookie),
                  expressiveShape(JournalShape.flower),
                  .43 * strain,
                )!,
        ),
      ),
    ),
  );
}

class _VariantHeroArtwork extends CustomPainter {
  const _VariantHeroArtwork(this.variant, this.color, this.open, this.strain);
  final int variant;
  final Color color;
  final double open, strain;

  @override
  void paint(Canvas canvas, Size size) => JournalArtPatterns.hero(
    canvas,
    size,
    variant: variant,
    ink: color,
    open: open,
    strain: strain,
  );

  @override
  bool shouldRepaint(_VariantHeroArtwork old) =>
      variant != old.variant ||
      color != old.color ||
      open != old.open ||
      strain != old.strain;
}
