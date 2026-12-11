import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';
import 'tour_anchor.dart';
import 'tour_controller.dart';
import 'tour_steps.dart';

const _guideTrailingInset = 7.0;
const _guideTopEnd = 26.0;
const _guideBottomEnd = 37.0;

/// Панель тура занимает своё место над навигацией, не перекрывая экран.
class TourOverlay extends StatelessWidget {
  const TourOverlay({super.key, required this.controller});
  final TourController controller;

  @override
  Widget build(BuildContext context) {
    final step = controller.step;
    final busy = controller.busy;
    final done = controller.practiced;
    final count = '${controller.index + 1} из ${controller.count}';
    final cs = context.cs;
    final tt = context.tt;
    final ink = cs.onPrimaryContainer;
    final body = busy || step == null ? 'Ищем нужный элемент…' : step.body;
    final title = busy || step == null ? 'Тур по Journal' : step.title;
    final announcement =
        '$count. $title. $body${done ? ' Действие выполнено.' : ''}';
    final compact = MediaQuery.sizeOf(context).height < 420;
    final bodyMax = math.max(
      48.0,
      math.min(112.0, MediaQuery.sizeOf(context).height * .18),
    );

    final instruction = Semantics(
      key: busy || step == null ? null : ValueKey('tour-${step.target.id}'),
      liveRegion: true,
      label: announcement,
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: bodyMax),
        child: SingleChildScrollView(
          primary: false,
          padding: const JournalInsets.symmetric(vertical: 1),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: tt.titleLarge?.copyWith(
                  color: ink,
                  fontWeight: JournalType.heading,
                  height: 1.08,
                ),
              ),
              const SizedBox(height: 3),
              Text(body, style: tt.bodySmall?.copyWith(color: ink)),
            ],
          ),
        ),
      ),
    );

    final close = IconButton(
      key: const ValueKey('tour-close'),
      tooltip: 'Закрыть тур',
      style: IconButton.styleFrom(
        foregroundColor: ink,
        backgroundColor: ink.withValues(alpha: .07),
      ),
      onPressed: controller.close,
      icon: const Icon(Icons.close_rounded, size: 19),
    );
    final actions = Row(
      mainAxisSize: MainAxisSize.min,
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        IconButton(
          key: const ValueKey('tour-back'),
          tooltip: 'Назад в туре',
          style: IconButton.styleFrom(
            foregroundColor: ink,
            backgroundColor: ink.withValues(alpha: .09),
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadiusDirectional.only(
                topStart: Radius.circular(20),
                topEnd: Radius.circular(8),
                bottomStart: Radius.circular(20),
                bottomEnd: Radius.circular(8),
              ),
            ),
          ),
          onPressed: busy || controller.index == 0 ? null : controller.back,
          icon: const Icon(Icons.arrow_back_rounded, size: 19),
        ),
        const SizedBox(width: 3),
        Flexible(
          child: FilledButton(
            key: const ValueKey('tour-next'),
            style: FilledButton.styleFrom(
              foregroundColor: cs.onPrimary,
              backgroundColor: cs.primary,
              padding: const JournalInsets.symmetric(
                horizontal: 14,
                vertical: 8,
              ),
              minimumSize: const Size(48, 48),
              shape: const RoundedRectangleBorder(
                borderRadius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(8),
                  topEnd: Radius.circular(_guideTopEnd - _guideTrailingInset),
                  bottomStart: Radius.circular(8),
                  bottomEnd: Radius.circular(
                    _guideBottomEnd - _guideTrailingInset,
                  ),
                ),
              ),
            ),
            onPressed: busy ? null : controller.next,
            child: Text(
              controller.isLast
                  ? 'Готово'
                  : done
                  ? 'Далее'
                  : 'Пропустить',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      ],
    );

    final markColor = cs.tertiary;
    final markInk = cs.onTertiary;
    final icon = switch (step?.target) {
      TourTarget.dayCard => Icons.schedule_rounded,
      TourTarget.quickActions => Icons.star_outline_rounded,
      TourTarget.dayStrip => Icons.date_range_rounded,
      TourTarget.lessonOpen => Icons.subject_rounded,
      TourTarget.lessonHold => Icons.event_busy_rounded,
      TourTarget.taskOpen => Icons.task_alt_rounded,
      TourTarget.pullRefresh => Icons.refresh_rounded,
      TourTarget.tabs ||
      TourTarget.tabsEnd => Icons.dashboard_customize_outlined,
      TourTarget.settings => Icons.tune_rounded,
      null => Icons.auto_awesome_outlined,
    };
    final badge = ExcludeSemantics(
      child: SizedBox.square(
        dimension: 57,
        child: DecoratedBox(
          key: const ValueKey('tour-step-mark'),
          decoration: ShapeDecoration(
            color: markColor,
            shape: MaterialShapeBorder(shape: MaterialShapes.puffy),
          ),
          child: Center(
            child: TweenAnimationBuilder<double>(
              key: ValueKey(step?.target),
              duration: context.motion(Motion.short),
              curve: Motion.standard,
              tween: Tween(end: done ? 1 : 0),
              builder: (context, amount, child) => Transform.rotate(
                angle: done ? (1 - amount) * -.23 : 0,
                child: child,
              ),
              child: Icon(
                done ? Icons.done_rounded : icon,
                size: 23,
                color: markInk,
              ),
            ),
          ),
        ),
      ),
    );

    final progress = ExcludeSemantics(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 150),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: AlignmentDirectional.centerStart,
              child: Text(
                count,
                maxLines: 1,
                style: tt.labelSmall?.copyWith(color: ink),
              ),
            ),
            const SizedBox(height: 3),
            SizedBox(
              width: double.infinity,
              height: 5,
              child: _TourProgress(
                step: controller.index + (done ? 1 : .55),
                count: controller.count,
                color: ink,
              ),
            ),
          ],
        ),
      ),
    );

    const shape = RoundedRectangleBorder(
      borderRadius: BorderRadiusDirectional.only(
        topStart: Radius.circular(53),
        topEnd: Radius.circular(_guideTopEnd),
        bottomStart: Radius.circular(25),
        bottomEnd: Radius.circular(_guideBottomEnd),
      ),
    );
    return SafeArea(
      top: false,
      bottom: false,
      child: Align(
        heightFactor: 1,
        alignment: Alignment.center,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Padding(
            padding: const JournalInsets.fromLTRB(8, 4, 8, 5),
            child: Material(
              key: const ValueKey('tour-petal-tile'),
              color: cs.primaryContainer,
              shape: shape,
              clipBehavior: Clip.antiAlias,
              child: CustomPaint(
                painter: _TourPetalPainter(
                  petal: cs.tertiaryContainer,
                  rtl: Directionality.of(context) == TextDirection.rtl,
                ),
                child: LayoutBuilder(
                  builder: (context, box) {
                    final ph = compact && box.maxWidth >= 470;
                    final largeText =
                        MediaQuery.textScalerOf(context).scale(16) >= 24;
                    return Padding(
                      padding: const EdgeInsetsDirectional.fromSTEB(
                        15,
                        8,
                        _guideTrailingInset,
                        _guideTrailingInset,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const JournalInsets.only(top: 3),
                                child: badge,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Padding(
                                  padding: const JournalInsets.only(top: 6),
                                  child: instruction,
                                ),
                              ),
                              close,
                              if (ph) ...[
                                const SizedBox(width: 4),
                                SizedBox(
                                  width: box.maxWidth * .38,
                                  child: actions,
                                ),
                              ],
                            ],
                          ),
                          if (!ph) ...[
                            const SizedBox(height: 4),
                            Row(
                              children: [
                                SizedBox(
                                  width: math.min(
                                    largeText ? 64.0 : 150.0,
                                    box.maxWidth * .31,
                                  ),
                                  child: progress,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: actions,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Внутренние цветовые пятна под лежащим поверх содержимым. Обводки,
/// тени и отдельной поверхности за плиткой нет.
class _TourPetalPainter extends CustomPainter {
  const _TourPetalPainter({required this.petal, required this.rtl});

  final Color petal;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    if (rtl) {
      canvas.save();
      canvas.translate(w, 0);
      canvas.scale(-1, 1);
    }
    final main = Path()
      ..moveTo(0, 0)
      ..lineTo(w * .25, 0)
      ..cubicTo(w * .34, h * .09, w * .355, h * .24, w * .25, h * .41)
      ..cubicTo(w * .18, h * .52, w * .205, h * .66, w * .19, h * .77)
      ..cubicTo(w * .175, h * .90, w * .139, h * .96, w * .09, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(main, Paint()..color = petal);

    final accent = Path()
      ..moveTo(w, h * .66)
      ..cubicTo(w * .92, h * .645, w * .85, h * .71, w * .835, h * .84)
      ..cubicTo(w * .82, h * .93, w * .85, h * .97, w * .86, h)
      ..lineTo(w, h)
      ..close();
    canvas.drawPath(accent, Paint()..color = petal.withValues(alpha: .45));
    if (rtl) canvas.restore();
  }

  @override
  bool shouldRepaint(_TourPetalPainter oldDelegate) =>
      oldDelegate.petal != petal || oldDelegate.rtl != rtl;
}

/// Цвет и ширина капсул передают шаг, не сдвигая инструкцию и кнопки.
class _TourProgress extends StatelessWidget {
  const _TourProgress({
    required this.step,
    required this.count,
    required this.color,
  });

  final double step;
  final int count;
  final Color color;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
    tween: Tween(end: step),
    duration: context.motion(Motion.medium),
    curve: Motion.standard,
    builder: (context, value, _) => CustomPaint(
      painter: _TourProgressPainter(
        value: value,
        count: count,
        color: color,
        rtl: Directionality.of(context) == TextDirection.rtl,
      ),
    ),
  );
}

class _TourProgressPainter extends CustomPainter {
  const _TourProgressPainter({
    required this.value,
    required this.count,
    required this.color,
    required this.rtl,
  });

  final double value;
  final int count;
  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    if (count < 1 || size.isEmpty) return;
    final unit = (size.width / count).clamp(0.0, 19.0);
    final gap = math.min(4.0, unit / 4);
    final paint = Paint()..isAntiAlias = true;
    for (var i = 0; i < count; i++) {
      final progress = (value - i).clamp(0.0, 1.0);
      final width = (unit - gap) * (.58 + .42 * progress);
      final start = i * unit;
      final x = rtl ? size.width - start - width : start;
      final height = 1.7 + 3.3 * progress;
      paint.color = color.withValues(alpha: .24 + .66 * progress);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, (size.height - height) / 2, width, height),
          const Radius.circular(3),
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_TourProgressPainter old) =>
      value != old.value ||
      count != old.count ||
      color != old.color ||
      rtl != old.rtl;
}

/// Единственная подсветка: тонкий контур реальной цели, без затемнения,
/// пульса, перехвата касаний, копий экрана или демонстрационного пальца.
class TourHighlight extends StatefulWidget {
  const TourHighlight({super.key, required this.target, required this.anchors});

  final TourTarget? target;
  final TourAnchors anchors;

  @override
  State<TourHighlight> createState() => _TourHighlightState();
}

class _TourHighlightState extends State<TourHighlight> {
  final _surface = GlobalKey();
  TourTarget? _measured;
  Rect? _bounds;
  Path? _path;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  void _track(Duration _) {
    if (!mounted) return;
    final target = widget.target;
    final surface = _surface.currentContext?.findRenderObject();
    final rect = target != null && surface is RenderBox && surface.hasSize
        ? widget.anchors.rectFor(target, surface)
        : null;
    if (_measured != target || _bounds != rect) {
      final contour = rect == null
          ? null
          : widget.anchors.contourFor(target!, surface! as RenderBox);
      setState(() {
        _measured = target;
        _bounds = rect;
        _path =
            contour?.path ??
            (rect == null
                ? null
                : (Path()..addRRect(
                    RRect.fromRectAndRadius(
                      rect.deflate(2),
                      const Radius.circular(12),
                    ),
                  )));
      });
    }
    // Измеряем только во время реальных кадров (скролл, поворот, смена темы).
    WidgetsBinding.instance.addPostFrameCallback(_track);
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: CustomPaint(
        key: _surface,
        painter: _GuideOutline(
          path: _measured == widget.target ? _path : null,
          primary: context.cs.primary,
          surface: context.cs.surface,
        ),
      ),
    ),
  );
}

class _GuideOutline extends CustomPainter {
  const _GuideOutline({
    required this.path,
    required this.primary,
    required this.surface,
  });
  final Path? path;
  final Color primary, surface;

  @override
  void paint(Canvas canvas, Size size) {
    if (path case final shape?) {
      canvas.save();
      canvas.clipRect(Offset.zero & size);
      canvas.drawPath(
        shape,
        Paint()
          ..color = surface
          ..style = PaintingStyle.stroke
          ..strokeWidth = 4,
      );
      canvas.drawPath(
        shape,
        Paint()
          ..color = primary
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2,
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_GuideOutline old) =>
      old.path != path || old.primary != primary || old.surface != surface;
}
