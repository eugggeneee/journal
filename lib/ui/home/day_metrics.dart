import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../../logic/grade_balance.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import '../tasks/tasks_page.dart';

/// The two sides of the fold coexist during the transition. Keep each
/// strip's layout stable until its own reveal completes.
class DayMetricVariant extends InheritedWidget {
  const DayMetricVariant({
    super.key,
    required this.expanded,
    required super.child,
  });
  final bool expanded;
  static bool? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DayMetricVariant>()?.expanded;
  @override
  bool updateShouldNotify(DayMetricVariant old) => old.expanded != expanded;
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

  @override
  Widget build(BuildContext context) {
    final avg = GradeBalance.of(store.grades).average;
    final day = today();
    final nextDay = addDays(day, 1);
    final hours = monthUnexcusedHours(store.absences, day);
    final open = store.openTasks;
    final tomorrow = open.where((t) => sameDay(t.due, nextDay)).length;
    final items = <(String, String, String, VoidCallback)>[
      (
        'Средний балл',
        avg == null ? '—' : fmtApproxAvg(avg),
        gradesText(store.grades.length),
        () => onTab(2),
      ),
      ('Пропуски', '$hours ч', 'из $kMonthLimit ч', () => onTab(3)),
      (
        'Задания',
        '${open.length}',
        tomorrow == 0 ? 'к сдаче' : 'завтра $tomorrow',
        () {
          Navigator.of(context)
              .push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
        },
      ),
    ];
    final cs = context.cs;
    final valueColor = Color.lerp(cs.onSurface, cs.onPrimaryContainer, .54)!;
    final weights = cs.brightness == Brightness.dark
        ? const [.46, .29, .37]
        : const [.44, .27, .35];
    // Offset the parent curve by the horizontal and bottom insets.
    final corner = Radius.elliptical(
      JournalLayout.heroRadius - JournalLayout.inset,
      JournalLayout.heroRadius - (compact ? 8 : 16),
    );

    final scaler = MediaQuery.textScalerOf(context);
    final expanded =
        DayMetricVariant.of(context) ?? !store.settings.dayCardFolded;
    if (!expanded && !compact) {
      return _FoldedMetrics(
        items: items,
        amounts: [avg ?? 0, hours.toDouble(), open.length.toDouble()],
        weights: weights,
        valueColor: valueColor,
        corner: corner,
      );
    }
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

    final row = Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: MotionPart(
              stage: i + 2,
              role: MotionRole.row,
              child: Material(
                key: ValueKey('metric-tile-$i'),
                color: Color.lerp(
                  cs.surfaceContainerLow,
                  cs.primaryContainer,
                  weights[i],
                )!,
                borderRadius: BorderRadiusDirectional.only(
                  topStart: Radius.circular(i == 0 ? 24 : 12),
                  topEnd: Radius.circular(i == 2 ? 24 : 12),
                  bottomStart: i == 0 ? corner : const Radius.circular(12),
                  bottomEnd: i == 2 ? corner : const Radius.circular(12),
                ).resolve(Directionality.of(context)),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: items[i].$4,
                  child: Semantics(
                    label: '${items[i].$1}, ${items[i].$2}, ${items[i].$3}',
                    excludeSemantics: true,
                    child: Stack(
                      alignment: AlignmentDirectional.centerStart,
                      children: [
                        if (!compact)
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
                                    cs.primary.withValues(alpha: .13),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        Padding(
                          padding: JournalInsets.symmetric(
                            horizontal: 11,
                            vertical: compact ? 4 : 9,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Flexible(
                                child: line(
                                  compact && i == 0 ? 'Балл' : items[i].$1,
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
                                    (compact
                                            ? context.tt.titleLarge
                                            : context.tt.headlineSmall)
                                        ?.copyWith(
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
                              if (!compact)
                                Flexible(
                                  child: line(
                                    items[i].$3,
                                    context.tt.bodySmall?.copyWith(
                                      color: cs.onSurfaceVariant,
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
    return SizedBox(
      height: compact
          ? MediaQuery.textScalerOf(context).scale(32).clamp(52.0, 76.0)
          : MediaQuery.textScalerOf(context).scale(86).clamp(86.0, 172.0),
      child: row,
    );
  }
}

/// Three editorial readouts share one silhouette. The value comes first;
/// the tiny diagrams are paint-only companions, never extra controls.
class _FoldedMetrics extends StatelessWidget {
  const _FoldedMetrics({
    required this.items,
    required this.amounts,
    required this.weights,
    required this.valueColor,
    required this.corner,
  });
  final List<(String, String, String, VoidCallback)> items;
  final List<double> amounts, weights;
  final Color valueColor;
  final Radius corner;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs, tt = context.tt;
    final scaler = MediaQuery.textScalerOf(context);
    final scale = scaler.scale(14) / 14;
    final h = scaler.scale(86).clamp(86.0, 172.0);
    final dir = Directionality.of(context);
    Widget textLine(String value, TextStyle? style) => FittedBox(
      fit: BoxFit.scaleDown,
      alignment: AlignmentDirectional.centerStart,
      child: Text(value, maxLines: 1, style: style?.copyWith(height: 1.05)),
    );
    final number = tt.headlineMedium?.copyWith(
      color: valueColor,
      fontWeight: JournalType.heading,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final title = tt.labelLarge?.copyWith(color: cs.onSurface);
    final caption = tt.bodySmall?.copyWith(color: cs.onSurfaceVariant);
    return SizedBox(
      height: h,
      child: LayoutBuilder(
        builder: (context, box) {
          // Use three two-column reading rows rather than shrinking highly
          // magnified text to a third of a phone. Keep the hero's height.
          final stacked = scale >= 1.55 && box.maxWidth / scale < 250;
          Widget tile(int i) {
            final (label, value, detail, onTap) = items[i];
            final background = Color.lerp(
              cs.surfaceContainerLow,
              cs.primaryContainer,
              weights[i],
            )!;
            final tight = box.maxWidth < 355;
            final diagram = SizedBox(
              width: stacked ? 21 : 27,
              height: stacked ? 21 : 17,
              child: CustomPaint(
                key: ValueKey('metric-readout-art-$i'),
                painter: _ReadoutMark(
                  i,
                  amounts[i],
                  valueColor,
                  Color.alphaBlend(
                    valueColor.withValues(alpha: .18),
                    background,
                  ),
                ),
              ),
            );
            final top = Radius.circular(stacked ? 18 : 24);
            const join = Radius.circular(6);
            final radius = stacked
                ? BorderRadius.only(
                    topLeft: i == 0 ? top : join,
                    topRight: i == 0 ? top : join,
                    bottomLeft: i == 2 ? corner : join,
                    bottomRight: i == 2 ? corner : join,
                  )
                : BorderRadiusDirectional.only(
                    topStart: i == 0 ? top : join,
                    topEnd: i == 2 ? top : join,
                    bottomStart: i == 0 ? corner : join,
                    bottomEnd: i == 2 ? corner : join,
                  ).resolve(dir);
            final primary = textLine(value, number);
            final labelLine = textLine(label, title);
            final detailLine = textLine(detail, caption);
            return MotionPart(
              stage: i + 2,
              role: MotionRole.row,
              child: Material(
                key: ValueKey('metric-tile-$i'),
                color: background,
                borderRadius: radius,
                clipBehavior: Clip.antiAlias,
                child: Semantics(
                  button: true,
                  label: '$label, $value, $detail',
                  onTap: onTap,
                  excludeSemantics: true,
                  child: InkWell(
                    onTap: onTap,
                    child: Padding(
                      padding: EdgeInsetsDirectional.fromSTEB(
                        stacked ? 13 : (tight ? 9 : 12),
                        stacked ? 2 : 7,
                        stacked ? 14 : (tight ? 9 : 12),
                        stacked ? 2 : 7,
                      ),
                      child: stacked
                          ? Row(
                              children: [
                                Expanded(
                                  flex: 4,
                                  child: Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  flex: 6,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      Flexible(child: labelLine),
                                      Flexible(child: detailLine),
                                    ],
                                  ),
                                ),
                                const SizedBox(width: 6),
                                diagram,
                              ],
                            )
                          : Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Expanded(
                                  flex: 5,
                                  child: Align(
                                    alignment: AlignmentDirectional.topStart,
                                    child: primary,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Expanded(
                                  flex: 3,
                                  child: Align(
                                    alignment: AlignmentDirectional.topStart,
                                    child: labelLine,
                                  ),
                                ),
                                Expanded(
                                  flex: 2,
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Align(
                                          alignment:
                                              AlignmentDirectional.topStart,
                                          child: detailLine,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      diagram,
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    ),
                  ),
                ),
              ),
            );
          }

          final tiles = <Widget>[
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0)
                stacked ? const SizedBox(height: 3) : const SizedBox(width: 3),
              Expanded(child: tile(i)),
            ],
          ];
          return stacked
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: tiles,
                )
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: tiles,
                );
        },
      ),
    );
  }
}

/// Average on the ten-point scale, hours against the monthly limit, and a
/// bounded representation of the task stack. The text always gives the exact
/// value; an empty record does not fabricate a score, hour or task.
class _ReadoutMark extends CustomPainter {
  const _ReadoutMark(this.index, this.amount, this.ink, this.track);
  final int index;
  final double amount;
  final Color ink, track;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final p = Paint()
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    if (index == 0) {
      final r = Rect.fromCenter(
        center: Offset(w / 2, h / 2),
        width: h - 4,
        height: h - 4,
      );
      p.style = PaintingStyle.stroke;
      canvas.drawArc(r, 2.25, 4.93, false, p..color = track);
      if (amount > 0)
        canvas.drawArc(
          r,
          2.25,
          4.93 * (amount / 10).clamp(0, 1),
          false,
          p..color = ink,
        );
    } else if (index == 1) {
      for (var n = 0; n < kMonthLimit; n++) {
        final width = w / kMonthLimit;
        final top = h * (n.isEven ? .28 : .42);
        final bar = RRect.fromRectAndRadius(
          Rect.fromLTWH(n * width, top, width * .62, h * .82 - top),
          const Radius.circular(1),
        );
        canvas.drawRRect(bar, p..color = n < amount ? ink : track);
      }
    } else {
      final count = amount.toInt().clamp(0, 3);
      final lines = count == 0 ? 1 : count;
      for (var n = 0; n < lines; n++) {
        final y = h / 2 + (n - (lines - 1) / 2) * 4;
        canvas.drawLine(
          Offset(w * .17, y),
          Offset(w * (.83 - .11 * n), y),
          p..color = count == 0 ? track : ink,
        );
      }
    }
  }

  @override
  bool shouldRepaint(_ReadoutMark old) =>
      old.index != index ||
      old.amount != amount ||
      old.ink != ink ||
      old.track != track;
}

/// Shared corner artwork for the hero metrics and its integrated note action.
class HomeMetricDetail extends CustomPainter {
  const HomeMetricDetail(this.index, this.color);
  final int index;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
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
      index != old.index || color != old.color;
}
