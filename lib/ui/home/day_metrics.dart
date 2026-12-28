import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../kit/animation/motion.dart';
import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../../logic/grade_balance.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/shapes.dart';
import '../kit/components/artwork_patterns.dart';
import '../kit/foundation/journal_artwork.dart';
import '../kit/foundation/journal_theme.dart';
import '../tasks/tasks_page.dart';

/// All expanded hero states use the full illustrated rail on a normal phone.
/// A short viewport or large type alone can request the dense presentation.
bool homeCompactMetrics(BuildContext context, double viewportHeight) =>
    viewportHeight - MediaQuery.paddingOf(context).top <
    MediaQuery.textScalerOf(context).scale(560);

typedef _MetricReading = (String, String, String);

/// Large requested type is never compressed to fit three narrow cells.
/// The same measured stack travels between both fold endpoints.
class DayMetricReflow {
  const DayMetricReflow(this.heights);
  final List<double> heights;

  static const gap = 4.0, horizontal = 11.0, vertical = 8.0, lineGap = 4.0;

  double get height =>
      heights.fold(0.0, (a, b) => a + b) + gap * (heights.length - 1);

  static bool needed(BuildContext context, double width) {
    final scaler = MediaQuery.textScalerOf(context);
    return scaler.scale(1) > 1.05 && (width - 2 * gap) / 3 < scaler.scale(118);
  }

  static (TextStyle, TextStyle, TextStyle) styles(BuildContext context) {
    final cs = context.cs, tt = context.tt;
    return (
      (tt.labelMedium ?? const TextStyle(fontSize: 12)).copyWith(
        height: 1.15,
        color: cs.onSurface,
      ),
      (tt.headlineSmall ?? const TextStyle(fontSize: 24)).copyWith(
        height: 1.15,
        color: Color.lerp(cs.onSurface, cs.onPrimaryContainer, .54)!,
        fontWeight: FontWeight.w800,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
      (tt.bodySmall ?? const TextStyle(fontSize: 12)).copyWith(
        height: 1.15,
        color: cs.onSurfaceVariant,
      ),
    );
  }

  static DayMetricReflow _measure(
    BuildContext context,
    double width,
    List<_MetricReading> readings,
  ) {
    final (label, value, footer) = styles(context);
    final textWidth = math.max(1.0, width - 2 * horizontal);
    double line(String text, TextStyle style) {
      final painter = TextPainter(
        text: TextSpan(text: text, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        locale: Localizations.maybeLocaleOf(context),
      )..layout(maxWidth: textWidth);
      final height = painter.height;
      painter.dispose();
      return height;
    }

    return DayMetricReflow([
      for (final (name, amount, hint) in readings)
        math.max(
          JournalLayout.touchTarget,
          (line(name, label) +
                      line(amount, value) +
                      line(hint, footer) +
                      2 * vertical +
                      2 * lineGap)
                  .ceilToDouble() +
              2,
        ),
    ]);
  }
}

/// During a fold only the skin reads this value. Academic aggregates and
/// callbacks stay outside the per-frame builder.
class DayMetricDensity extends InheritedWidget {
  const DayMetricDensity({
    super.key,
    required this.amount,
    this.reflow,
    required super.child,
  });
  final double amount;
  final DayMetricReflow? reflow;
  @override
  bool updateShouldNotify(DayMetricDensity old) =>
      amount != old.amount || reflow != old.reflow;
}

class DayMetrics extends StatelessWidget {
  const DayMetrics({
    super.key,
    required this.store,
    required this.onTab,
    required this.tone,
    required this.compact,
  });
  final Tone tone;
  final bool compact;
  final AppStore store;
  final ValueChanged<int> onTab;

  static double rowHeight(BuildContext context, double density) {
    final scale = MediaQuery.textScalerOf(context);
    final regular = scale.scale(86).clamp(86.0, 172.0),
        small = scale.scale(32).clamp(52.0, 76.0);
    return regular + (small - regular) * density;
  }

  List<_MetricReading> _readings() {
    final avg = GradeBalance.of(store.grades).average;
    final day = today();
    final nextDay = addDays(day, 1);
    final hours = monthUnexcusedHours(store.absences, day);
    final open = store.openTasks;
    final tomorrow = open.where((t) => sameDay(t.due, nextDay)).length;
    return [
      (
        'Средний балл',
        avg == null ? '—' : fmtApproxAvg(avg),
        gradesText(store.grades.length),
      ),
      ('Пропуски', '$hours ч', 'из $kMonthLimit ч'),
      (
        'Задания',
        '${open.length}',
        tomorrow == 0 ? 'к сдаче' : 'завтра $tomorrow',
      ),
    ];
  }

  DayMetricReflow measureReflow(BuildContext context, double width) =>
      DayMetricReflow._measure(context, width, _readings());

  @override
  Widget build(BuildContext context) {
    final readings = _readings();
    final actions = <VoidCallback>[
      () => onTab(2),
      () => onTab(3),
      () {
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
      },
    ];
    return _MetricSkin(
      items: [
        for (var i = 0; i < readings.length; i++)
          (readings[i].$1, readings[i].$2, readings[i].$3, actions[i]),
      ],
      compact: compact,
    );
  }
}

class _MetricSkin extends StatelessWidget {
  const _MetricSkin({required this.items, required this.compact});
  final List<(String, String, String, VoidCallback)> items;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<DayMetricDensity>();
    final density = scope?.amount ?? (compact ? 1.0 : 0.0);
    if (scope != null && scope.reflow != null) {
      return _stacked(context, density, scope.reflow!);
    }
    if (scope != null || MediaQuery.textScalerOf(context).scale(1) <= 1.05) {
      return _regular(context, density);
    }
    return LayoutBuilder(
      builder: (context, box) => DayMetricReflow.needed(context, box.maxWidth)
          ? _stacked(
              context,
              density,
              DayMetricReflow._measure(context, box.maxWidth, [
                for (final item in items) (item.$1, item.$2, item.$3),
              ]),
            )
          : _regular(context, density),
    );
  }

  Widget _stacked(
    BuildContext context,
    double density,
    DayMetricReflow reflow,
  ) {
    final cs = context.cs;
    final (label, value, footer) = DayMetricReflow.styles(context);
    final weights = cs.brightness == Brightness.dark
        ? const [.46, .29, .37]
        : const [.44, .27, .35];
    final corner = Radius.elliptical(
      JournalLayout.heroRadius - JournalLayout.inset,
      JournalLayout.heroRadius - (16 - 8 * density),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: DayMetricReflow.gap),
          SizedBox(
            height: reflow.heights[i],
            child: MotionPart(
              stage: i + 2,
              role: MotionRole.row,
              child: ContactSurface(
                surfaceKey: ValueKey('metric-tile-$i'),
                color: Color.lerp(
                  cs.surfaceContainerLow,
                  cs.primaryContainer,
                  weights[i],
                )!,
                radius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(i == 0 ? 24 : 12),
                  topEnd: Radius.circular(i == 0 ? 24 : 12),
                  bottomStart: i == items.length - 1
                      ? corner
                      : const Radius.circular(12),
                  bottomEnd: i == items.length - 1
                      ? corner
                      : const Radius.circular(12),
                ).resolve(Directionality.of(context)),
                child: InkWell(
                  onTap: items[i].$4,
                  child: Semantics(
                    label: '${items[i].$1}, ${items[i].$2}, ${items[i].$3}',
                    excludeSemantics: true,
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        if (density < 1 && !MediaQuery.highContrastOf(context))
                          PositionedDirectional(
                            bottom: -13,
                            end: -11,
                            child: IgnorePointer(
                              child: SizedBox(
                                width: 61,
                                height: 52,
                                child: CustomPaint(
                                  painter: HomeMetricDetail(
                                    i,
                                    cs.primary.withValues(
                                      alpha: .13 * (1 - density),
                                    ),
                                    variant: JournalArtwork.variant(
                                      'home.metrics',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: const JournalInsets.symmetric(
                            horizontal: DayMetricReflow.horizontal,
                            vertical: DayMetricReflow.vertical,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(items[i].$1, style: label),
                              const SizedBox(height: DayMetricReflow.lineGap),
                              Text(items[i].$2, style: value),
                              const SizedBox(height: DayMetricReflow.lineGap),
                              Text(items[i].$3, style: footer),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _regular(BuildContext context, double density) {
    final cs = context.cs;
    final valueColor = Color.lerp(cs.onSurface, cs.onPrimaryContainer, .54)!;
    final weights = cs.brightness == Brightness.dark
        ? const [.46, .29, .37]
        : const [.44, .27, .35];
    // Offset the parent curve by the horizontal and bottom insets.
    final corner = Radius.elliptical(
      JournalLayout.heroRadius - JournalLayout.inset,
      JournalLayout.heroRadius - (16 - 8 * density),
    );

    final scaler = MediaQuery.textScalerOf(context);
    Widget line(String text, TextStyle? style, {Key? key}) => SizedBox(
      key: key,
      // Reserve the same row height in every tile, even when one label
      // needs to shrink to fit its width or the system swaps the fallback.
      height: scaler.scale(style?.fontSize ?? 14) * 1.15,
      child: FittedBox(
        alignment: AlignmentDirectional.topStart,
        fit: BoxFit.scaleDown,
        child: Text(text, style: style?.copyWith(height: 1.15), maxLines: 1),
      ),
    );

    final bend = MotionPolicy.levelOf(context) == 0
        ? 4 * density * (1 - density)
        : 0.0;
    final accent = 14 * bend * bend;
    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: MotionPart(
              stage: i + 2,
              role: MotionRole.row,
              child: ContactSurface(
                surfaceKey: ValueKey('metric-tile-$i'),
                color: Color.lerp(
                  cs.surfaceContainerLow,
                  cs.primaryContainer,
                  weights[i],
                )!,
                radius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(
                    i == 0 ? 24 - accent : 12 + accent * (1 - density),
                  ),
                  topEnd: Radius.circular(
                    i == 2 ? 24 - accent : 12 + accent * density,
                  ),
                  bottomStart: i == 0
                      ? corner
                      : Radius.circular(12 + accent * density),
                  bottomEnd: i == 2
                      ? corner
                      : Radius.circular(12 + accent * (1 - density)),
                ).resolve(Directionality.of(context)),
                child: InkWell(
                  onTap: items[i].$4,
                  child: Semantics(
                    label: '${items[i].$1}, ${items[i].$2}, ${items[i].$3}',
                    excludeSemantics: true,
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        if (density < 1 && !MediaQuery.highContrastOf(context))
                          PositionedDirectional(
                            bottom: -13,
                            end: -11,
                            child: IgnorePointer(
                              child: SizedBox(
                                width: 61,
                                height: 52,
                                child: CustomPaint(
                                  painter: HomeMetricDetail(
                                    i,
                                    cs.primary.withValues(
                                      alpha: .13 * (1 - density),
                                    ),
                                    variant: JournalArtwork.variant(
                                      'home.metrics',
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: JournalInsets.symmetric(
                            horizontal: 11,
                            vertical: 9 - 5 * density,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                child: line(
                                  density >= .5 && i == 0
                                      ? 'Балл'
                                      : items[i].$1,
                                  context.tt.labelMedium?.copyWith(
                                    color: cs.onSurface,
                                  ),
                                ),
                              ),
                              Flexible(
                                flex: 2,
                                child: Swap(
                                  alignment: AlignmentDirectional.centerStart,
                                  child: line(
                                    items[i].$2,
                                    TextStyle.lerp(
                                      context.tt.headlineSmall,
                                      context.tt.titleLarge,
                                      density,
                                    )?.copyWith(
                                      color: valueColor,
                                      fontWeight: FontWeight.w800,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    key: ValueKey(items[i].$2),
                                  ),
                                ),
                              ),
                              if (density == 0)
                                Flexible(
                                  child: line(
                                    items[i].$3,
                                    context.tt.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
                                    ),
                                  ),
                                )
                              else if (density < 1 &&
                                  !MediaQuery.highContrastOf(context))
                                Flexible(
                                  child: ClipRect(
                                    child: Align(
                                      alignment: AlignmentDirectional.topStart,
                                      heightFactor: 1 - density,
                                      child: Opacity(
                                        opacity: 1 - density,
                                        child: line(
                                          items[i].$3,
                                          context.tt.bodySmall?.copyWith(
                                            color: cs.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
    return SizedBox(height: DayMetrics.rowHeight(context, density), child: row);
  }
}

/// Three stable corner identities; variant zero keeps the original artwork.
class HomeMetricDetail extends CustomPainter {
  const HomeMetricDetail(this.index, this.color, {this.variant = 0});
  final int index, variant;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (variant != 0) {
      JournalArtPatterns.metric(
        canvas,
        size,
        category: index,
        variant: variant,
        ink: color.withValues(alpha: 1),
        visibility: (color.a / .13).clamp(0.0, 1.0),
      );
      return;
    }
    final paint = Paint()..color = color;
    final w = size.width;
    final h = size.height;
    if (index == 0) {
      final cookie = expressiveShape(JournalShape.softCookie);
      canvas.drawPath(cookie.getOuterPath(Rect.fromLTWH(8, 3, w, w)), paint);
    } else if (index == 1) {
      // Дуги имеют декоративную роль и не кодируют значение пропусков.
      paint
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3.4
        ..strokeCap = StrokeCap.round;
      for (final dx in [0.0, 9.0]) {
        final path = Path()
          ..moveTo(13 + dx, h + 4)
          ..quadraticBezierTo(11 + dx, 15, 34 + dx, 12)
          ..quadraticBezierTo(49 + dx, 9, w + 8, 19 - dx / 3);
        canvas.drawPath(path, paint);
      }
    } else {
      final ribbon = Path()
        ..moveTo(0, h + 3)
        ..cubicTo(10, h - 7, 9, 18, 30, 18)
        ..cubicTo(47, 18, 41, 5, w + 8, 0)
        ..lineTo(w + 8, h + 3)
        ..close();
      canvas.drawPath(ribbon, paint);
    }
  }

  @override
  bool shouldRepaint(HomeMetricDetail old) =>
      index != old.index || color != old.color || variant != old.variant;
}
