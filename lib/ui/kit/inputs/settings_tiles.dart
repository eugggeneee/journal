import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../core/haptics.dart';
import '../animation/reveal.dart';
import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/tab_switcher.dart';
import '../foundation/journal_theme.dart';
import '../foundation/journal_artwork.dart';
import '../components/widgets.dart';
import '../components/shapes.dart';

/// Строка настроек в стиле Material: значок слева, заголовок, пояснение и действие справа.
class SettingsTile extends StatelessWidget {
  const SettingsTile({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.showChevron = false,
    this.plain = false,
    this.tone,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool showChevron;

  /// Значок без подложки (переключатели и справочные строки).
  final bool plain;

  /// Пастельный тон подложки или цвета значка.
  final Tone? tone;

  @override
  Widget build(BuildContext context) {
    final row = BadgeRow(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: trailing,
      showChevron: showChevron,
      plain: plain,
      tone: tone,
    );
    if (onTap == null) return row;
    return PressScale.contour(
      enabled: !plain,
      builder: (_, _, child) => child!,
      child: InkWell(onTap: onTap, child: row),
    );
  }
}

/// Переключатель Material 3 с галочкой на включённом положении.
class SettingsSwitch extends StatelessWidget {
  const SettingsSwitch({
    super.key,
    required this.value,
    required this.onChanged,
  });
  final bool value;
  final ValueChanged<bool>? onChanged;

  @override
  Widget build(BuildContext context) => MotionValue(
    enabled: MotionPolicy.levelOf(context) == 0,
    target: value ? 1 : 0,
    builder: (context, amount, child) {
      final neck = 4 * amount * (1 - amount);
      return Transform.scale(
        scaleX: 1 + .095 * neck,
        scaleY: 1 - .16 * neck,
        transformHitTests: false,
        child: child,
      );
    },
    child: Switch(
      value: value,
      onChanged: switch (onChanged) {
        final callback? => (v) {
          Haptics.selection();
          callback(v);
        },
        null => null,
      },
      thumbIcon: WidgetStateProperty.resolveWith<Icon?>(
        (states) => states.contains(WidgetState.selected)
            ? const Icon(Icons.check_rounded)
            : null,
      ),
    ),
  );
}

/// Строка настроек с нейтральной выразительной подложкой значка.
/// Кладётся внутрь [SegmentCard].
class BadgeRow extends StatelessWidget {
  const BadgeRow({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.titleBadge,
    this.trailing,
    this.showChevron = true,
    this.plain = false,
    this.tone,
  });
  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? titleBadge;
  final Widget? trailing;
  final bool showChevron;
  final bool plain;
  final Tone? tone;

  @override
  Widget build(BuildContext context) => JournalRow(
    leading: SettingsBadge(icon: icon, tone: tone, plain: plain),
    alignMultiline: true,
    title: title,
    titleBadge: titleBadge,
    subtitle: subtitle,
    trailing:
        trailing ??
        (showChevron
            ? Icon(
                Icons.chevron_right_rounded,
                color: context.cs.onSurfaceVariant,
              )
            : null),
  );
}

/// Нейтральная по умолчанию форма ведущего значка в настройках.
class SettingsBadge extends StatelessWidget {
  const SettingsBadge({
    super.key,
    required this.icon,
    this.tone,
    this.size = 48,
    this.plain = false,
  });
  final IconData icon;
  final Tone? tone;
  final double size;
  final bool plain;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final colors = tone ?? Tone(cs.surfaceContainerHigh, cs.onSurfaceVariant);
    return SizedBox.square(
      dimension: size,
      child: DecoratedBox(
        decoration: ShapeDecoration(
          shape: ContactInk.shapeOf(
            context,
            expressiveShape(JournalShape.cookie),
          ),
          color: plain ? const Color(0x00000000) : colors.bg,
        ),
        child: Center(
          child: Icon(icon, size: size * .5, color: colors.fg),
        ),
      ),
    );
  }
}

/// Цветной акцент настроек с фоновыми формами, не перехватывающими нажатия.
class SettingsHeroArtwork extends StatelessWidget {
  const SettingsHeroArtwork({
    super.key,
    required this.child,
    required this.color,
  });
  final Color color;
  final Widget child;

  static const radius = BorderRadius.only(
    topLeft: Radius.circular(48),
    topRight: Radius.circular(48),
    bottomRight: Radius.circular(48),
    bottomLeft: Radius.circular(16),
  );

  @override
  Widget build(BuildContext context) {
    final variant = JournalArtwork.variant('settings.hero');
    final cs = context.cs;
    final strength = MediaQuery.highContrastOf(context)
        ? 0.0
        : _safeStrength(
            cs.primaryContainer,
            cs.onPrimaryContainer,
            color,
            variant == 0
                ? const [.12, .09]
                : _SettingsArtworkPainter._patterns[variant]!.map(
                    (layer) => layer.alpha,
                  ),
          );
    Widget shape(double size, double alpha, double flex) => IgnorePointer(
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: color.withValues(alpha: alpha * strength),
            shape: ContactInk.shapeOf(
              context,
              ShapeBorder.lerp(
                expressiveShape(JournalShape.softCookie),
                expressiveShape(JournalShape.flower),
                flex,
              )!,
            ),
          ),
        ),
      ),
    );
    final route = JournalRouteTitleTravel.routeOf(context);
    return AnimatedBuilder(
      animation: route,
      child: child,
      builder: (context, content) {
        final t = route.value;
        final bend = 4 * t * (1 - t);
        final flex = MotionPolicy.levelOf(context) == 0 && !context.reduceMotion
            ? bend * bend
            : 0.0;
        // Обе розетки следуют системному жесту, включая отмену.
        return ClipRRect(
          borderRadius: BorderRadius.lerp(
            radius,
            const BorderRadius.only(
              topLeft: Radius.circular(14),
              topRight: Radius.circular(48),
              bottomLeft: Radius.circular(52),
              bottomRight: Radius.circular(12),
            ),
            flex,
          )!,
          child: Stack(
            children: [
              if (strength > 0) ...[
                if (variant == 0) ...[
                  // Original geometry is an unchanged member of the family.
                  Positioned(
                    right: -16 + 86 * flex,
                    top: -64 + 14 * flex,
                    child: shape(144, .12, flex),
                  ),
                  Positioned(
                    right: -28 - 32 * flex,
                    bottom: -64 + 22 * flex,
                    child: shape(144, .09, flex * t),
                  ),
                ] else
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ExcludeSemantics(
                        child: CustomPaint(
                          painter: _SettingsArtworkPainter(
                            variant: variant,
                            ink: color,
                            strength: strength,
                            flex: flex,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
              content!,
            ],
          ),
        );
      },
    );
  }
}

// All compositions share the native asymmetrical clip and unchanged
// foreground. Contrast is bounded against the true primary-container ink,
// including the darkest/lightest overlap of the decorative layers.
double _contrast(Color a, Color b) {
  final x = a.computeLuminance();
  final y = b.computeLuminance();
  return (math.max(x, y) + .05) / (math.min(x, y) + .05);
}

double _safeStrength(
  Color base,
  Color foreground,
  Color ink,
  Iterable<double> alphas,
) {
  // Compute a conservative worst overlap if every tonal layer intersects.
  // Alpha composes multiplicatively, not by adding two percentages.
  double contrastAt(double strength) {
    final opacity =
        1 -
        alphas.fold<double>(
          1,
          (remaining, alpha) => remaining * (1 - alpha * strength),
        );
    return _contrast(
      Color.alphaBlend(ink.withValues(alpha: opacity), base),
      foreground,
    );
  }

  final target = math.min(4.5, _contrast(base, foreground));
  if (contrastAt(1) >= target) return 1;
  var lo = 0.0;
  var hi = 1.0;
  for (var i = 0; i < 10; i++) {
    final mid = (lo + hi) / 2;
    if (contrastAt(mid) >= target) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  return lo;
}

class _SettingsArtworkLayer {
  const _SettingsArtworkLayer(this.path, this.alpha, [this.stroke = 0]);
  final Path path;
  final double alpha;
  final double stroke;
}

// Original, large, calm terminal-edge compositions. Coordinates are normalized
// so the same concept works on the short group card and taller semester card.
// Static paths never rebuild when scrolling, clock ticks or the route reverses.
class _SettingsArtworkPainter extends CustomPainter {
  const _SettingsArtworkPainter({
    required this.variant,
    required this.ink,
    required this.strength,
    required this.flex,
  });
  final int variant;
  final Color ink;
  final double strength;
  final double flex;

  static Path _curve(List<double> points, {bool close = true}) {
    final path = Path()..moveTo(points[0], points[1]);
    for (var i = 2; i < points.length; i += 6) {
      path.cubicTo(
        points[i],
        points[i + 1],
        points[i + 2],
        points[i + 3],
        points[i + 4],
        points[i + 5],
      );
    }
    if (close) path.close();
    return path;
  }

  static Path _lobe(
    double cx,
    double cy,
    double rx,
    double ry,
    int lobes,
    double amplitude,
    double phase, [
    double skew = 0,
  ]) {
    final path = Path();
    for (var n = 0; n <= 180; n++) {
      final t = n * 2 * math.pi / 180;
      final r =
          1 +
          amplitude * math.sin(lobes * t + phase) +
          amplitude * .27 * math.cos(3 * t - phase);
      final y = ry * r * math.sin(t);
      final x = cx + rx * r * math.cos(t) + skew * y;
      if (n == 0) {
        path.moveTo(x, cy + y);
      } else {
        path.lineTo(x, cy + y);
      }
    }
    return path..close();
  }

  static final _patterns = <int, List<_SettingsArtworkLayer>>{
    // 02. Petals.
    1: [
      _SettingsArtworkLayer(
        _curve([
          71,
          -15,
          55,
          9,
          62,
          47,
          83,
          56,
          101,
          63,
          111,
          39,
          106,
          13,
          106,
          13,
          104,
          -15,
          104,
          -15,
        ]),
        .122,
      ),
      _SettingsArtworkLayer(
        _curve([
          88,
          112,
          69,
          95,
          67,
          73,
          81,
          61,
          95,
          49,
          107,
          63,
          110,
          85,
          110,
          85,
          110,
          112,
          110,
          112,
        ]),
        .078,
      ),
    ],
    // 03. Fold.
    2: [
      _SettingsArtworkLayer(
        _curve([
          54,
          -8,
          67,
          1,
          88,
          18,
          85,
          42,
          81,
          65,
          58,
          77,
          59,
          107,
          59,
          107,
          108,
          107,
          108,
          107,
          108,
          107,
          108,
          -8,
          108,
          -8,
        ]),
        .12,
      ),
      _SettingsArtworkLayer(
        _curve([
          81,
          -9,
          91,
          12,
          105,
          24,
          97,
          47,
          90,
          67,
          75,
          82,
          76,
          108,
          76,
          108,
          109,
          108,
          109,
          108,
          109,
          108,
          109,
          -9,
          109,
          -9,
        ]),
        .072,
      ),
    ],
    // 04. Rhythm: broad, rounded tonal bands.
    3: [
      _SettingsArtworkLayer(
        _curve([
          63,
          -16,
          58,
          15,
          67,
          46,
          87,
          56,
          107,
          68,
          124,
          39,
          125,
          34,
        ], close: false),
        .119,
        22,
      ),
      _SettingsArtworkLayer(
        _curve([
          81,
          -18,
          76,
          11,
          82,
          29,
          95,
          34,
          111,
          41,
          125,
          20,
          126,
          14,
        ], close: false),
        .083,
        16,
      ),
      _SettingsArtworkLayer(
        _curve([
          72,
          118,
          70,
          84,
          86,
          75,
          106,
          78,
          119,
          80,
          124,
          96,
          129,
          111,
        ], close: false),
        .071,
        17,
      ),
    ],
    // 05. Cloud.
    4: [
      _SettingsArtworkLayer(_lobe(96, 17, 40, 65, 3, .17, 2.6, -.13), .108),
      _SettingsArtworkLayer(_lobe(105, 100, 35, 38, 5, .075, .4, .06), .079),
    ],
    // 06. Clover.
    5: [
      _SettingsArtworkLayer(
        _lobe(95, 48, 42, 70, 4, .205, math.pi / 2, -.12),
        .115,
      ),
      _SettingsArtworkLayer(_lobe(110, 102, 25, 48, 4, .16, 1.3), .067),
    ],
    // 07. Wave: freestanding curved ribbon.
    6: [
      _SettingsArtworkLayer(
        _curve([
          60,
          110,
          58,
          83,
          73,
          71,
          79,
          49,
          86,
          24,
          71,
          13,
          77,
          -8,
          77,
          -8,
          96,
          -8,
          96,
          -8,
          91,
          16,
          107,
          39,
          99,
          63,
          92,
          84,
          78,
          97,
          82,
          110,
        ]),
        .118,
      ),
      _SettingsArtworkLayer(
        _curve([
          103,
          -8,
          116,
          20,
          108,
          49,
          111,
          75,
          113,
          94,
          105,
          106,
          104,
          110,
          104,
          110,
          114,
          110,
          114,
          110,
          114,
          110,
          114,
          -8,
          114,
          -8,
        ]),
        .072,
      ),
    ],
    // 08. Drop.
    7: [
      _SettingsArtworkLayer(
        _curve([
          90,
          -20,
          77,
          0,
          66,
          21,
          65,
          40,
          64,
          63,
          82,
          73,
          98,
          63,
          117,
          51,
          110,
          19,
          90,
          -20,
        ]),
        .121,
      ),
      _SettingsArtworkLayer(
        Path()..addOval(const Rect.fromLTRB(71, 72, 117, 134)),
        .073,
      ),
    ],
    // 09. Orbits.
    8: [
      _SettingsArtworkLayer(
        _curve([
          67,
          117,
          67,
          43,
          76,
          4,
          99,
          -5,
          118,
          -13,
          129,
          15,
          135,
          40,
        ], close: false),
        .114,
        19,
      ),
      _SettingsArtworkLayer(
        _curve([
          80,
          119,
          79,
          70,
          88,
          31,
          108,
          31,
          127,
          30,
          133,
          49,
          136,
          68,
        ], close: false),
        .071,
        14,
      ),
    ],
    // 10. Mosaic.
    9: [
      _SettingsArtworkLayer(
        _curve([
          61,
          -10,
          61,
          -10,
          87,
          -10,
          87,
          -10,
          96,
          -10,
          98,
          3,
          95,
          16,
          95,
          16,
          91,
          33,
          91,
          33,
          89,
          44,
          82,
          46,
          74,
          43,
          62,
          39,
          58,
          27,
          59,
          17,
        ]),
        .11,
      ),
      _SettingsArtworkLayer(
        _curve([
          100,
          39,
          87,
          35,
          77,
          50,
          78,
          67,
          78,
          67,
          80,
          79,
          80,
          79,
          82,
          91,
          92,
          98,
          103,
          94,
          103,
          94,
          113,
          90,
          113,
          90,
          113,
          90,
          114,
          39,
          114,
          39,
        ]),
        .083,
      ),
      _SettingsArtworkLayer(
        _curve([
          58,
          107,
          58,
          93,
          64,
          78,
          72,
          76,
          82,
          74,
          88,
          90,
          88,
          105,
          88,
          105,
          88,
          111,
          88,
          111,
          88,
          111,
          58,
          111,
          58,
          111,
        ]),
        .06,
      ),
    ],
  };

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty || strength <= 0) return;
    final layers = _patterns[variant];
    if (layers == null) return;
    final scale = Matrix4.diagonal3Values(
      size.width / 100,
      size.height / 100,
      1,
    );
    // Follow the same route flex without changing clip, available space,
    // foreground, hit regions, or introducing autonomous motion.
    canvas.save();
    canvas.translate(-size.width * .035 * flex, size.height * .025 * flex);
    final minSide = math.min(size.width, size.height);
    for (final layer in layers) {
      final paint = Paint()
        ..color = ink.withValues(alpha: layer.alpha * strength)
        ..style = layer.stroke == 0 ? PaintingStyle.fill : PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = layer.stroke * minSide / 100;
      canvas.drawPath(layer.path.transform(scale.storage), paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_SettingsArtworkPainter oldDelegate) =>
      variant != oldDelegate.variant ||
      ink != oldDelegate.ink ||
      strength != oldDelegate.strength ||
      flex != oldDelegate.flex;
}

/// Полноразмерный лист настроек: общая высота для палитры, справки и редакторов.
class SettingsDetailSheet extends StatelessWidget {
  const SettingsDetailSheet({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => SizedBox(
    height: (context.screen.height * .88).clamp(0.0, 760.0).toDouble(),
    child: child,
  );
}
