import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/scene.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/journal_depth.dart';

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
    final radius = BorderRadius.vertical(
      bottom: Radius.elliptical(corner + 6 * strain, corner - 4 * strain),
    );
    final highContrast = MediaQuery.highContrastOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayForSurface(widget.tone.bg),
      child: MotionScene(
        revision: widget.revision,
        child: FocalSurface(
          borderRadius: radius,
          child: ClipRRect(
            borderRadius: radius,
            child: ColoredBox(
              color: widget.tone.bg,
              child: Stack(
                children: [
                  if (!highContrast)
                    Positioned(
                      right: -66,
                      top: between(12, 84),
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
                  if (open > 0 && !highContrast)
                    Positioned(
                      left: -152 + 24 * strain,
                      bottom: -156 + 18 * strain,
                      child: IgnorePointer(
                        child: MotionPart(
                          stage: 3,
                          role: MotionRole.ornament,
                          child: _HeroEcho(
                            size: 320,
                            strain: strain * (2.1 - open),
                            color: widget.tone.fg.withValues(alpha: open * .07),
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
    );
  }
}

class _HeroEcho extends StatelessWidget {
  const _HeroEcho({required this.size, required this.color, this.strain = 0});
  final double size, strain;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: ShapeDecoration(
        gradient: JournalDepth.ornament(color),
        shape: strain == 0
            ? expressiveShape(JournalShape.softCookie)
            : ShapeBorder.lerp(
                expressiveShape(JournalShape.softCookie),
                expressiveShape(JournalShape.flower),
                .28 * strain,
              )!,
      ),
    ),
  );
}
