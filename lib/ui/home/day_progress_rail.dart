import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/animation/tab_switcher.dart';

/// Тонкая линия над номерами пар. Позиция задаётся расписанием, а не
/// декоративными кадрами: ни пауза анимации, ни прокрутка не меняют время.
class DayProgressRail extends StatefulWidget {
  const DayProgressRail({
    super.key,
    required this.progress,
    required this.inLesson,
    required this.ink,
    required this.track,
  });

  final double progress;
  final bool inLesson;
  final Color ink;
  final Color track;

  @override
  State<DayProgressRail> createState() => _DayProgressRailState();
}

class _DayProgressRailState extends State<DayProgressRail>
    with TickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this, duration: Motion.wave);
  late final _change = AnimationController(vsync: this, value: 1)
    ..addStatusListener(_onChange);
  late final _repaint = Listenable.merge([_change, _phase]);
  late final AppLifecycleListener _lifecycle;
  ScrollPosition? _scroll;
  bool _onscreen = true, _checkPending = false, _first = true;
  bool _foreground = true, _enabled = false, _reduced = false;
  Offset _from = Offset.zero, _to = Offset.zero;

  Offset get _frame =>
      Offset.lerp(_from, _to, Motion.standard.transform(_change.value))!;

  @override
  void initState() {
    super.initState();
    final initial = WidgetsBinding.instance.lifecycleState;
    _foreground = initial == null || initial == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _foreground = state == AppLifecycleState.resumed;
        _sync();
      },
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _enabled =
        TickerMode.valuesOf(context).enabled &&
        TabWorkMode.activeOf(context) &&
        (ModalRoute.isCurrentOf(context) ?? true);
    _reduced = context.reduceMotion;
    final scroll = Scrollable.maybeOf(context)?.position;
    if (scroll != _scroll) {
      _scroll?.removeListener(_checkVisibility);
      _scroll = scroll?..addListener(_checkVisibility);
      _onscreen = scroll == null;
    }
    _checkVisibility();
    _sync();
  }

  @override
  void didUpdateWidget(DayProgressRail oldWidget) {
    super.didUpdateWidget(oldWidget);
    _reduced = context.reduceMotion;
    _checkVisibility();
    _sync();
  }

  // Даже если заголовок остался в scroll cache, невидимую линию не рисуем.
  void _checkVisibility() {
    if (_scroll == null || _checkPending) return;
    _checkPending = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkPending = false;
      if (!mounted) return;
      final box = context.findRenderObject();
      if (box is! RenderBox || !box.attached || !box.hasSize) return;
      final viewport = RenderAbstractViewport.maybeOf(box);
      if (viewport == null) return;
      final rect = MatrixUtils.transformRect(
        box.getTransformTo(viewport),
        box.paintBounds,
      );
      final visible = rect.overlaps(viewport.paintBounds);
      if (_onscreen != visible) {
        _onscreen = visible;
        _sync();
      }
    });
  }

  void _sync() {
    final active = _foreground && _enabled && _onscreen;
    final animate = active && !_reduced;
    final wave =
        animate &&
        Motion.level == 0 &&
        widget.inLesson &&
        widget.progress > 0 &&
        widget.progress < 1;
    final next = Offset(widget.progress.clamp(0, 1).toDouble(), wave ? 1 : 0);
    if (_first || !animate) {
      _first = false;
      _from = _to = next;
      _change.value = 1;
    } else if (next != _to) {
      _from = _frame;
      _to = next;
      _change.duration = Motion.medium;
      _change.forward(from: 0);
    }
    // При коротком перерыве не обрываем волну: она сначала выпрямляется.
    final traveling =
        animate && (wave || (_change.isAnimating && _from.dy > 0));
    if (traveling && !_phase.isAnimating) {
      _phase.repeat();
    } else if (!traveling && _phase.isAnimating) {
      _phase.stop();
    }
  }

  void _onChange(AnimationStatus status) {
    if (status == AnimationStatus.completed && _to.dy == 0) _phase.stop();
  }

  @override
  void dispose() {
    _scroll?.removeListener(_checkVisibility);
    _lifecycle.dispose();
    _change.dispose();
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: RepaintBoundary(
        key: const ValueKey('home-day-wave'),
        child: CustomPaint(
          painter: _RailPainter(this, widget.ink, widget.track),
          size: Size.infinite,
        ),
      ),
    ),
  );
}

class _RailPainter extends CustomPainter {
  _RailPainter(this.motion, this.ink, this.track)
    : super(repaint: motion._repaint);

  final _DayProgressRailState motion;
  final Color ink, track;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 5 || size.height < 2) return;
    final value = motion._frame;
    final y = size.height / 2;
    const inset = 1.5;
    final last = size.width - inset;
    final x = inset + (last - inset) * value.dx;
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    if (x + 4 < last) {
      canvas.drawLine(Offset(x + 4, y), Offset(last, y), paint..color = track);
    }
    final end = x - 3;
    if (end > inset) {
      paint.color = ink;
      final length = end - inset;
      // Огибающая гасит волну у начала и у метки текущего времени.
      final amp = math.min(2.15, y - 1) * value.dy;
      if (amp < .01 || length < 5) {
        canvas.drawLine(Offset(inset, y), Offset(end, y), paint);
      } else {
        const wavelength = 18.0;
        final phase = motion._phase.value * 2 * math.pi;
        final path = Path()..moveTo(inset, y);
        for (var dx = 2.0; dx < length; dx += 2) {
          final edge = (math.min(dx, length - dx) / 5).clamp(0.0, 1.0);
          path.lineTo(
            inset + dx,
            y + amp * edge * math.sin(dx * (2 * math.pi / wavelength) - phase),
          );
        }
        path.lineTo(end, y);
        canvas.drawPath(path, paint);
      }
    }
    // Короткая поперечная метка читается даже при выключенном движении.
    canvas.drawLine(Offset(x, y - 1.8), Offset(x, y + 1.8), paint..color = ink);
  }

  @override
  bool shouldRepaint(_RailPainter old) =>
      old.motion != motion || old.ink != ink || old.track != track;
}
