import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// Route physics stay bounded: bottom sheets and anchored native menus must
/// track a drag or fit the window throughout their opening and closing.
abstract final class OverlayMotion {
  static AnimationStyle sheet(BuildContext context) => context.reduceMotion
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: Motion.page,
          reverseDuration: Motion.medium,
          // A full-height route needs gentler peak velocity than a tiny
          // color/glyph effect. This bounded curve also retains drag tracking.
          curve: Motion.sheet,
          reverseCurve: Motion.sheet,
        );

  static AnimationStyle dialog(BuildContext context) => context.reduceMotion
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: Motion.ms(330),
          reverseDuration: Motion.short,
          curve: Motion.effects,
          reverseCurve: Motion.standard,
        );

  static AnimationStyle popup(BuildContext context) => context.reduceMotion
      ? AnimationStyle.noAnimation
      : AnimationStyle(
          duration: Motion.ms(250),
          reverseDuration: Motion.ms(180),
          curve: Motion.effects,
          reverseCurve: Motion.standard,
        );

  static AnimationStyle feedback(BuildContext context) => context.reduceMotion
      ? AnimationStyle.noAnimation
      : AnimationStyle(duration: Motion.medium, reverseDuration: Motion.short);
}

/// A small spatial finish on centered dialogs and pickers, independent of
/// native bounded opacity. Use the same curve both ways so an interrupted
/// opening has no geometric jump. Never move a layout or the modal barrier.
class DialogSpatialMotion extends StatelessWidget {
  const DialogSpatialMotion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final animation =
        ModalRoute.of(context)?.animation ?? kAlwaysCompleteAnimation;
    final media = MediaQuery.of(context);
    final enabled =
        !context.reduceMotion &&
        !media.accessibleNavigation &&
        Motion.level != 1 &&
        media.viewInsets.bottom == 0;
    // Keep the entire subtree mounted when the keyboard appears or the user
    // enables reduced motion. A conditional wrapper would lose field focus.
    final compact =
        media.size.width < 400 ||
        media.size.height < 500 ||
        media.textScaler.scale(16) > 24;
    return AnimatedBuilder(
      animation: animation,
      child: child,
      builder: (context, content) {
        final t = animation.value.clamp(0.0, 1.0).toDouble();
        final scale = enabled
            ? (.96 + .04 * Motion.spatial.transform(t))
                  .clamp(.96, compact ? 1.0 : 1.008)
                  .toDouble()
            : 1.0;
        return Transform.scale(scale: scale, child: content);
      },
    );
  }
}

/// Decorative glyphs settle on a tiny spring without changing row dimensions,
/// focus, scroll position or hit targets. No spring is applied to opacity.
class OverlayGlyphMotion extends StatelessWidget {
  const OverlayGlyphMotion({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final enabled =
        !context.reduceMotion &&
        !MediaQuery.accessibleNavigationOf(context) &&
        Motion.level != 1;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: enabled ? .82 : 1.0, end: 1.0),
      duration: enabled ? context.motion(Motion.medium) : Duration.zero,
      curve: Motion.spatial,
      child: child,
      builder: (_, value, glyph) => Transform.scale(
        scale: enabled ? value.clamp(.82, 1.035).toDouble() : 1.0,
        transformHitTests: false,
        child: glyph,
      ),
    );
  }
}
