import 'package:material_ui/material_ui.dart';

import 'motion.dart';

/// One owner for the app's sampled colors. MaterialApp's implicit AnimatedTheme
/// cannot settle a same-target flight just by changing its duration to zero.
/// Keep the Theme and its live Navigator child mounted throughout the flight.
class PaletteMotion extends StatefulWidget {
  const PaletteMotion({
    super.key,
    required this.target,
    required this.duration,
    required this.child,
  });

  final ThemeData target;
  final Duration duration;
  final Widget child;

  @override
  State<PaletteMotion> createState() => _PaletteMotionState();
}

class _PaletteMotionState extends State<PaletteMotion>
    with SingleTickerProviderStateMixin {
  late ThemeData _from = widget.target;
  late ThemeData _to = widget.target;
  late final _clock = AnimationController(
    vsync: this,
    value: 1,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_status);
  int _epoch = 0;
  int? _scheduled;
  bool _directPaint = false;

  // Use exact endpoint objects; ThemeData.lerp may allocate a subtly different
  // ThemeData even at t=1. Midflight reversals begin from the actual sample.
  ThemeData get _sample => switch (_clock.value) {
    <= 0 => _from,
    >= 1 => _to,
    final t => ThemeData.lerp(_from, _to, Motion.effects.transform(t)),
  };

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(PaletteMotion oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final visible = TickerMode.valuesOf(context).enabled;
    final quiet = !visible || widget.duration == Duration.zero;
    final target = widget.target;
    if (quiet) {
      if (_clock.isAnimating || _clock.value != 1 || _to != target) {
        _directPaint = true;
        _epoch++;
        _from = _to = target;
        _clock.value = 1;
        _finishPaint();
      }
      return;
    }
    if (_to == target) return;
    // Capture the last visible pose before replacing either endpoint. Calm
    // changes alone preserve a running color flight; Off always snaps above.
    _from = _sample;
    _to = target;
    _epoch++;
    _directPaint = true;
    if (_from == _to) {
      _clock.value = 1;
      _finishPaint();
      return;
    }
    _clock.duration = widget.duration;
    _clock.forward(from: 0);
  }

  void _status(AnimationStatus status) {
    if (status == AnimationStatus.completed) _finishPaint();
  }

  void _finishPaint() {
    if (!_directPaint || _scheduled == _epoch) return;
    final epoch = _epoch;
    _scheduled = epoch;
    // Keep direct paint on the exact final frame too. Changing duration back
    // on that frame would start a second local tint flight from the penultimate
    // sample. Clear after paint, without starting another ticker.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || epoch != _epoch || _clock.isAnimating) return;
      if (_directPaint) setState(() => _directPaint = false);
    });
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    child: widget.child,
    builder: (_, child) {
      final theme = _sample;
      return Theme(
        data: theme,
        child: DefaultSelectionStyle(
          selectionColor:
              theme.textSelectionTheme.selectionColor ??
              theme.colorScheme.primary.withValues(alpha: .4),
          cursorColor:
              theme.textSelectionTheme.cursorColor ?? theme.colorScheme.primary,
          child: PalettePaintScope(direct: _directPaint, child: child!),
        ),
      );
    },
  );
}
