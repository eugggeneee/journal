import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/connected_band.dart';
import '../animation/physical_motion.dart';
import '../animation/motion.dart';
import '../animation/reveal.dart';
import '../foundation/journal_theme.dart';
import 'shapes.dart';
import 'artwork_patterns.dart';
import '../foundation/journal_artwork.dart';

/// Connected options: neutral joined cells; selection detaches as a soft tonal pill.
class ExpressiveSwitch<T> extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final cs = context.cs;
    final selectedTone = navigationTone(cs);
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
        final vertical =
            box.maxWidth / scale < 76 * segments.length && scale > 1.15;
        final children = <Widget>[
          for (var i = 0; i < segments.length; i++) ...[
            if (i > 0)
              SizedBox(
                width: vertical ? 0 : JournalLayout.groupGap,
                height: vertical ? JournalLayout.groupGap : 0,
              ),
            Builder(
              key: ValueKey(segments[i].value),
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
                final target = selected ? 1.0 : 0.0;
                Widget button = MotionValue(
                  target: target,
                  speed: MotionSpeed.fast,
                  domain: MotionDomain.effects,
                  builder: (context, amount, _) {
                    // Switch ink at the contrast crossover, never interpolate
                    // two opposite foreground/background pairs through gray.
                    final bg = Color.lerp(
                      item.enabled
                          ? cs.surfaceContainer
                          : cs.surfaceContainerLow,
                      item.enabled
                          ? selectedTone.bg
                          : cs.surfaceContainerHighest,
                      amount.clamp(0.0, 1.0).toDouble(),
                    )!;
                    final luminance = bg.computeLuminance() + .05;
                    double contrast(Color color) {
                      final other = color.computeLuminance() + .05;
                      return math.max(luminance, other) /
                          math.min(luminance, other);
                    }

                    final preferred = item.enabled && amount >= .5
                        ? selectedTone.fg
                        : cs.onSurfaceVariant;
                    final fg = contrast(preferred) >= 4.5
                        ? preferred
                        : onColorFor(bg);
                    // Чем меньше запас контраста, тем слабее тонировка.
                    // Рассчитываем её один раз для текущей пары цветов,
                    // без скачка при пересечении порога во время нажатия.
                    final tint =
                        .075 * ((contrast(fg) - 4.5) / 2.5).clamp(0.0, 1.0);
                    final content = Wrap(
                      alignment: WrapAlignment.center,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 4,
                      runSpacing: 0,
                      children: [
                        if (item.icon != null)
                          IconTheme.merge(
                            data: IconThemeData(color: fg, size: 18),
                            child: _SegmentIcon(
                              selection: amount,
                              child: item.icon!,
                            ),
                          ),
                        if (item.label != null)
                          if (segmentLabels.containsKey(item.value))
                            ExcludeSemantics(child: item.label!)
                          else
                            item.label!,
                      ],
                    );
                    return MotionValue(
                      target: target,
                      speed: MotionSpeed.standard,
                      builder: (context, geometry, _) {
                        // Geometry may settle a little beyond its target; ink
                        // never overshoots, so the pair stays contrast-safe.
                        final shape = BorderRadius.lerp(
                          joined,
                          BorderRadius.circular(100),
                          geometry.clamp(-.04, 1.04).toDouble(),
                        )!;
                        final active =
                            MotionPolicy.levelOf(context) == 0 &&
                            !context.reduceMotion;
                        return PressScale.contour(
                          enabled: item.enabled,
                          builder: (context, pressure, child) {
                            final (start, end) = ConnectedBand.edgesOf(
                              context,
                              i,
                            );
                            final flex = active
                                ? 4 * amount * (1 - amount)
                                : 0.0;
                            final contour = ContactInk.corners(
                              context,
                              BorderRadius.lerp(
                                shape,
                                BorderRadiusDirectional.only(
                                  topStart: Radius.circular(6 + 14 * geometry),
                                  topEnd: Radius.circular(20 - 14 * geometry),
                                  bottomStart: Radius.circular(
                                    20 - 14 * geometry,
                                  ),
                                  bottomEnd: Radius.circular(6 + 14 * geometry),
                                ).resolve(Directionality.of(context)),
                                flex * flex,
                              )!,
                              pressure,
                            );
                            final pressed = Color.lerp(
                              bg,
                              fg,
                              tint * pressure.clamp(0.0, 1.0),
                            )!;
                            return Stack(
                              clipBehavior: Clip.none,
                              children: [
                                PositionedDirectional(
                                  start: start,
                                  end: -end,
                                  top: active ? 2 * pressure * pressure : 0,
                                  bottom: active ? 2 * pressure * pressure : 0,
                                  child: IgnorePointer(
                                    child: Container(
                                      decoration: ConnectedBand.fill(
                                        context,
                                        i,
                                        pressed,
                                        contour,
                                      ),
                                    ),
                                  ),
                                ),
                                child!,
                              ],
                            );
                          },
                          // Сдвиг стыка не перестраивает дерево фокуса,
                          // жестов и текста у каждой соседней кнопки.
                          child: Material(
                            type: MaterialType.transparency,
                            child: InkWell(
                              focusColor: fg.withValues(alpha: .16),
                              hoverColor: fg.withValues(alpha: .08),
                              splashFactory: active
                                  ? NoSplash.splashFactory
                                  : null,
                              highlightColor: active
                                  ? const Color(0x00000000)
                                  : null,
                              onTap: item.enabled
                                  ? () {
                                      if (!selected) {
                                        Haptics.selection();
                                        onChanged(item.value);
                                      }
                                    }
                                  : null,
                              borderRadius: shape,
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
        return ConnectedBand(
          available: [for (final item in segments) item.enabled],
          selected: segments.indexWhere((s) => s.value == value),
          extent: vertical || segments.isEmpty
              ? 0
              : box.maxWidth / segments.length,
          child: FocusTraversalGroup(
            child: vertical
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: children,
                  )
                : Row(
                    children: [
                      for (final (index, child) in children.indexed)
                        if (index.isEven) Expanded(child: child) else child,
                    ],
                  ),
          ),
        );
      },
    );
  }
}

/// Значок следует фактической нагрузке. Текст, hit target и семантика
/// не меняют размер, даже если выбор развернулся в середине перехода.
class _SegmentIcon extends StatelessWidget {
  const _SegmentIcon({required this.selection, required this.child});
  final double selection;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final skin = context.dependOnInheritedWidgetOfExactType<ContactInk>();
    final press = skin?.pressure ?? 0.0;
    final shear = skin?.shear ?? 0.0;
    final turn = context.reduceMotion || MotionPolicy.levelOf(context) != 0
        ? 0.0
        : 4 * selection * (1 - selection);
    return Transform.scale(
      transformHitTests: false,
      scaleX: 1 + .08 * press + .12 * shear - .07 * turn,
      scaleY: 1 - .1 * press - .08 * shear + .09 * turn,
      child: child,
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
      child: MotionValue.sampled(
        target: progress,
        speed: MotionSpeed.slow,
        domain: MotionDomain.effects,
        builder: (context, amount, velocity, _) => CustomPaint(
          size: Size(double.infinity, height),
          painter: _ProgressWave(
            amount.clamp(0.0, 1.0).toDouble(),
            velocity / (2 + velocity.abs()),
            color ?? context.cs.primary,
            trackColor ?? context.cs.surfaceContainerHighest,
          ),
        ),
      ),
    );
  }
}

class _ProgressWave extends CustomPainter {
  const _ProgressWave(this.value, this.flow, this.fill, this.track);
  final double value, flow;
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
    // У самого бегунка волна натягивается. Длина отражает только
    // значение, а после остановки возвращается исходный профиль.
    double wave(double x) {
      final near = (1 - (end - x) / 56).clamp(0.0, 1.0);
      final pull = flow * near * near;
      return y -
          amplitude *
              (1 - .72 * pull.abs()) *
              math.sin((x - 2 - 5 * pull) * math.pi / 8);
    }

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
      flow != oldDelegate.flow ||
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
    final artwork = JournalArtwork.variant('empty.state');
    final decorate = startAligned && !MediaQuery.highContrastOf(context);
    return SizedBox(
      width: double.infinity,
      child: ClipRRect(
        borderRadius: radius,
        child: ColoredBox(
          color: tonalBackground ? cs.primaryContainer : cs.surfaceContainerLow,
          child: Stack(
            children: [
              if (decorate && artwork != 0)
                Positioned.fill(
                  child: IgnorePointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        key: const ValueKey('expressive-state-artwork'),
                        painter: _EmptyStateArtwork(
                          artwork,
                          tonalBackground ? cs.primary : markerInk,
                          Directionality.of(context) == TextDirection.rtl,
                          tonalBackground,
                        ),
                      ),
                    ),
                  ),
                ),
              if (decorate && artwork == 0)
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

class _EmptyStateArtwork extends CustomPainter {
  const _EmptyStateArtwork(this.variant, this.color, this.rtl, this.tonal);
  final int variant;
  final Color color;
  final bool rtl, tonal;

  @override
  void paint(Canvas canvas, Size size) => JournalArtPatterns.empty(
    canvas,
    size,
    variant: variant,
    ink: color,
    rtl: rtl,
    tonal: tonal,
  );

  @override
  bool shouldRepaint(_EmptyStateArtwork old) =>
      variant != old.variant ||
      color != old.color ||
      rtl != old.rtl ||
      tonal != old.tonal;
}
