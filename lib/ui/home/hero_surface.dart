import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';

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
  });
  final Widget? footer;
  final bool compact, tight;
  final Tone tone;
  final Widget child;

  /// Шапка на поверхности; получает цвет текста, подходящий к фону.
  final Widget Function(Color fg)? header;

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayForSurface(tone.bg),
      child: ClipRRect(
        borderRadius: BorderRadius.vertical(
          bottom: Radius.circular(
            compact ? JournalLayout.shapeXl : JournalLayout.heroRadius,
          ),
        ),
        child: ColoredBox(
          color: tone.bg,
          child: Stack(
            children: [
              Positioned(
                right: -66,
                top: compact ? 12 : 84,
                child: IgnorePointer(
                  child: RepaintBoundary(
                    child: _HeroEcho(
                      size: compact ? 228 : 328,
                      color: tone.fg.withValues(alpha: .115),
                    ),
                  ),
                ),
              ),
              if (!compact)
                Positioned(
                  left: -152,
                  bottom: -156,
                  child: IgnorePointer(
                    child: _HeroEcho(
                      size: 320,
                      color: tone.fg.withValues(alpha: .07),
                    ),
                  ),
                ),
              Padding(
                padding: JournalInsets.fromLTRB(
                  JournalLayout.inset,
                  MediaQuery.paddingOf(context).top + 4,
                  JournalLayout.inset,
                  compact || tight ? 8 : 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (header != null) ...[
                      header!(tone.fg),
                      const SizedBox(height: 8),
                    ],
                    child,
                    if (footer != null) ...[const SizedBox(height: 8), footer!],
                  ],
                ),
              ),
            ],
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
        color: color,
        shape: expressiveShape(JournalShape.softCookie),
      ),
    ),
  );
}
