import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';
import 'tour_anchor.dart';
import 'tour_controller.dart';
import 'tour_gestures.dart';
import 'tour_steps.dart';

/// Модальный слой блокирует касания, фокус и семантику приложения.
class TourOverlay extends StatefulWidget {
  const TourOverlay({
    super.key,
    required this.controller,
    required this.anchors,
  });
  final TourController controller;
  final TourAnchors anchors;

  @override
  State<TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<TourOverlay>
    with SingleTickerProviderStateMixin {
  final _surface = GlobalKey();
  final _nextFocus = FocusNode(debugLabel: 'tour-next');
  late final _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  Rect? _rect;
  TourContour? _contour;
  bool _needsGeometry = true;
  TourTarget? _lastTarget;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _needsGeometry = true;
    if (context.reduceMotion || Motion.off || Motion.level == 1) {
      _pulse.stop();
    } else if (!_pulse.isAnimating) {
      _pulse.repeat();
    }
  }

  void _track(Duration _) {
    if (!mounted) return;
    final c = widget.controller;
    final target = c.step?.target;
    if (!c.busy && target != null) {
      final surface = _surface.currentContext?.findRenderObject();
      if (surface is RenderBox && surface.hasSize) {
        final rect = widget.anchors.rectFor(target, surface);
        if (rect != null &&
            (_needsGeometry || _rect != rect || target != _lastTarget)) {
          _needsGeometry = false;
          final contour = widget.anchors.contourFor(target, surface);
          if (target != _lastTarget) {
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !widget.controller.busy) _nextFocus.requestFocus();
            });
          }
          setState(() {
            _rect = rect;
            _contour = contour;
            _lastTarget = target;
          });
        }
      }
    }
    // Не запрашиваем лишний кадр: проверка следует за фактической раскладкой,
    // например после поворота, прокрутки, изменения шрифта или анимации вкладки.
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  @override
  void dispose() {
    _pulse.dispose();
    _nextFocus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final c = widget.controller;
    final contour = _contour;
    final rect = contour?.bounds ?? _rect;
    final step = c.step;
    final show = step != null && rect != null;
    final visualMotion = !context.reduceMotion && !Motion.off;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final padding = MediaQuery.viewPaddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;
    final scrim = const Color(0xFF000000).withValues(alpha: dark ? .26 : .10);
    return BlockSemantics(
      child: Stack(
        key: _surface,
        fit: StackFit.expand,
        children: [
          ModalBarrier(
            color: show && contour != null ? null : scrim,
            dismissible: false,
          ),
          if (show)
            TweenAnimationBuilder<Rect?>(
              tween: RectTween(begin: rect, end: rect),
              duration: visualMotion ? Motion.long : Duration.zero,
              curve: Motion.emphasized,
              builder: (context, tween, _) {
                final box = tween ?? rect;
                return LayoutBuilder(
                  builder: (context, limits) {
                    final safe = Rect.fromLTRB(
                      math.max(12, padding.left + 8),
                      padding.top + 12,
                      limits.maxWidth - math.max(12, padding.right + 8),
                      limits.maxHeight -
                          math.max(12, math.max(padding.bottom, keyboard) + 8),
                    );
                    final placement = _Placement.choose(safe, box);
                    final critical = !visualMotion || Motion.level == 1;
                    return Stack(
                      fit: StackFit.expand,
                      children: [
                        if (contour != null)
                          Positioned.fill(
                            child: IgnorePointer(
                              child: AnimatedBuilder(
                                animation: _pulse,
                                builder: (context, _) => CustomPaint(
                                  painter: _RingPainter(
                                    contour: contour,
                                    safeTop: padding.top,
                                    primary: cs.primary,
                                    scrim: scrim,
                                    inverse: cs.onPrimary,
                                    surface: cs.surface,
                                    number: c.index + 1,
                                    phase: critical ? .7 : _pulse.value,
                                    cue: step.cue,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Positioned.fill(
                          child: CustomMultiChildLayout(
                            delegate: _PanelLayout(safe, box, placement),
                            children: [
                              LayoutId(
                                id: 'panel',
                                child: _TourPanel(
                                  step: step,
                                  index: c.index,
                                  count: c.count,
                                  busy: c.busy,
                                  placement: placement,
                                  nextFocus: _nextFocus,
                                  onBack: c.back,
                                  onNext: c.next,
                                  onClose: c.close,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                );
              },
            ),
        ],
      ),
    );
  }
}

enum _Side { above, below, left, right }

class _Placement {
  const _Placement(this.side, this.width, this.height, this.pointLeft);
  final _Side side;
  final double width;
  final double height;
  final bool pointLeft;

  static _Placement choose(Rect safe, Rect target) {
    final width = math.min(346.0, safe.width.clamp(0.0, 346.0));
    final height = math.max(0.0, safe.height);
    const gap = 16.0;
    final left = target.left - safe.left - gap;
    final right = safe.right - target.right - gap;
    if (safe.width >= 600 && math.max(left, right) >= width) {
      final onRight = right >= left;
      return _Placement(
        onRight ? _Side.right : _Side.left,
        width,
        height,
        onRight,
      );
    }
    final above = target.top - safe.top - gap;
    final below = safe.bottom - target.bottom - gap;
    // При равных возможностях сохраняем последовательность «цель → текст».
    final onTop = above > below && below < 250;
    return _Placement(
      onTop ? _Side.above : _Side.below,
      width,
      height,
      target.center.dx < safe.center.dx,
    );
  }
}

class _PanelLayout extends MultiChildLayoutDelegate {
  _PanelLayout(this.safe, this.target, this.placement);
  final Rect safe;
  final Rect target;
  final _Placement placement;

  @override
  void performLayout(Size size) {
    final child = layoutChild(
      'panel',
      BoxConstraints.tightFor(width: placement.width)
          .copyWith(minHeight: 0, maxHeight: placement.height),
    );
    const gap = 16.0;
    final side = placement.side;
    final x = switch (side) {
      _Side.left => target.left - gap - child.width,
      _Side.right => target.right + gap,
      _Side.above || _Side.below => target.center.dx - child.width / 2,
    };
    final y = switch (side) {
      _Side.above => target.top - gap - child.height,
      _Side.below => target.bottom + gap,
      _Side.left || _Side.right => target.center.dy - child.height / 2,
    };
    positionChild(
      'panel',
      Offset(
        x.clamp(safe.left, math.max(safe.left, safe.right - child.width)),
        y.clamp(safe.top, math.max(safe.top, safe.bottom - child.height)),
      ),
    );
  }

  @override
  bool shouldRelayout(_PanelLayout old) =>
      safe != old.safe ||
      target != old.target ||
      placement.side != old.placement.side;
}

class _TourPanel extends StatelessWidget {
  const _TourPanel({
    required this.step,
    required this.index,
    required this.count,
    required this.busy,
    required this.placement,
    required this.nextFocus,
    required this.onBack,
    required this.onNext,
    required this.onClose,
  });
  final TourStep step;
  final int index;
  final int count;
  final bool busy;
  final _Placement placement;
  final FocusNode nextFocus;
  final VoidCallback onBack, onNext, onClose;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    const round = Radius.circular(32);
    const point = Radius.circular(8);
    final pointsUp = placement.side == _Side.below;
    final pointsDown = placement.side == _Side.above;
    final pointsLeft = placement.pointLeft;
    final border = BorderRadius.only(
      topLeft: (pointsUp || placement.side == _Side.right) && pointsLeft
          ? point
          : round,
      topRight: (pointsUp || placement.side == _Side.left) && !pointsLeft
          ? point
          : round,
      bottomLeft: pointsDown && pointsLeft ? point : round,
      bottomRight: pointsDown && !pointsLeft ? point : round,
    );
    final alignment = Alignment(pointsLeft ? -1 : 1, pointsDown ? 1 : -1);
    final stepLabel = '${index + 1} из $count';
    final title = step.title;
    final announcement = '$stepLabel. $title. ${step.body}';
    final onPrimary = cs.onPrimary;
    return TweenAnimationBuilder(
      tween: Tween<double>(begin: 0, end: 1),
      duration: context.motion(Motion.medium),
      curve: Motion.effects,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.scale(
          alignment: alignment,
          scale: .94 + .06 * value,
          child: child,
        ),
      ),
      child: Material(
        color: cs.primary,
        borderRadius: border,
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          child: Padding(
            padding: const JournalInsets.fromLTRB(16, 8, 12, 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      margin: const JournalInsets.only(top: 5, right: 10),
                      alignment: Alignment.center,
                      width: 44,
                      height: 44,
                      decoration: ShapeDecoration(
                        color: cs.tertiaryContainer,
                        shape: MaterialShapeBorder(
                          shape: MaterialShapes.cookie9Sided,
                        ),
                      ),
                      child: Icon(
                        step.icon,
                        size: 22,
                        color: cs.onTertiaryContainer,
                      ),
                    ),
                    Expanded(
                      child: AnimatedSwitcher(
                        duration: context.motion(Motion.ms(140)),
                        child: Semantics(
                          key: ValueKey('tour-${step.target.id}'),
                          liveRegion: true,
                          label: announcement,
                          excludeSemantics: true,
                          child: Padding(
                            padding: const JournalInsets.only(top: 5),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  stepLabel,
                                  style: tt.labelMedium?.copyWith(
                                    color: onPrimary,
                                  ),
                                ),
                                Text(
                                  title,
                                  style: tt.titleLarge?.copyWith(
                                    color: onPrimary,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('tour-close'),
                      tooltip: 'Закрыть тур',
                      color: onPrimary,
                      onPressed: onClose,
                      icon: const Icon(Icons.close_rounded, size: 20),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ExcludeSemantics(
                  child: Row(
                    children: [
                      for (var i = 0; i < count; i++) ...[
                        if (i > 0) const SizedBox(width: 3),
                        Flexible(
                          child: Container(
                            width: 13,
                            height: i == index ? 4 : 3,
                            decoration: ShapeDecoration(
                              shape: const StadiumBorder(),
                              color: onPrimary.withValues(
                                alpha: i <= index ? 1 : .33,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                ExcludeSemantics(
                  child: Text(
                    step.body,
                    style: tt.bodyMedium?.copyWith(
                      color: onPrimary.withValues(alpha: .94),
                      height: 20 / 14,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  runSpacing: 2,
                  children: [
                    TextButton(
                      key: const ValueKey('tour-back'),
                      style: TextButton.styleFrom(
                        foregroundColor: onPrimary,
                        minimumSize: const Size(48, 48),
                      ),
                      onPressed: busy ? null : onBack,
                      child: Text(index == 0 ? 'Пропустить' : 'Назад'),
                    ),
                    FilledButton(
                      key: const ValueKey('tour-next'),
                      focusNode: nextFocus,
                      autofocus: true,
                      style: FilledButton.styleFrom(
                        backgroundColor: onPrimary,
                        foregroundColor: cs.primary,
                        minimumSize: const Size(88, 48),
                      ),
                      onPressed: busy
                          ? null
                          : () {
                              onNext();
                              // Не забирать фокус при чтении, но возвращать на
                              // основное действие после перехода по кнопке.
                              nextFocus.requestFocus();
                            },
                      child: Text(index + 1 < count ? 'Далее' : 'Готово'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  const _RingPainter({
    required this.contour,
    required this.safeTop,
    required this.primary,
    required this.scrim,
    required this.inverse,
    required this.surface,
    required this.number,
    required this.phase,
    required this.cue,
  });

  final TourContour contour;
  final double phase, safeTop;
  final Color primary, inverse, surface, scrim;
  final int number;
  final TourCue cue;

  @override
  void paint(Canvas canvas, Size size) {
    final silhouette = contour.path;
    final outside = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      silhouette,
    );
    canvas.drawPath(outside, Paint()..color = scrim);
    // Keep the actual pixels inside the component intact. The halo and two
    // outline weights follow the very same path, entirely outside it.
    canvas.save();
    canvas.clipPath(outside);
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(
      silhouette,
      stroke
        ..strokeWidth = 10 + phase * 6
        ..color = primary.withValues(alpha: .14 - phase * .07),
    );
    canvas.drawPath(
      silhouette,
      stroke
        ..strokeWidth = 7
        ..color = surface.withValues(alpha: .93),
    );
    canvas.drawPath(
      silhouette,
      stroke
        ..strokeWidth = 3.2
        ..color = primary,
    );
    canvas.restore();
    final point = contour.badge;
    final center = Offset(
      point.dx.clamp(16.0, math.max(16.0, size.width - 16)),
      point.dy.clamp(safeTop + 16, math.max(safeTop + 16, size.height - 16)),
    );
    final badge = Rect.fromCircle(center: center, radius: 15);
    final shape = MaterialShapeBorder(shape: MaterialShapes.cookie9Sided);
    canvas.drawPath(shape.getOuterPath(badge), Paint()..color = primary);
    final label = TextPainter(
      text: TextSpan(
        text: '$number',
        style: TextStyle(
          color: inverse,
          fontSize: 13,
          fontWeight: FontWeight.w800,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    label.paint(canvas, center - Offset(label.width / 2, label.height / 2));
    label.dispose();
    paintTourCue(canvas, contour.bounds, cue, phase, primary, inverse);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.contour != contour ||
      old.safeTop != safeTop ||
      old.primary != primary ||
      old.inverse != inverse ||
      old.surface != surface ||
      old.scrim != scrim ||
      old.number != number ||
      old.phase != phase ||
      old.cue != cue;
}
