import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/motion.dart';
import '../kit/foundation/journal_theme.dart';

/// Геометрия закреплена: фазу волны рисуем без сборки и раскладки дерева.
class StartProgress extends StatefulWidget {
  const StartProgress({super.key, required this.index, required this.count})
    : assert(count > 0),
      assert(index >= 0 && index < count);
  final int index;
  final int count;

  @override
  State<StartProgress> createState() => _StartProgressState();
}

class _StartProgressState extends State<StartProgress>
    with TickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this, duration: Motion.wave);
  late final _step = AnimationController(vsync: this, value: 1);
  late final _repaint = Listenable.merge([_phase, _step]);
  late final AppLifecycleListener _lifecycle;
  late List<_RibbonTrack> _tracks = _atRest();
  List<_RibbonTrack> _atRest() => List.generate(
    widget.count,
    (i) =>
        _RibbonTrack.rest(active: i == widget.index, filled: i <= widget.index),
    growable: false,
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
    if (widget.count != oldWidget.count || !_enabled) {
      _tracks = _atRest();
      _step.value = 1;
      return;
    }
    if (widget.index == oldWidget.index) return;
    if (!_phase.isAnimating) _phase.forward(from: 0);
    final duration = context.motion(Motion.medium);
    if (_enabled && duration != Duration.zero) {
      // Снимаем и положение, и скорость именно с нарисованной волны.
      // При быстром «назад» ни один промежуточный сегмент не исчезает.
      final previous =
          _step.duration?.inMicroseconds ?? duration.inMicroseconds;
      final rate = duration.inMicroseconds / previous;
      _tracks = List.generate(
        widget.count,
        (i) => _tracks[i].toward(
          active: i == widget.index,
          filled: i <= widget.index,
          time: _step.value,
          rate: rate,
        ),
        growable: false,
      );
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
    final wasEnabled = _enabled;
    _enabled =
        _appActive &&
        !MediaQuery.accessibleNavigationOf(context) &&
        TickerMode.valuesOf(context).enabled &&
        context.motion(Motion.medium) != Duration.zero;
    if (!_enabled) {
      _phase.value = 0;
      _step.value = 1;
    } else if (!wasEnabled) {
      // Один проход на вход. Пересборка страницы не будит ленту.
      _phase.forward(from: 0);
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
              tracks: _tracks,
              rtl: Directionality.of(context) == TextDirection.rtl,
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

// Кубическая кривая с нулевой скоростью на финише. Все контрольные
// точки в [0, 1]: ни цвет, ни прозрачность не требуют отсечения на кадре.
class _RibbonValue {
  const _RibbonValue(this.start, this.control, this.end);
  final double start, control, end;

  double at(double t) {
    if (t <= 0) return start;
    if (t >= 1 || (start == control && control == end)) return end;
    final q = 1 - t;
    return q * q * q * start +
        3 * q * q * t * control +
        t * t * (3 - 2 * t) * end;
  }

  _RibbonValue toward(double end, double t, double rate) {
    final q = 1 - t;
    final value = at(t);
    final slope = q * q * (control - start) + 2 * q * t * (this.end - control);
    return _RibbonValue(value, (value + slope * rate).clamp(0, 1), end);
  }
}

class _RibbonTrack {
  const _RibbonTrack(this.wave, this.ink);
  final _RibbonValue wave, ink;
  static const _off = _RibbonValue(0, 0, 0);
  static const _on = _RibbonValue(1, 1, 1);

  factory _RibbonTrack.rest({required bool active, required bool filled}) =>
      _RibbonTrack(active ? _on : _off, filled ? _on : _off);

  _RibbonTrack toward({
    required bool active,
    required bool filled,
    required double time,
    required double rate,
  }) => _RibbonTrack(
    wave.toward(active ? 1 : 0, time, rate),
    ink.toward(filled ? 1 : 0, time, rate),
  );
}

class _StepRibbon extends CustomPainter {
  _StepRibbon({
    required this.primary,
    required this.muted,
    required this.bed,
    required this.tracks,
    required this.rtl,
    required this.step,
    required this.phase,
    required this.live,
    required this.amplitudeScale,
    required Listenable repaint,
  }) : super(repaint: repaint);

  final Color primary;
  final Color muted;
  final Color bed;
  final List<_RibbonTrack> tracks;
  final bool rtl;
  final Animation<double> step;
  final Animation<double> phase;
  final bool live;
  final double amplitudeScale;

  @override
  void paint(Canvas canvas, Size size) {
    final count = tracks.length;
    final gap = math.min(8.0, size.width / (count * 4));
    final width = (size.width - gap * (count - 1)) / count;
    if (width <= 0) return;
    final progress = step.value;
    if (rtl) {
      canvas.save();
      canvas.translate(size.width, 0);
      canvas.scale(-1, 1);
    }
    final center = size.height / 2;
    final ink = Paint();
    for (var i = 0; i < count; i++) {
      final x = i * (width + gap);
      final track = tracks[i];
      final envelope = track.wave.at(progress);
      final fill = Color.lerp(muted, primary, track.ink.at(progress))!;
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
      final p = phase.value;
      final shift = live && p < 1 ? math.pi * 2 * p * p * (3 - 2 * p) : 0.0;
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
    if (rtl) canvas.restore();
  }

  @override
  bool shouldRepaint(_StepRibbon old) =>
      old.primary != primary ||
      old.muted != muted ||
      old.bed != bed ||
      old.tracks != tracks ||
      old.rtl != rtl ||
      old.live != live ||
      old.amplitudeScale != amplitudeScale ||
      old.step != step ||
      old.phase != phase;
}
