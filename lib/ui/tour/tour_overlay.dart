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
  late final _pulse = AnimationController(vsync: this, value: 1);

  bool get _cueMotion =>
      !context.reduceMotion &&
      TickerMode.valuesOf(context).enabled &&
      Motion.level == 0;
  Rect? _rect;
  TourContour? _contour;
  bool _needsGeometry = true;
  TourTarget? _lastTarget;
  TourStep? _shownStep;
  int _shownIndex = 0;
  int _shownCount = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _needsGeometry = true;
    if (!_cueMotion) _pulse.value = 1;
  }

  void _track(Duration _) {
    if (!mounted) return;
    final c = widget.controller;
    final step = c.step;
    final target = step?.target;
    if (!c.busy && target != null) {
      final surface = _surface.currentContext?.findRenderObject();
      if (surface is RenderBox && surface.hasSize) {
        final rect = widget.anchors.rectFor(target, surface);
        if (rect != null &&
            (_needsGeometry || _rect != rect || target != _lastTarget)) {
          _needsGeometry = false;
          final contour = widget.anchors.contourFor(target, surface);
          if (target != _lastTarget) {
            if (_cueMotion) {
              _pulse.duration = Motion.ms(1150);
              _pulse.forward(from: 0);
            }
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (mounted && !widget.controller.busy) _nextFocus.requestFocus();
            });
          }
          setState(() {
            _rect = rect;
            _contour = contour;
            _lastTarget = target;
            _shownStep = step;
            _shownIndex = c.index;
            _shownCount = c.count;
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
    // Содержание и вырез переключаются вместе: не рисуем новый жест
    // поверх предыдущей цели, пока новая вкладка доводит раскладку.
    final step = _shownStep;
    final stale = c.step?.target != step?.target;
    final show = step != null && rect != null;
    final index = stale ? _shownIndex : c.index;
    final count = stale ? _shownCount : c.count;
    final visualMotion =
        !context.reduceMotion && TickerMode.valuesOf(context).enabled;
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
            LayoutBuilder(
              builder: (context, limits) {
                final safe = Rect.fromLTRB(
                  math.max(12, padding.left + 8),
                  padding.top + 12,
                  limits.maxWidth - math.max(12, padding.right + 8),
                  limits.maxHeight -
                      math.max(12, math.max(padding.bottom, keyboard) + 8),
                );
                // Сторона и острый угол выбираются один раз для назначения:
                // пересечение середины экрана больше не перебрасывает панель.
                final placement = _Placement.choose(safe, rect);
                final pose = _PanelPose.at(rect, placement.side);
                final panel = LayoutId(
                  id: 'panel',
                  child: _TourPanel(
                    step: step,
                    index: index,
                    count: count,
                    busy: c.busy || stale,
                    placement: placement,
                    nextFocus: _nextFocus,
                    onBack: c.back,
                    onNext: c.next,
                    onClose: c.close,
                  ),
                );
                Widget layout(_PanelPose pose, Widget child) =>
                    CustomMultiChildLayout(
                      delegate: _PanelLayout(safe, pose, placement),
                      children: [child],
                    );
                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (contour != null)
                      Positioned.fill(
                        child: IgnorePointer(
                          child: RepaintBoundary(
                            child: CustomPaint(
                              painter: _RingPainter(
                                contour: contour,
                                safeTop: padding.top,
                                primary: cs.primary,
                                scrim: scrim,
                                inverse: cs.onPrimary,
                                surface: cs.surface,
                                number: index + 1,
                                progress: _cueMotion ? _pulse : null,
                                cue: step.cue,
                              ),
                            ),
                          ),
                        ),
                      ),
                    Positioned.fill(
                      child: visualMotion
                          ? TweenAnimationBuilder<_PanelPose>(
                              tween: _PanelPoseTween(pose),
                              duration: Motion.long,
                              curve: Motion.emphasized,
                              // Сдвиг меняет координаты, но не перестраивает
                              // дерево панели на каждом кадре.
                              child: panel,
                              builder: (_, value, child) =>
                                  layout(value, child!),
                            )
                          : layout(pose, panel),
                    ),
                  ],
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

/// Численно описывает точку и долю вычитания ширины/высоты панели.
/// Фиксированная точка перемещается непрерывно и при смене стороны.
class _PanelPose {
  const _PanelPose(this.anchor, this.inset);
  final Offset anchor;
  final Offset inset;

  factory _PanelPose.at(Rect target, _Side side) {
    const gap = 16.0;
    final center = target.center;
    return switch (side) {
      _Side.above => _PanelPose(
        Offset(center.dx, target.top - gap),
        const Offset(.5, 1),
      ),
      _Side.below => _PanelPose(
        Offset(center.dx, target.bottom + gap),
        const Offset(.5, 0),
      ),
      _Side.left => _PanelPose(
        Offset(target.left - gap, center.dy),
        const Offset(1, .5),
      ),
      _Side.right => _PanelPose(
        Offset(target.right + gap, center.dy),
        const Offset(0, .5),
      ),
    };
  }

  @override
  bool operator ==(Object other) =>
      other is _PanelPose && other.anchor == anchor && other.inset == inset;

  @override
  int get hashCode => Object.hash(anchor, inset);
}

class _PanelPoseTween extends Tween<_PanelPose> {
  _PanelPoseTween(_PanelPose pose) : super(begin: pose, end: pose);

  @override
  _PanelPose lerp(double t) {
    final a = begin!;
    final b = end!;
    return _PanelPose(
      Offset.lerp(a.anchor, b.anchor, t)!,
      Offset.lerp(a.inset, b.inset, t)!,
    );
  }
}

class _PanelLayout extends MultiChildLayoutDelegate {
  _PanelLayout(this.safe, this.pose, this.placement);
  final Rect safe;
  final _PanelPose pose;
  final _Placement placement;

  @override
  void performLayout(Size size) {
    final child = layoutChild(
      'panel',
      BoxConstraints.tightFor(width: placement.width)
          .copyWith(minHeight: 0, maxHeight: placement.height),
    );
    final x = pose.anchor.dx - pose.inset.dx * child.width;
    final y = pose.anchor.dy - pose.inset.dy * child.height;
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
      pose != old.pose ||
      placement.width != old.placement.width ||
      placement.height != old.placement.height;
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
    final heading = Semantics(
      key: ValueKey('tour-${step.target.id}'),
      liveRegion: true,
      label: announcement,
      excludeSemantics: true,
      child: Padding(
        padding: const JournalInsets.only(top: 5),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(stepLabel, style: tt.labelMedium?.copyWith(color: onPrimary)),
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
    );
    final animate =
        !context.reduceMotion && TickerMode.valuesOf(context).enabled;
    final panel = Material(
      key: const ValueKey('tour-panel-surface'),
      animationDuration: animate ? Motion.shape : Duration.zero,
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
              // Новая строка или перенос меняют размер постепенно;
              // кнопки находятся снаружи и следуют за измеренной высотой.
              MotionSize(
                alignment: Alignment.topCenter,
                duration: animate ? Motion.long : Duration.zero,
                curve: Motion.emphasized,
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
                          child: animate
                              ? AnimatedSwitcher(
                                  duration: Motion.ms(140),
                                  // Старый заголовок не задаёт высоту и не озвучивается.
                                  layoutBuilder: (current, _) =>
                                      current ?? const SizedBox.shrink(),
                                  child: heading,
                                )
                              : heading,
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
                  ],
                ),
              ),
              const SizedBox(height: 4),
              LayoutBuilder(
                builder: (context, limits) {
                  final back = TextButton(
                    key: const ValueKey('tour-back'),
                    style: TextButton.styleFrom(
                      animationDuration: animate ? Motion.press : Duration.zero,
                      foregroundColor: onPrimary,
                      minimumSize: const Size(48, 48),
                    ),
                    onPressed: busy ? null : onBack,
                    child: Text(index == 0 ? 'Пропустить' : 'Назад'),
                  );
                  final next = FilledButton(
                    key: const ValueKey('tour-next'),
                    focusNode: nextFocus,
                    autofocus: true,
                    style: FilledButton.styleFrom(
                      animationDuration: animate ? Motion.press : Duration.zero,
                      backgroundColor: onPrimary,
                      foregroundColor: cs.primary,
                      minimumSize: const Size(88, 48),
                    ),
                    onPressed: busy
                        ? null
                        : () {
                            onNext();
                            nextFocus.requestFocus();
                          },
                    child: Text(index + 1 < count ? 'Далее' : 'Готово'),
                  );
                  // Число строк определяется шириной и шрифтом, а не
                  // текущими подписями. Иначе «Пропустить» переносило
                  // второй ряд, а «Назад» мгновенно убирало его на шаге 2.
                  final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
                  if (limits.maxWidth < 250 * scale) {
                    return Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: back,
                        ),
                        const SizedBox(height: 2),
                        Align(
                          alignment: AlignmentDirectional.centerEnd,
                          child: next,
                        ),
                      ],
                    );
                  }
                  return Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Flexible(child: back),
                      const SizedBox(width: 8),
                      Flexible(child: next),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
    final duration = context.motion(Motion.medium);
    if (!animate) return panel;
    return TweenAnimationBuilder(
      tween: Tween<double>(begin: 0, end: 1),
      duration: duration,
      curve: Motion.effects,
      builder: (_, value, child) => Opacity(
        opacity: value,
        child: Transform.scale(
          alignment: alignment,
          scale: .94 + .06 * value,
          child: child,
        ),
      ),
      child: panel,
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.contour,
    required this.safeTop,
    required this.primary,
    required this.scrim,
    required this.inverse,
    required this.surface,
    required this.number,
    required this.progress,
    required this.cue,
  }) : super(repaint: progress);

  final TourContour contour;
  final double safeTop;
  final Animation<double>? progress;
  Path? _outside;
  Size? _canvasSize;

  double get _phase {
    final value = progress?.value ?? 1;
    if (value == 1) return .7;
    // Единичная демонстрация проходит в полный размер и мягко
    // возвращается к статичному, хорошо различимому положению.
    if (value <= .74) return value / .74;
    return 1 - .3 * Motion.standard.transform((value - .74) / .26);
  }

  final Color primary, inverse, surface, scrim;
  final int number;
  final TourCue cue;

  @override
  void paint(Canvas canvas, Size size) {
    final silhouette = contour.path;
    if (_canvasSize != size) {
      _canvasSize = size;
      _outside = Path.combine(
        PathOperation.difference,
        Path()..addRect(Offset.zero & size),
        silhouette,
      );
    }
    final phase = _phase;
    final outside = _outside!;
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
      old.progress != progress ||
      old.cue != cue;
}
