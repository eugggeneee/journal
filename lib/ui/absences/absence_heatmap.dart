import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/heatmap.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/calendar_picker.dart';
import '../kit/sheets/sheet.dart';

/// Календарь пропусков в стиле Material 3 Expressive: месяц сеткой, а нагрузка читается сразу тремя
/// признаками — цветом, формой и числом часов. Чем больше часов за день, тем насыщеннее клетка
/// и тем ближе её форма к кругу. Месяцы листаются стрелками или свайпом, нажатие на заголовок
/// возвращает к текущему месяцу, нажатие на клетку показывает предметы.
class AbsenceHeatmap extends StatefulWidget {
  const AbsenceHeatmap({
    super.key,
    required this.store,
    this.recordsToken,
    this.initialMonth,
    this.onMonthChanged,
  });
  final AppStore store;
  final Object? recordsToken;
  final DateTime? initialMonth;
  final ValueChanged<DateTime>? onMonthChanged;

  @override
  State<AbsenceHeatmap> createState() => _AbsenceHeatmapState();
}

class _AbsenceHeatmapState extends State<AbsenceHeatmap> {
  late DateTime _month =
      widget.initialMonth ?? DateTime(journalNow().year, journalNow().month);
  int _cacheVersion = -1;
  AppStore? _cacheStore;
  Object? _cacheToken;
  final Map<String, MonthAbsences> _months = {};

  /// Куда листали в последний раз: 1 — вперёд, -1 — назад (задаёт сторону въезда нового месяца).
  int _direction = 1;

  static const double _gap = 0;

  bool get _isCurrent {
    final n = journalNow();
    return _month.year == n.year && _month.month == n.month;
  }

  void _shift(int delta) {
    if (delta > 0 && _isCurrent) return;
    Haptics.selection();
    setState(() {
      _direction = delta > 0 ? 1 : -1;
      _month = DateTime(_month.year, _month.month + delta);
    });
    widget.onMonthChanged?.call(_month);
  }

  void _toCurrent() {
    if (_isCurrent) return;
    Haptics.selection();
    final n = journalNow();
    setState(() {
      _direction = -1;
      _month = DateTime(n.year, n.month);
    });
    widget.onMonthChanged?.call(_month);
  }

  void _openDay(BuildContext context, MonthAbsences data, int day) {
    final subjects = data.bySubjectByDay[day];
    if (subjects == null || subjects.isEmpty) return;
    Haptics.selection();
    final date = DateTime(data.year, data.month, day);
    final hours = data.hoursByDay[day] ?? 0;
    showAdaptiveSheet<void>(
      context,
      (ctx) => SheetScaffold(
        title: longDate(date),
        subtitle: '${hoursText(hours)} пропущено',
        children: [
          for (final e in subjects.entries)
            Padding(
              padding: const JournalInsets.only(bottom: 8),
              child: Container(
                padding: const JournalInsets.fromLTRB(16, 14, 16, 14),
                decoration: BoxDecoration(
                  color: ctx.cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.key,
                        style: ctx.tt.titleSmall?.copyWith(
                          fontWeight: JournalType.emphasis,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Pill(
                      hoursText(e.value),
                      tone: absenceTone(ctx, excused: false),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    if (!identical(_cacheStore, widget.store) ||
        !identical(_cacheToken, widget.recordsToken) ||
        _cacheVersion != widget.store.absencesVersion) {
      _cacheStore = widget.store;
      _cacheToken = widget.recordsToken;
      _cacheVersion = widget.store.absencesVersion;
      _months.clear();
    }
    final key = '${_month.year}-${_month.month}';
    final data = _months.putIfAbsent(
      key,
      () => MonthAbsences.of(widget.store.absences, _month.year, _month.month),
    );
    final leading = DateTime(_month.year, _month.month, 1).weekday - 1;
    final days = data.daysInMonth;
    final rowCount = ((leading + days) / 7).ceil();
    final now = journalNow();
    final dayCount = data.hoursByDay.length;

    Widget cell(int index) {
      final day = index - leading + 1;
      if (day < 1 || day > days) return const SizedBox(height: 48);
      final k = data.intensity(day);
      final recorded = k > 0;
      final isToday = _isCurrent && day == now.day;
      final absence = absenceTone(context, excused: false);
      final bg = Color.lerp(
        cs.surfaceContainerLow,
        absence.bg,
        recorded ? .52 + .48 * k : 0,
      )!;
      final fg = recorded ? absence.fg : cs.onSurface;
      final tap = recorded ? () => _openDay(context, data, day) : null;
      return SizedBox(
        height: 48,
        child: Semantics(
          button: recorded,
          onTap: tap,
          label: recorded
              ? '$day число, ${hoursText(data.hoursByDay[day]!)} пропущено'
              : '$day число, пропусков нет',
          excludeSemantics: true,
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(20),
            child: LayoutBuilder(
              builder: (context, box) {
                final size = box.maxWidth.clamp(22.0, 34.0).toDouble();
                final shape = MaterialShapeBorder(
                  shape: MaterialShapes.cookie9Sided,
                  side: isToday
                      ? BorderSide(
                          color: recorded
                              ? absenceAccent(context, excused: false)
                              : cs.primary,
                          width: 1.5,
                        )
                      : BorderSide.none,
                );
                return Center(
                  child: AnimatedContainer(
                    duration: context.motion(Motion.short),
                    curve: Motion.effects,
                    decoration: ShapeDecoration(color: bg, shape: shape),
                    child: SizedBox.square(
                      dimension: size,
                      child: Center(
                        child: Padding(
                          padding: const JournalInsets.symmetric(horizontal: 2),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$day',
                              style: tt.labelMedium?.copyWith(
                                color: fg,
                                fontWeight: recorded || isToday
                                    ? JournalType.heading
                                    : FontWeight.w400,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
    }

    final grid = Column(
      key: ValueKey('${_month.year}-${_month.month}'),
      children: [
        for (var r = 0; r < rowCount; r++)
          Padding(
            padding: const JournalInsets.only(bottom: _gap),
            child: Row(
              children: [
                for (var c = 0; c < 7; c++) ...[
                  if (c > 0) const SizedBox(width: _gap),
                  Expanded(child: cell(r * 7 + c)),
                ],
              ],
            ),
          ),
      ],
    );

    return SegmentCard(
      index: 0,
      count: 1,
      child: Padding(
        padding: const JournalInsets.fromLTRB(8, 8, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Предыдущий месяц',
                  icon: const Icon(Icons.chevron_left_rounded),
                  onPressed: () => _shift(-1),
                ),
                Expanded(
                  child: Semantics(
                    button: !_isCurrent,
                    label: _isCurrent
                        ? monthYear(_month)
                        : '${monthYear(_month)}. Вернуться к текущему месяцу',
                    excludeSemantics: true,
                    child: InkWell(
                      onTap: _isCurrent ? null : _toCurrent,
                      borderRadius: BorderRadius.circular(
                        JournalLayout.tileRadius,
                      ),
                      child: Padding(
                        padding: const JournalInsets.symmetric(vertical: 4),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Swap(
                              alignment: Alignment.center,
                              child: Text(
                                monthYear(_month),
                                key: ValueKey(key),
                                style: tt.titleMedium?.copyWith(
                                  fontWeight: JournalType.heading,
                                ),
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              data.totalHours == 0
                                  ? 'Пропусков нет'
                                  : '${hoursText(data.totalHours)} · ${daysText(dayCount)} с пропусками',
                              textAlign: TextAlign.center,
                              style: tt.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
                IconButton.filledTonal(
                  tooltip: 'Следующий месяц',
                  icon: const Icon(Icons.chevron_right_rounded),
                  onPressed: _isCurrent ? null : () => _shift(1),
                ),
              ],
            ),
            const SizedBox(height: 8),
            const CalendarWeekdays(),
            const SizedBox(height: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (d) {
                final v = d.primaryVelocity ?? 0;
                if (v < -280) _shift(1);
                if (v > 280) _shift(-1);
              },
              child: AnimatedSwitcher(
                duration: context.motion(Motion.medium),
                switchInCurve: Motion.decelerate,
                transitionBuilder: (child, anim) => FadeTransition(
                  opacity: anim,
                  child: SlideTransition(
                    position: anim.drive(
                      Tween<Offset>(
                        begin: Offset(0.035 * _direction, 0),
                        end: Offset.zero,
                      ),
                    ),
                    transformHitTests: false,
                    child: child,
                  ),
                ),
                // Два месяца не накладывают числа друг на друга.
                layoutBuilder: (current, _) =>
                    ClipRect(child: current ?? const SizedBox.shrink()),
                child: grid,
              ),
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                Text(
                  'меньше',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: 8),
                for (final k in const [0.0, 0.3, 0.6, 1.0])
                  Container(
                    width: 18,
                    height: 18,
                    margin: const JournalInsets.only(right: 4),
                    decoration: ShapeDecoration(
                      color: k == 0
                          ? cs.surfaceContainerHigh
                          : Color.lerp(
                              cs.surfaceContainerLow,
                              absenceTone(context, excused: false).bg,
                              .52 + .48 * k,
                            )!,
                      shape: expressiveShape(JournalShape.cookie),
                    ),
                  ),
                const SizedBox(width: 4),
                Text(
                  'больше',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
