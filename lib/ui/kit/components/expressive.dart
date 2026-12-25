import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/motion.dart';
import '../animation/tab_switcher.dart';
import '../foundation/journal_theme.dart';
import 'shapes.dart';

/// Connected options: neutral joined cells; selection detaches as a soft tonal pill.
class ExpressiveSwitch<T> extends StatefulWidget {
  const ExpressiveSwitch({
    super.key,
    required this.segments,
    required this.value,
    required this.onChanged,
    this.minimumHeight = JournalLayout.touchTarget,
    this.segmentKeys = const {},
    this.segmentLabels = const {},
  });

  final List<ButtonSegment<T>> segments;
  final T value;
  final ValueChanged<T> onChanged;
  final double minimumHeight;
  final Map<T, Key> segmentKeys;
  final Map<T, String> segmentLabels;

  @override
  State<ExpressiveSwitch<T>> createState() => _ExpressiveSwitchState<T>();
}

class _ExpressiveSwitchState<T> extends State<ExpressiveSwitch<T>>
    with TickerProviderStateMixin {
  final Map<T, AnimationController> _press = {};
  final Set<T> _held = {};
  List<ButtonSegment<T>> get segments => widget.segments;
  T get value => widget.value;
  ValueChanged<T> get onChanged => widget.onChanged;
  double get minimumHeight => widget.minimumHeight;
  Map<T, Key> get segmentKeys => widget.segmentKeys;
  Map<T, String> get segmentLabels => widget.segmentLabels;

  @override
  void initState() {
    super.initState();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ExpressiveSwitch<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final current = segments.map((item) => item.value).toSet();
    for (final key in _press.keys.toList()) {
      if (!current.contains(key)) {
        _press.remove(key)?.dispose();
        _held.remove(key);
      }
    }
    for (final key in current) {
      _press.putIfAbsent(
        key,
        () => AnimationController.unbounded(vsync: this)..addListener(_tick),
      );
    }
  }

  void _tick() {
    if (mounted) setState(() {});
  }

  bool get _visible =>
      TickerMode.valuesOf(context).enabled &&
      TabWorkMode.activeOf(context) &&
      (ModalRoute.isCurrentOf(context) ?? true);

  void _highlight(T key, bool pressed) {
    final controller = _press[key];
    if (controller == null) return;
    if (!_visible) {
      _held.remove(key);
      controller.stop();
      controller.value = 0;
      return;
    }
    if (pressed) {
      _held.add(key);
    } else {
      _held.remove(key);
    }
    if (context.reduceMotion) {
      controller.stop();
      controller.value = pressed ? 1 : 0;
    } else {
      Motion.springTo(controller, pressed ? 1 : 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_visible) _held.clear();
    if (context.reduceMotion || !_visible) {
      for (final entry in _press.entries) {
        entry.value.stop();
        entry.value.value = _held.contains(entry.key) ? 1 : 0;
      }
    }
  }

  @override
  void dispose() {
    for (final controller in _press.values) {
      controller.dispose();
    }
    super.dispose();
  }

  double _amount(T value) =>
      (context.reduceMotion
              ? (_held.contains(value) ? 1.0 : 0.0)
              : _press[value]!.value)
          .clamp(0.0, 1.0)
          .toDouble();

  double? _minimumWidth(ButtonSegment<T> item, BuildContext context) {
    final label = item.label;
    if (label != null && (label is! Text || label.data == null)) return null;
    final icon = item.icon;
    if (icon != null && icon is! Icon) return null;
    final text = label as Text?;
    final painter = TextPainter(
      text: TextSpan(
        text: text?.data ?? '',
        style: context.tt.labelLarge!.merge(text?.style),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    final iconWidth = icon is Icon ? (icon.size ?? 18) : 0.0;
    // Keep an extra two pixels to avoid glyph rounding at the width boundary.
    return math.max(
      JournalLayout.touchTarget,
      width + iconWidth + (iconWidth > 0 && text != null ? 4 : 0) + 14,
    );
  }

  List<double> _widths(List<double> minimum, double total) {
    final remaining = List<int>.generate(minimum.length, (i) => i);
    final baseline = List<double>.filled(minimum.length, 0);
    var space = total;
    // Water-fill baseline widths. Equal dimensions whenever natural labels fit.
    while (remaining.isNotEmpty) {
      final average = space / remaining.length;
      final fixed = remaining.where((i) => minimum[i] > average).toList();
      if (fixed.isEmpty) {
        for (final i in remaining) {
          baseline[i] = average;
        }
        break;
      }
      for (final i in fixed) {
        baseline[i] = minimum[i];
        space -= minimum[i];
        remaining.remove(i);
      }
    }
    final desired = List<double>.generate(
      minimum.length,
      (i) => baseline[i] * .15 * _amount(segments[i].value),
    );
    final available = List<double>.generate(
      minimum.length,
      (i) => (baseline[i] - minimum[i]) * (1 - _amount(segments[i].value)),
    );
    final requested = desired.fold(0.0, (a, b) => a + b);
    final room = available.fold(0.0, (a, b) => a + b);
    final shift = math.min(requested, room);
    if (shift <= 0 || requested <= 0 || room <= 0) return baseline;
    return List<double>.generate(
      minimum.length,
      (i) =>
          baseline[i] +
          shift * desired[i] / requested -
          shift * available[i] / room,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final selectedTone = navigationTone(cs);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final natural = segments
            .map((item) => _minimumWidth(item, context))
            .toList();
        final total =
            box.maxWidth - JournalLayout.groupGap * (segments.length - 1);
        final known = natural.every((width) => width != null);
        final minimum = known ? natural.cast<double>() : <double>[];
        final vertical =
            total < JournalLayout.touchTarget * segments.length ||
            (known && minimum.fold(0.0, (a, b) => a + b) > total) ||
            (!known &&
                box.maxWidth / scale < 76 * segments.length &&
                scale > 1.15);
        final widths = known && !vertical ? _widths(minimum, total) : null;
        final children = <Widget>[
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0)
              SizedBox(
                width: vertical ? 0 : JournalLayout.groupGap,
                height: vertical ? JournalLayout.groupGap : 0,
              ),
            Builder(
              builder: (context) {
                final item = segments[i];
                final selected = item.value == value;
                const outer = Radius.circular(100);
                const inner = Radius.circular(JournalLayout.shapeM);
                final leading = i == 0 ? outer : inner;
                final trailing = i == segments.length - 1 ? outer : inner;
                final joined = vertical
                    ? BorderRadius.vertical(top: leading, bottom: trailing)
                    : BorderRadiusDirectional.only(
                        topStart: leading,
                        bottomStart: leading,
                        topEnd: trailing,
                        bottomEnd: trailing,
                      ).resolve(Directionality.of(context));
                Widget button = SpringSelection(
                  selected: selected,
                  builder: (context, spatial, amount) {
                    // Switch ink at the contrast crossover, never interpolate
                    // two opposite foreground/background pairs through gray.
                    final bg = Color.lerp(
                      cs.surfaceContainer,
                      selectedTone.bg,
                      amount,
                    )!;
                    final luminance = bg.computeLuminance() + .05;
                    double contrast(Color color) {
                      final other = color.computeLuminance() + .05;
                      return math.max(luminance, other) /
                          math.min(luminance, other);
                    }

                    final preferred = amount >= .5
                        ? selectedTone.fg
                        : cs.onSurfaceVariant;
                    final fg = contrast(preferred) >= 4.5
                        ? preferred
                        : onColorFor(bg);
                    final shape = BorderRadius.lerp(
                      BorderRadius.lerp(
                        joined,
                        BorderRadius.circular(100),
                        spatial.clamp(0.0, 1.0).toDouble(),
                      ),
                      BorderRadius.circular(16),
                      _amount(item.value),
                    )!;
                    final content = Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 0,
                      children: [
                        if (item.icon != null)
                          IconTheme.merge(
                            data: IconThemeData(color: fg, size: 18),
                            child: item.icon!,
                          ),
                        if (item.label != null)
                          if (segmentLabels.containsKey(item.value))
                            ExcludeSemantics(child: item.label!)
                          else
                            item.label!,
                      ],
                    );
                    return Container(
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(color: bg, borderRadius: shape),
                      child: Material(
                        type: MaterialType.transparency,
                        child: InkWell(
                          onTap: item.enabled
                              ? () {
                                  if (!selected) {
                                    Haptics.selection();
                                    onChanged(item.value);
                                  }
                                }
                              : null,
                          borderRadius: shape,
                          onHighlightChanged: item.enabled
                              ? (pressed) => _highlight(item.value, pressed)
                              : null,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight: minimumHeight,
                            ),
                            child: Padding(
                              padding: const JournalInsets.symmetric(
                                horizontal: 6,
                                vertical: 6,
                              ),
                              child: Center(
                                child: DefaultTextStyle(
                                  textAlign: TextAlign.center,
                                  style: context.tt.labelLarge!.copyWith(
                                    color: fg,
                                  ),
                                  child: content,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                );
                if (item.tooltip case final tooltip?) {
                  button = Tooltip(message: tooltip, child: button);
                }
                return Semantics(
                  key: segmentKeys[item.value],
                  label: segmentLabels[item.value],
                  button: true,
                  enabled: item.enabled,
                  selected: selected,
                  inMutuallyExclusiveGroup: true,
                  child: button,
                );
              },
            ),
          ],
        ];
        return FocusTraversalGroup(
          child: vertical
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                )
              : Row(
                  children: [
                    for (final (index, child) in children.indexed)
                      if (index.isEven)
                        if (widths != null)
                          SizedBox(width: widths[index ~/ 2], child: child)
                        else
                          Expanded(child: child)
                      else
                        child,
                  ],
                ),
        );
      },
    );
  }
}

/// One motif across day, grade goal, semester and onboarding. No infinite ticker.
class ExpressiveProgress extends StatelessWidget {
  const ExpressiveProgress({
    super.key,
    required this.value,
    this.color,
    this.trackColor,
    this.height = 14,
    this.semanticLabel,
  });

  final double value;
  final Color? color;
  final Color? trackColor;
  final double height;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final progress = value.isFinite ? value.clamp(0.0, 1.0).toDouble() : 0.0;
    return Semantics(
      label: semanticLabel,
      value: '${(100 * progress).round()}%',
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: progress),
        duration: context.motion(Motion.long),
        curve: Motion.effects,
        builder: (context, amount, _) => CustomPaint(
          size: Size(double.infinity, height),
          painter: _ProgressWave(
            amount,
            color ?? context.cs.primary,
            trackColor ?? context.cs.surfaceContainerHighest,
          ),
        ),
      ),
    );
  }
}

class _ProgressWave extends CustomPainter {
  const _ProgressWave(this.value, this.fill, this.track);
  final double value;
  final Color fill, track;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width < 5 || size.height < 5) return;
    final y = size.height / 2;
    final paint = Paint()
      ..color = track
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    canvas.drawLine(Offset(2, y), Offset(size.width - 2, y), paint);
    if (value <= 0) return;
    final amplitude = math.min(3.0, y - 2);
    final end = 2 + (size.width - 4) * value;
    double wave(double x) => y - amplitude * math.sin((x - 2) * math.pi / 8);
    final p = Path()..moveTo(2, y);
    for (double x = 3; x < end; x++) {
      p.lineTo(x, wave(x));
    }
    p.lineTo(end, wave(end));
    canvas.drawPath(p, paint..color = fill);
  }

  @override
  bool shouldRepaint(_ProgressWave oldDelegate) =>
      value != oldDelegate.value ||
      fill != oldDelegate.fill ||
      track != oldDelegate.track;
}

/// A borderless surface integrated into the viewport. The parent owns scrolling.
class ExpressiveState extends StatelessWidget {
  const ExpressiveState({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    this.eyebrow,
    this.highlighted = false,
    this.startAligned = false,
    this.tonalBackground = false,
    this.shape = JournalShape.clover,
  });

  final IconData icon;
  final String title, message;
  final String? eyebrow;
  final Widget? action;
  final JournalShape shape;
  final bool highlighted, startAligned, tonalBackground;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final textAlign = startAligned ? TextAlign.start : TextAlign.center;
    const radius = BorderRadius.vertical(
      top: Radius.circular(JournalLayout.heroRadius),
    );
    final marker = tonalBackground
        ? cs.primary
        : highlighted
        ? cs.primaryContainer
        : cs.surfaceContainerHighest;
    final markerInk = tonalBackground
        ? cs.onPrimary
        : highlighted
        ? cs.onPrimaryContainer
        : cs.onSurfaceVariant;
    final titleInk = tonalBackground ? cs.onPrimaryContainer : cs.onSurface;
    final bodyInk = tonalBackground
        ? cs.onPrimaryContainer
        : cs.onSurfaceVariant;
    return SizedBox(
      width: double.infinity,
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: tonalBackground ? cs.primaryContainer : cs.surfaceContainerLow,
          child: Stack(
            children: [
              if (startAligned)
                PositionedDirectional(
                  top: -50,
                  end: -34,
                  child: IgnorePointer(
                    child: Container(
                      width: 184,
                      height: 184,
                      decoration: ShapeDecoration(
                        color: tonalBackground
                            ? cs.primary.withValues(alpha: .14)
                            : markerInk.withValues(alpha: .07),
                        shape: expressiveShape(shape),
                      ),
                    ),
                  ),
                ),
              Padding(
                padding: const JournalInsets.fromLTRB(20, 32, 20, 24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: startAligned
                      ? CrossAxisAlignment.start
                      : CrossAxisAlignment.center,
                  children: [
                    Container(
                      width: startAligned ? 64 : 104,
                      height: startAligned ? 64 : 104,
                      alignment: Alignment.center,
                      decoration: ShapeDecoration(
                        color: marker,
                        shape: expressiveShape(shape),
                      ),
                      child: Icon(
                        icon,
                        size: startAligned ? 30 : 43,
                        color: markerInk,
                      ),
                    ),
                    const SizedBox(height: 24),
                    if (eyebrow != null) ...[
                      Text(
                        eyebrow!,
                        textAlign: textAlign,
                        style: context.tt.labelMedium?.copyWith(color: bodyInk),
                      ),
                      const SizedBox(height: 8),
                    ],
                    Semantics(
                      header: true,
                      child: Text(
                        title,
                        textAlign: textAlign,
                        style: context.tt.displaySmall?.copyWith(
                          color: titleInk,
                        ),
                      ),
                    ),
                    if (message.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        message,
                        textAlign: textAlign,
                        style: context.tt.bodyLarge?.copyWith(color: bodyInk),
                      ),
                    ],
                    if (action != null) ...[
                      const SizedBox(height: 24),
                      action!,
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
