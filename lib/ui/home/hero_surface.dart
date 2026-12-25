import 'dart:ui' show lerpDouble;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_depth.dart';
import '../kit/foundation/journal_theme.dart';
import 'home_fold_motion.dart';

/// Верх главной: цветная поверхность во всю ширину с закруглением снизу. Шапка (приветствие, настройки)
/// стоит прямо на ней, поэтому экран читается как один цельный блок, а не набор карточек.
class HeroSurface extends StatelessWidget {
  const HeroSurface({
    super.key,
    required this.tone,
    required this.child,
    this.header,
    this.footer,
    this.compact = false,
    this.tight = false,
    this.expansion,
    this.compactSpacing = false,
    this.footerExpansion,
    this.revision,
  });
  final Object? revision;
  final Widget? footer;
  final bool compact, tight, compactSpacing;
  final double? expansion, footerExpansion;
  final Tone tone;
  final Widget child;

  /// Шапка на поверхности; получает цвет текста, подходящий к фону.
  final Widget Function(Color fg)? header;

  @override
  Widget build(BuildContext context) {
    final open = expansion ?? (compact ? 0.0 : 1.0);
    double between(double min, double max) => lerpDouble(min, max, open)!;

    final radius = BorderRadius.vertical(
      bottom: Radius.circular(
        between(JournalLayout.shapeXl, JournalLayout.heroRadius),
      ),
    );
    final highContrast = MediaQuery.highContrastOf(context);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayForSurface(tone.bg),
      child: MotionScene(
        revision: revision,
        child: FocalSurface(
          borderRadius: radius,
          child: ClipRRect(
            borderRadius: radius,
            child: ColoredBox(
              color: tone.bg,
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
                              color: tone.fg.withValues(alpha: .115),
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (open > 0 && !highContrast)
                    Positioned(
                      left: -152,
                      bottom: -156,
                      child: IgnorePointer(
                        child: MotionPart(
                          stage: 3,
                          role: MotionRole.ornament,
                          child: _HeroEcho(
                            size: 320,
                            color: tone.fg.withValues(alpha: open * .07),
                          ),
                        ),
                      ),
                    ),
                  Padding(
                    padding: JournalInsets.fromLTRB(
                      JournalLayout.inset,
                      MediaQuery.paddingOf(context).top + 4,
                      JournalLayout.inset,
                      tight
                          ? 8
                          : between(
                              expansion == null || compactSpacing ? 8 : 12,
                              16,
                            ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (header != null) ...[
                          MotionPart(child: header!(tone.fg)),
                          SizedBox(
                            height: expansion == null || compactSpacing
                                ? JournalLayout.space2
                                : tight
                                ? JournalLayout.space3
                                : JournalLayout.space4,
                          ),
                        ],
                        MotionPart(
                          stage: 1,
                          role: MotionRole.title,
                          child: child,
                        ),
                        if (footer != null)
                          HomeReveal(
                            amount: footerExpansion ?? 1,
                            opacity: homeExpandedOpacity(footerExpansion ?? 1),
                            child: Padding(
                              padding: const JournalInsets.only(top: 8),
                              child: MotionPart(
                                stage: 3,
                                role: MotionRole.row,
                                child: footer!,
                              ),
                            ),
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
  const _HeroEcho({required this.size, required this.color});
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: size,
    child: DecoratedBox(
      decoration: ShapeDecoration(
        gradient: JournalDepth.ornament(color),
        shape: expressiveShape(JournalShape.softCookie),
      ),
    ),
  );
}
