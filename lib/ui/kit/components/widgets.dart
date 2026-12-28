import 'dart:math' as math;

import 'package:flutter/gestures.dart' show LongPressGestureRecognizer;
import 'package:material_ui/material_ui.dart';

import '../animation/connected_band.dart';
import '../animation/scene.dart';
import '../../../core/haptics.dart';
import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/reveal.dart';
import '../animation/tab_switcher.dart' show NavigationTitleHandoff;
import '../foundation/journal_theme.dart';
import '../foundation/window_layout.dart';
import 'expressive.dart';
import 'fab_scope.dart';
import 'matte_chrome.dart';
import 'shapes.dart';
import '../sheets/scroll_edges.dart';

part 'page_layout.dart';
part 'badges.dart';
part 'grouped_cards.dart';

/// Время удержания карточки до срабатывания (отметка пропуска): короче системных 500 мс.
const Duration kQuickHold = Motion.quickHold;

/// Запас снизу под плавающую кнопку, чтобы она не закрывала последние элементы списка.
const double kFabClearance = 88;

/// Opaque, rounded rows within the shared Material menu route. Menus retain
/// their native actions, focus and selection; long labels may wrap freely.
class JournalMenuRow extends StatelessWidget {
  const JournalMenuRow({
    super.key,
    required this.label,
    this.icon,
    this.prominent = false,
    this.selected = false,
    this.reserveCheck = false,
  });
  final String label;
  final IconData? icon;
  final bool prominent, selected, reserveCheck;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final accented = prominent || selected;
    final ink = accented ? cs.onSecondaryContainer : cs.onSurface;
    return Semantics(
      selected: reserveCheck ? selected : null,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: accented ? cs.secondaryContainer : null,
          borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
        ),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const JournalInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              if (icon != null) ...[
                ExcludeSemantics(
                  child: Container(
                    width: 30,
                    height: 30,
                    alignment: Alignment.center,
                    decoration: ShapeDecoration(
                      color: accented
                          ? cs.surfaceContainerHigh
                          : cs.surfaceContainerHighest,
                      shape: expressiveShape(JournalShape.softCookie),
                    ),
                    child: Icon(icon, size: 18, color: cs.onSurfaceVariant),
                  ),
                ),
                const SizedBox(width: 9),
              ],
              Expanded(
                child: Text(
                  label,
                  style: context.tt.labelLarge?.copyWith(
                    color: ink,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
              if (reserveCheck) ...[
                const SizedBox(width: 8),
                SizedBox(
                  width: 20,
                  height: 20,
                  child: MotionValue(
                    target: selected ? 1.0 : 0.0,
                    speed: MotionSpeed.fast,
                    domain: MotionDomain.effects,
                    builder: (context, amount, child) => amount <= 0
                        ? const SizedBox.shrink()
                        : Opacity(
                            opacity: amount.clamp(0.0, 1.0).toDouble(),
                            child: Transform.scale(
                              scale:
                                  .8 + .2 * amount.clamp(0.0, 1.0).toDouble(),
                              transformHitTests: false,
                              child: child,
                            ),
                          ),
                    child: ExcludeSemantics(
                      child: Icon(Icons.check_rounded, size: 20, color: ink),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
