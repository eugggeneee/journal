import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/heatmap.dart';
import 'heat_cell_motion.dart';
import '../app/record_day.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/reveal.dart';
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
    this.animateEntrance = true,
    this.recordsToken,
    this.initialMonth,
    this.onMonthChanged,
  });
  final AppStore store;
  final bool animateEntrance;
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
  final _months = MonthAbsenceCache();
  // Один шаг на жест, даже при возврате к сегодняшнему месяцу через несколько лет.
  int _turn = 0;

  bool get _isCurrent {
    final n = journalNow();
    return _month.year == n.year && _month.month == n.month;
  }

  void _shift(int delta) {
    if (delta > 0 && _isCurrent) return;
    Haptics.selection();
    setState(() {
      _turn += delta.sign;
      _month = DateTime(_month.year, _month.month + delta);
    });
    widget.onMonthChanged?.call(_month);
  }

  void _toCurrent() {
    if (_isCurrent) return;
    Haptics.selection();
    final n = journalNow();
    setState(() {
      _turn += DateTime(n.year, n.month).isAfter(_month) ? 1 : -1;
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
    final open = RecordDayScope.of(context);
    final store = widget.store;
    void follow(BuildContext ctx, String subject) {
      if (!mounted || !popCurrentJournalOverlay<void>(ctx)) return;
      final matches = store.absences.where(
        (a) => sameDay(a.date, date) && a.subject == subject,
      );
      open?.call(
        RecordDay(
          date,
          group: store.settings.group,
          absence: matches.length == 1 ? matches.single : null,
        ),
      );
    }

    showAdaptiveSheet<void>(
      context,
      (ctx) => SheetScaffold(
        title: longDate(date),
        subtitle: hoursMissed(hours),
        children: [
          JournalGroup(
            key: const ValueKey('absence-day-subjects-group'),
            children: [
              for (final e in subjects.entries)
                Semantics(
                  hint: open == null
                      ? null
                      : 'Открыть расписание на дату пропуска',
                  child: InkWell(
                    onTap: open == null ? null : () => follow(ctx, e.key),
                    child: Padding(
                      padding: const JournalInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          ExcludeSemantics(
                            child: Icon(
                              Icons.book_outlined,
                              color: ctx.cs.onSurfaceVariant,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              e.key,
                              style: ctx.tt.titleSmall?.copyWith(
                                fontWeight: JournalType.emphasis,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Pill(hoursText(e.value), tone: neutralTone(ctx)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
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
    final data = _months.read(widget.store.absences, _month);
    final leading = DateTime(_month.year, _month.month, 1).weekday - 1;
    final days = data.daysInMonth;
    final rowCount = ((leading + days) / 7).ceil();
    final now = journalNow();
    final dayCount = data.hoursByDay.length;
    final summary = data.totalHours == 0
        ? 'Пропусков нет'
        : '${hoursText(data.totalHours)} · ${daysText(dayCount)} с пропусками';
    final absence = absenceTone(context, excused: false);
    final textScaler = MediaQuery.textScalerOf(context);
    final dateStyle = tt.labelMedium;
    final hoursStyle = tt.labelSmall;
    final dateExtent = textScaler.scale(dateStyle?.fontSize ?? 14) + 18;
    final hoursExtent =
        textScaler.scale(hoursStyle?.fontSize ?? 12) *
        (hoursStyle?.height ?? 1.4);
    // Одинаковая высота всей недели: часы не сдвигают соседние даты.
    final extent = (dateExtent + hoursExtent + 6).clamp(48.0, double.infinity);
    Color fill(double k) => k == 0
        ? cs.surfaceContainerLow
        : Color.lerp(cs.surfaceContainerLow, absence.bg, .52 + .48 * k)!;
    // И ячейки, и легенда используют одну шкалу: чем больше нагрузка,
    // тем круглее форма. На обычных днях не рисуем лишнюю плитку.
    ShapeBorder shape(
      double k,
      double size, [
      BorderSide side = BorderSide.none,
    ]) => RoundedRectangleBorder(
      side: side,
      borderRadius: BorderRadius.circular(size * (.14 + .36 * k)),
    );

    Widget cell(int index) {
      final day = index - leading + 1;
      if (day < 1 || day > days) return SizedBox(height: extent);
      final k = data.intensity(day);
      final hours = data.hoursByDay[day] ?? 0;
      final recorded = hours > 0;
      final isToday = _isCurrent && day == now.day;
      final tap = recorded ? () => _openDay(context, data, day) : null;
      return SizedBox(
        height: extent,
        child: Semantics(
          button: recorded,
          onTap: tap,
          label: recorded
              ? '$day-е число, ${hoursMissed(hours)}'
              : '$day-е число, пропусков нет',
          value: isToday ? 'Сегодня' : null,
          excludeSemantics: true,
          child: InkWell(
            onTap: tap,
            borderRadius: BorderRadius.circular(JournalLayout.shapeM),
            child: LayoutBuilder(
              builder: (context, box) {
                final size = dateExtent.clamp(0.0, box.maxWidth).toDouble();
                // A data transition has two independent coordinates: occupancy
                // changes the height/opacity; relative hours change the radius
                // and tint. Sample current palette roles at paint time, not
                // from the previous frame of the global theme animation.
                final target = Offset(recorded ? 1 : 0, k);
                final contents = Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$day',
                          style: dateStyle?.copyWith(
                            color: recorded ? absence.fg : cs.onSurface,
                            fontWeight: recorded || isToday
                                ? JournalType.heading
                                : FontWeight.w400,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                    if (recorded)
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            '$hours ч',
                            style: hoursStyle?.copyWith(
                              color: absence.fg,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ),
                  ],
                );
                Widget paint(Offset data, Widget? child) {
                  final presence = data.dx;
                  final intensity = data.dy;
                  final color = fill(intensity);
                  final radius = size * (.14 + .36 * intensity);
                  final relaxed = Radius.circular(radius);
                  final fold = 4 * presence * (1 - presence);
                  final tucked = Radius.elliptical(
                    radius * (1 - .64 * fold),
                    radius * (1 - .28 * fold),
                  );
                  final side = isToday
                      ? BorderSide(
                          color: Color.lerp(cs.primary, absence.fg, presence)!,
                          width: 1.5,
                        )
                      : BorderSide.none;
                  return Container(
                    width: math.max(0.0, math.min(box.maxWidth - 2, size + 5)),
                    height: size + (extent - 4 - size) * presence,
                    decoration: ShapeDecoration(
                      color: presence <= 0
                          ? null
                          : color.withValues(alpha: color.a * presence),
                      shape: RoundedRectangleBorder(
                        side: side,
                        // The surface gathers on one diagonal as a day fills;
                        // its measured height, hours and bright ink stay honest.
                        borderRadius: BorderRadiusDirectional.only(
                          topStart: relaxed,
                          bottomEnd: relaxed,
                          topEnd: tucked,
                          bottomStart: tucked,
                        ),
                      ),
                    ),
                    padding: const JournalInsets.symmetric(
                      horizontal: 2,
                      vertical: 2,
                    ),
                    child: child,
                  );
                }

                return Center(
                  child: HeatCellMotion(
                    target: target,
                    builder: (_, data, child) => paint(data, child),
                    child: contents,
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
          Row(
            children: [
              for (var c = 0; c < 7; c++) Expanded(child: cell(r * 7 + c)),
            ],
          ),
      ],
    );

    return SegmentCard(
      appear: widget.animateEntrance,
      index: 0,
      count: 1,
      child: Padding(
        padding: const JournalInsets.fromLTRB(10, 10, 10, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const JournalInsets.symmetric(
                horizontal: 4,
                vertical: 5,
              ),
              decoration: BoxDecoration(
                color: cs.surfaceContainer,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Row(
                children: [
                  IconButton.filledTonal(
                    tooltip: 'Предыдущий месяц',
                    icon: const Icon(Icons.chevron_left_rounded),
                    onPressed: () => _shift(-1),
                  ),
                  Expanded(
                    child: Semantics(
                      button: !_isCurrent,
                      value: summary,
                      onTap: _isCurrent ? null : _toCurrent,
                      label: _isCurrent
                          ? monthYear(_month)
                          : '${monthYear(_month)}. Вернуться к текущему месяцу',
                      excludeSemantics: true,
                      child: InkWell(
                        onTap: _isCurrent ? null : _toCurrent,
                        excludeFromSemantics: true,
                        borderRadius: BorderRadius.circular(
                          JournalLayout.tileRadius,
                        ),
                        child: Container(
                          constraints: const BoxConstraints(
                            minHeight: JournalLayout.touchTarget,
                          ),
                          alignment: Alignment.center,
                          padding: const JournalInsets.symmetric(vertical: 4),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Swap(
                                alignment: Alignment.center,
                                child: Text(
                                  monthYear(_month),
                                  key: ValueKey((_month.year, _month.month)),
                                  textAlign: TextAlign.center,
                                  style: tt.titleMedium?.copyWith(
                                    fontWeight: JournalType.heading,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                summary,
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
            ),
            const SizedBox(height: 8),
            const CalendarWeekdays(),
            const SizedBox(height: 4),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onHorizontalDragEnd: (d) {
                final direction = Directionality.of(context);
                final v =
                    (d.primaryVelocity ?? 0) *
                    (direction == TextDirection.ltr ? 1 : -1);
                if (v < -280) _shift(1);
                if (v > 280) _shift(-1);
              },
              // Доступен только показанный месяц. При быстрых нажатиях
              // календарь слегка пружинит, но даты не гаснут и не двоятся.
              child: MotionValue.sampled(
                target: _turn.toDouble(),
                speed: MotionSpeed.fast,
                builder: (context, _, velocity, page) {
                  final sign = Directionality.of(context) == TextDirection.ltr
                      ? 1.0
                      : -1.0;
                  final displacement =
                      sign * 5 * velocity / (5 + velocity.abs());
                  return Transform.translate(
                    key: const ValueKey('absence-calendar-travel'),
                    offset: Offset(displacement, 0),
                    child: page,
                  );
                },
                child: grid,
              ),
            ),
            const SizedBox(height: 4),
            Wrap(
              alignment: WrapAlignment.end,
              crossAxisAlignment: WrapCrossAlignment.center,
              runSpacing: 4,
              children: [
                Text(
                  'меньше',
                  style: tt.labelSmall?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(width: 8),
                for (final k in const [0.3, 0.6, 1.0])
                  Container(
                    width: 18,
                    height: 18,
                    margin: const JournalInsets.only(right: 4),
                    decoration: ShapeDecoration(
                      color: fill(k),
                      shape: shape(k, 18),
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
