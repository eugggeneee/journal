import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Геометрия закреплена: фазу волны рисуем без сборки и раскладки дерева.
class StartProgress extends StatefulWidget {
  const StartProgress({super.key, required this.index, required this.count});
  final int index;
  final int count;

  @override
  State<StartProgress> createState() => _StartProgressState();
}

class _StartProgressState extends State<StartProgress>
    with TickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);
  late final _step = AnimationController(vsync: this, value: 1);
  late final _repaint = Listenable.merge([_phase, _step]);
  late final AppLifecycleListener _lifecycle;
  late List<double> _fromEnvelope = List.generate(
    widget.count,
    (i) => i == widget.index ? 1.0 : 0.0,
  );
  late List<double> _fromFilled = List.generate(
    widget.count,
    (i) => i <= widget.index ? 1.0 : 0.0,
  );
  bool _enabled = false;
  bool _appActive =
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
      AppLifecycleState.resumed;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: _onState);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(StartProgress oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
    if (widget.index == oldWidget.index && widget.count == oldWidget.count)
      return;
    final t = Motion.effects.transform(_step.value);
    double sample(List<double> from, int i, bool target) => i < from.length
        ? from[i] * (1 - t) + (target ? t : 0)
        : (target ? 1 : 0);
    _fromEnvelope = List.generate(
      widget.count,
      (i) => sample(_fromEnvelope, i, i == oldWidget.index),
    );
    _fromFilled = List.generate(
      widget.count,
      (i) => sample(_fromFilled, i, i <= oldWidget.index),
    );
    final duration = context.motion(Motion.medium);
    if (_enabled && duration != Duration.zero) {
      _step.duration = duration;
      _step.forward(from: 0);
    } else {
      _step.value = 1;
    }
  }

  void _onState(AppLifecycleState state) {
    final active = state == AppLifecycleState.resumed;
    if (active == _appActive) return;
    setState(() {
      _appActive = active;
      _syncMotion();
    });
  }

  void _syncMotion() {
    _enabled =
        _appActive &&
        TickerMode.valuesOf(context).enabled &&
        context.motion(Motion.medium) != Duration.zero;
    if (_enabled) {
      if (!_phase.isAnimating) {
        _phase.repeat(period: const Duration(milliseconds: 2200));
      }
    } else {
      _phase.stop();
      _step.value = 1;
    }
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _phase.dispose();
    _step.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Semantics(
      key: const ValueKey('start-progress'),
      label: 'Шаг ${widget.index + 1} из ${widget.count}',
      excludeSemantics: true,
      child: RepaintBoundary(
        child: SizedBox(
          width: double.infinity,
          height: 18,
          child: CustomPaint(
            key: const ValueKey('start-progress-ribbon'),
            painter: _StepRibbon(
              primary: cs.primary,
              muted: cs.outlineVariant,
              bed: cs.primaryContainer,
              index: widget.index,
              fromEnvelope: _fromEnvelope,
              fromFilled: _fromFilled,
              count: widget.count,
              step: _step,
              phase: _phase,
              live: _enabled,
              amplitudeScale: Motion.level == 1 ? .55 : 1,
              repaint: _repaint,
            ),
          ),
        ),
      ),
    );
  }
}

class _StepRibbon extends CustomPainter {
  _StepRibbon({
    required this.primary,
    required this.muted,
    required this.bed,
    required this.index,
    required this.fromEnvelope,
    required this.fromFilled,
    required this.count,
    required this.step,
    required this.phase,
    required this.live,
    required this.amplitudeScale,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Color primary;
  final Color muted;
  final Color bed;
  final int index;
  final List<double> fromEnvelope, fromFilled;
  final int count;
  final Animation<double> step;
  final Animation<double> phase;
  final bool live;
  final double amplitudeScale;

  @override
  void paint(Canvas canvas, Size size) {
    final gap = math.min(8.0, size.width / (count * 4));
    final width = (size.width - gap * (count - 1)) / count;
    if (width <= 0) return;
    final progress = Motion.effects.transform(step.value);
    final center = size.height / 2;
    final ink = Paint();
    for (var i = 0; i < count; i++) {
      final x = i * (width + gap);
      final envelope =
          fromEnvelope[i] * (1 - progress) + (i == index ? progress : 0);
      final filled =
          fromFilled[i] * (1 - progress) + (i <= index ? progress : 0);
      final fill = Color.lerp(muted, primary, filled)!;
      final base = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, center - 2, width, 4),
        const Radius.circular(2),
      );
      if (envelope <= 0 || width < 9) {
        canvas.drawRRect(base, ink..color = fill);
        continue;
      }

      // Taper both ends so the wave travels without jumping between segments.
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(x, 0, width, size.height),
          Radius.circular(center),
        ),
        ink..color = bed.withValues(alpha: envelope),
      );
      final stroke = 4 + 2 * envelope;
      final left = x + stroke / 2;
      final usable = width - stroke;
      final cycles = (usable / 20).round().clamp(1, 7);
      final amplitude = math.min(4.0, usable / 8) * envelope * amplitudeScale;
      final shift = live ? math.pi * 2 * phase.value : 0.0;
      final points = math.max(20, cycles * 16);
      final path = Path()..moveTo(left, center);
      for (var n = 1; n <= points; n++) {
        final u = n / points;
        final taper = math.sin(u * math.pi);
        path.lineTo(
          left + usable * u,
          center -
              amplitude * taper * math.sin(math.pi * 2 * cycles * u - shift),
        );
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..color = fill,
      );
    }
  }

  @override
  bool shouldRepaint(_StepRibbon old) =>
      old.primary != primary ||
      old.muted != muted ||
      old.bed != bed ||
      old.index != index ||
      old.fromEnvelope != fromEnvelope ||
      old.fromFilled != fromFilled ||
      old.count != count ||
      old.live != live ||
      old.amplitudeScale != amplitudeScale ||
      old.step != step ||
      old.phase != phase;
}
