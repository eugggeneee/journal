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

/// Original corner artwork, also used by the home note action.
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
