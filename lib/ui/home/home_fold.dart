import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/tab_switcher.dart';

/// Одна физическая координата у фона героя, шеврона, показателей и чтения.
/// Состояние хранения меняется сразу; анимация не меняет модель данных.
class HomeFold extends StatelessWidget {
  const HomeFold({super.key, required this.folded, required this.builder});

  final bool folded;
  final Widget Function(double open) builder;

  static double of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_FoldPosition>()!.open;

  @override
  Widget build(BuildContext context) {
    final ambient = context.dependOnInheritedWidgetOfExactType<_FoldPosition>();
    if (ambient != null) return builder(ambient.open);
    // Standalone uses (including detail snapshots) have the same physics.
    return HomeFoldScope(
      folded: folded,
      child: Builder(builder: (context) => builder(of(context))),
    );
  }
}

/// Home owns the flight above the schedule result, not inside a particular
/// result. If the network replaces a loading card during a fold, the new state
/// continues from the exact presented position instead of starting at rest.
class HomeFoldScope extends StatelessWidget {
  const HomeFoldScope({super.key, required this.folded, required this.child});
  final bool folded;
  final Widget child;

  @override
  Widget build(BuildContext context) => MotionValue(
    target: folded ? 0.0 : 1.0,
    // A broad surface travels no more than 16% of its range in a 16 ms
    // frame. Keep the more nimble profile for the small optical badge.
    speed: MotionPolicy.levelOf(context) == 1
        ? MotionSpeed.standard
        : MotionSpeed.slow,
    bounds: const (0.0, 1.0),
    enabled:
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true),
    child: child,
    builder: (_, value, body) => _FoldPosition(open: value, child: body!),
  );
}

class _FoldPosition extends InheritedWidget {
  const _FoldPosition({required this.open, required super.child});
  final double open;

  @override
  bool updateShouldNotify(_FoldPosition oldWidget) => open != oldWidget.open;
}

/// Шеврон принадлежит той же поверхности и разворачивается вместе с ней.
class HomeFoldChevron extends StatefulWidget {
  const HomeFoldChevron({super.key, this.useDownGlyph = true});
  final bool useDownGlyph;

  @override
  State<HomeFoldChevron> createState() => _HomeFoldChevronState();
}

class _HomeFoldChevronState extends State<HomeFoldChevron> {
  bool? _bend;
  @override
  Widget build(BuildContext context) {
    final open = HomeFold.of(context);
    final expressive = MotionPolicy.levelOf(context) == 0;
    // Sample at rest, not mid-rotation: switching the app's profile cannot
    // pop the silhouette or start an independent decorative flight.
    if (_bend == null || open == 0 || open == 1) _bend = expressive;
    if (widget.useDownGlyph && open == 0) {
      return const Icon(Icons.keyboard_double_arrow_down_rounded);
    }
    // Упругость остаётся в маленьком знаке, не деформирует верстку,
    // буквы или поверхность. Отдельный таймер и каскад не нужны.
    final bend = _bend!
        ? math.pow(math.sin(math.pi * open), 2).toDouble()
        : 0.0;
    return Transform.rotate(
      angle: (1 - open) * math.pi,
      child: Transform.scale(
        scaleX: 1 + .10 * bend,
        scaleY: 1 - .08 * bend,
        child: const Icon(Icons.keyboard_double_arrow_up_rounded),
      ),
    );
  }
}

/// Не держим закрытые действия в навигации и озвучивании. При значении 0
/// убираем subtree целиком, в том числе скрытые экземпляры счётчика.
class HomeFoldReveal extends StatelessWidget {
  const HomeFoldReveal({
    super.key,
    required this.amount,
    required this.child,
    this.fit = false,
    this.alignment = Alignment.topCenter,
  });

  final double amount;
  final bool fit;
  final AlignmentGeometry alignment;
  final Widget child;

  @override
  Widget build(BuildContext context) => amount <= 0
      ? const SizedBox.shrink()
      : ClipRect(
          child: Align(
            alignment: alignment,
            heightFactor: amount,
            child: IgnorePointer(
              ignoring: amount < 1,
              child: ExcludeFocus(
                excluding: amount < 1,
                child: ExcludeSemantics(
                  excluding: amount < 1,
                  child: Opacity(
                    // Secondary content leaves before a narrow crop can leave
                    // a stray baseline or a light strip underneath the hero.
                    opacity: const Interval(
                      .40,
                      1,
                      curve: Curves.easeInOut,
                    ).transform(amount),
                    child: fit && amount < 1
                        ? Transform.scale(
                            scale: amount,
                            alignment: AlignmentDirectional.topStart,
                            child: child,
                          )
                        : child,
                  ),
                ),
              ),
            ),
          ),
        );
}
