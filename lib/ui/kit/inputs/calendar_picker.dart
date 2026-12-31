import 'package:material_ui/material_ui.dart';

import '../../../core/dates.dart';
import '../../../core/haptics.dart';
import '../animation/motion.dart';
import '../animation/physical_motion.dart';
import '../animation/reveal.dart';
import '../foundation/journal_theme.dart';
import '../sheets/sheet.dart';

// Календари Journal в стиле Material 3 Expressive.
//
// Здесь две поверхности на общих деталях:
//  • showRangePicker — полноэкранный выбор периода. Список месяцев идёт до самого нижнего края экрана
//    и проезжает под индикатором жеста «домой», а последний месяц останавливается над ним.
//  • showDayPicker — шторка выбора одной даты с листанием месяцев.
// Выбранные дни — «пилюли» цвета primary, диапазон — полоса primaryContainer с округлёнными концами
// в каждой строке недели, сегодняшний день отмечен кольцом.

const double _kRow = 52;
const double _kDisc = 42;
const double _kMonthTitle = 56;
const double _kMonthGap = 8;

DateTime _monthStart(DateTime d) => DateTime(d.year, d.month);

int _monthsBetween(DateTime a, DateTime b) =>
    (b.year - a.year) * 12 + b.month - a.month;

int _rowsIn(DateTime month) {
  final lead = DateTime(month.year, month.month, 1).weekday - 1;
  return ((lead + monthEnd(month).day) / 7).ceil();
}

double _monthHeight(DateTime month) =>
    _kMonthTitle + _rowsIn(month) * _kRow + _kMonthGap;

/// Подписи дней недели: будни и выходные разными оттенками.
class CalendarWeekdays extends StatelessWidget {
  const CalendarWeekdays({super.key});

  static const _names = ['Пн', 'Вт', 'Ср', 'Чт', 'Пт', 'Сб', 'Вс'];

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return ExcludeSemantics(
      child: Row(
        children: [
          for (var c = 0; c < 7; c++)
            Expanded(
              child: Center(
                child: Text(
                  _names[c],
                  style: context.tt.labelMedium?.copyWith(
                    color: c >= 5 ? cs.error : cs.onSurfaceVariant,
                    fontWeight: JournalType.emphasis,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Один день календаря: круглая «пилюля» выбора, полоса диапазона и кольцо сегодняшнего дня.
class CalendarDayCell extends StatelessWidget {
  const CalendarDayCell({
    super.key,
    required this.date,
    required this.onTap,
    this.enabled = true,
    this.isToday = false,
    this.isStart = false,
    this.isEnd = false,
    this.inBand = false,
    this.roundLeft = false,
    this.roundRight = false,
  });

  final DateTime date;
  final VoidCallback onTap;
  final bool enabled;
  final bool isToday;
  final bool isStart;
  final bool isEnd;

  /// День лежит внутри выбранного периода (полоса под числом).
  final bool inBand;

  /// Полоса закругляется слева/справа: в начале и конце строки недели и месяца.
  final bool roundLeft;
  final bool roundRight;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final filled = isStart || isEnd;
    final Color fg = inBand
        ? cs.onPrimaryContainer
        : enabled
        ? cs.onSurface
        : cs.onSurface.withValues(alpha: 0.38);
    final label = StringBuffer(
      isToday ? 'Сегодня, ${longDate(date)}' : longDate(date),
    );
    if (isStart && isEnd) {
      label.write(', выбрано');
    } else if (isStart) {
      label.write(', начало периода');
    } else if (isEnd) {
      label.write(', конец периода');
    } else if (inBand) {
      label.write(', в периоде');
    }
    final band = inBand && !(isStart && isEnd);
    Widget number(Color color, double selectedAmount) => Text(
      '${date.day}',
      style: context.tt.titleSmall?.copyWith(
        color: color,
        fontWeight: isToday
            ? JournalType.heading
            : FontWeight.lerp(
                FontWeight.w500,
                JournalType.heading,
                selectedAmount.clamp(0, 1),
              ),
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
    return Semantics(
      button: true,
      enabled: enabled,
      selected: filled || inBand,
      label: label.toString(),
      onTap: enabled ? onTap : null,
      excludeSemantics: true,
      child: SizedBox(
        height: _kRow,
        child: LayoutBuilder(
          builder: (context, box) {
            final half = box.maxWidth / 2;
            return Stack(
              alignment: Alignment.center,
              children: [
                if (band)
                  PositionedDirectional(
                    start: isStart ? half : 0,
                    end: isEnd ? half : 0,
                    top: (_kRow - _kDisc) / 2,
                    height: _kDisc,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        color: cs.primaryContainer,
                        borderRadius: BorderRadiusDirectional.horizontal(
                          start: Radius.circular(roundLeft ? _kDisc / 2 : 0),
                          end: Radius.circular(roundRight ? _kDisc / 2 : 0),
                        ),
                      ),
                    ),
                  ),
                if (isToday && !filled)
                  DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: inBand ? cs.onPrimaryContainer : cs.primary,
                        width: 1.5,
                      ),
                    ),
                    child: const SizedBox.square(dimension: _kDisc),
                  ),
                // Одна граница меняет фон и цвет цифры. У числа только
                // один экземпляр: оно не сдвигается и не дублируется в дереве.
                SizedBox(
                  width: _kDisc + 6,
                  height: _kRow,
                  child: MotionValue(
                    target: filled ? 1 : 0,
                    speed: MotionSpeed.fast,
                    builder: (context, amount, _) {
                      final base = box.maxWidth.clamp(0.0, _kDisc);
                      final radius = amount.clamp(0.0, 1.06) * (base / 2);
                      final t = amount.clamp(0.0, 1.0);
                      final arch = 4 * t * (1 - t);
                      final flex = MotionPolicy.levelOf(context) == 0
                          ? arch * arch
                          : 0.0;
                      final sx = 1 + .21 * flex, sy = 1 - .13 * flex;
                      final glyph = Center(
                        child: number(amount >= 1 ? cs.onPrimary : fg, amount),
                      );
                      return Stack(
                        alignment: Alignment.center,
                        fit: StackFit.expand,
                        children: [
                          if (radius > 0)
                            Center(
                              child: Transform.scale(
                                key: const ValueKey('calendar-disc-pose'),
                                scaleX: sx,
                                scaleY: sy,
                                child: SizedBox.square(
                                  dimension: radius * 2,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      color: cs.primary,
                                      shape: BoxShape.circle,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          if (radius > 0 && amount < 1)
                            ShaderMask(
                              blendMode: BlendMode.srcIn,
                              shaderCallback: (bounds) => RadialGradient(
                                colors: [cs.onPrimary, cs.onPrimary, fg, fg],
                                stops: const [0, .985, 1, 1],
                                radius: radius / bounds.shortestSide,
                                transform: flex == 0
                                    ? null
                                    : _InkStretch(sx, sy),
                              ).createShader(bounds),
                              child: glyph,
                            )
                          else
                            glyph,
                        ],
                      );
                    },
                  ),
                ),
                Positioned.fill(
                  child: Material(
                    type: MaterialType.transparency,
                    child: InkResponse(
                      onTap: enabled ? onTap : null,
                      containedInkWell: true,
                      highlightShape: BoxShape.circle,
                      customBorder: const CircleBorder(),
                      radius: _kDisc / 2 + 4,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

// Paint the selected part of the one numeral through the very same ellipse
// as its disc, rather than stretching text or running a second color clock.
class _InkStretch extends GradientTransform {
  const _InkStretch(this.x, this.y);
  final double x, y;

  @override
  Matrix4 transform(Rect bounds, {TextDirection? textDirection}) =>
      Matrix4.diagonal3Values(x, y, 1)..setTranslationRaw(
        bounds.center.dx * (1 - x),
        bounds.center.dy * (1 - y),
        0,
      );
}

/// Сетка одного месяца. [start] и [end] задают выбранный период; если [end] == null
/// или он совпадает с [start], выбран один день.
class CalendarMonthGrid extends StatelessWidget {
  const CalendarMonthGrid({
    super.key,
    required this.month,
    required this.first,
    required this.last,
    required this.onTap,
    this.start,
    this.end,
    this.minRows = 0,
    this.currentDay = today,
  });

  final DateTime month;
  final DateTime first;
  final DateTime last;
  final DateTime? start;
  final DateTime? end;
  final ValueChanged<DateTime> onTap;

  /// Минимальное число строк: шторке нужна постоянная высота, чтобы страницы не «прыгали».
  final int minRows;
  final DateTime Function() currentDay;

  @override
  Widget build(BuildContext context) {
    final lead = DateTime(month.year, month.month, 1).weekday - 1;
    final days = monthEnd(month).day;
    final rows = _rowsIn(month) < minRows ? minRows : _rowsIn(month);
    final now = currentDay();
    final s = start;
    final e = end;
    final bandStart = (s != null && e != null && !sameDay(s, e)) ? s : null;
    final bandEnd = bandStart == null ? null : e;

    Widget cell(int index) {
      final day = index - lead + 1;
      if (day < 1 || day > days) return const SizedBox(height: _kRow);
      final date = DateTime(month.year, month.month, day);
      final column = index % 7;
      return CalendarDayCell(
        date: date,
        enabled: !date.isBefore(first) && !date.isAfter(last),
        isToday: sameDay(date, now),
        isStart: s != null && sameDay(date, s),
        isEnd:
            (e != null && sameDay(date, e)) ||
            (e == null && s != null && sameDay(date, s)),
        inBand:
            bandStart != null &&
            bandEnd != null &&
            !date.isBefore(bandStart) &&
            !date.isAfter(bandEnd),
        roundLeft: column == 0 || day == 1,
        roundRight: column == 6 || day == days,
        onTap: () => onTap(date),
      );
    }

    return Column(
      children: [
        for (var r = 0; r < rows; r++)
          Row(
            children: [
              for (var c = 0; c < 7; c++) Expanded(child: cell(r * 7 + c)),
            ],
          ),
      ],
    );
  }
}

// ───────────────────────── выбор периода ─────────────────────────

/// Полноэкранный выбор периода. Возвращает null, если пользователь закрыл экран.
Future<DateTimeRange?> showRangePicker(
  BuildContext context, {
  required DateTimeRange initial,
  String title = 'Период',
  DateTime? first,
  DateTime? last,
  DateTime Function() currentDay = today,
}) {
  final page = _RangePage(
    initial: initial,
    title: title,
    currentDay: currentDay,
    first: dateOnly(first ?? DateTime(2020)),
    last: dateOnly(last ?? DateTime(2100)),
  );
  return Navigator.of(
    context,
  ).push<DateTimeRange>(MaterialPageRoute<DateTimeRange>(builder: (_) => page));
}

class _RangePage extends StatefulWidget {
  const _RangePage({
    required this.initial,
    required this.title,
    required this.first,
    required this.last,
    required this.currentDay,
  });
  final DateTimeRange initial;
  final String title;
  final DateTime first;
  final DateTime last;
  final DateTime Function() currentDay;

  @override
  State<_RangePage> createState() => _RangePageState();
}

class _RangePageState extends State<_RangePage> {
  late DateTime? _start = dateOnly(widget.initial.start);
  late DateTime? _end = dateOnly(widget.initial.end);
  late final DateTime _firstMonth = _monthStart(widget.first);
  late final int _count =
      _monthsBetween(_firstMonth, _monthStart(widget.last)) + 1;
  late final ScrollController _scroll = ScrollController(
    initialScrollOffset: _offsetOf(_start ?? widget.currentDay()),
  );

  DateTime _monthAt(int i) => DateTime(_firstMonth.year, _firstMonth.month + i);

  /// Отступ начала месяца с датой [d]: высоты месяцев известны заранее, поэтому прокрутка точная.
  double _offsetOf(DateTime d) {
    final index = _monthsBetween(
      _firstMonth,
      _monthStart(d),
    ).clamp(0, _count - 1).toInt();
    var offset = 0.0;
    for (var i = 0; i < index; i++) {
      offset += _monthHeight(_monthAt(i));
    }
    return offset;
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  void _reveal(DateTime d) {
    if (!_scroll.hasClients) return;
    final target = _offsetOf(d)
        .clamp(0.0, _scroll.position.maxScrollExtent)
        .toDouble();
    if (context.reduceMotion) {
      _scroll.jumpTo(target);
    } else {
      _scroll.animateTo(
        target,
        duration: Motion.page,
        curve: Motion.emphasized,
      );
    }
  }

  void _tap(DateTime d) {
    Haptics.selection();
    setState(() {
      final s = _start;
      if (s == null || _end != null) {
        _start = d;
        _end = null;
      } else if (d.isBefore(s)) {
        _start = d;
      } else {
        _end = d;
      }
    });
  }

  void _preset(DateTime a, DateTime b) {
    Haptics.selection();
    setState(() {
      _start = a;
      _end = b;
    });
    _reveal(a);
  }

  void _done() {
    final s = _start;
    if (s == null) return;
    if (popCurrentJournalOverlay<DateTimeRange>(
      context,
      DateTimeRange(start: s, end: _end ?? s),
    )) {
      Haptics.light();
    }
  }

  String get _summary {
    final s = _start;
    final e = _end;
    if (s == null) return 'Выберите даты';
    if (e == null || sameDay(s, e))
      return e == null ? '${shortDate(s)} — …' : shortDate(s);
    return '${shortDate(s)} – ${shortDate(e)}';
  }

  String get _caption {
    final s = _start;
    final e = _end;
    if (s == null) return 'Нажмите на первый день периода';
    if (e == null) return 'Теперь нажмите на последний день';
    return daysText(dayDiff(e, s) + 1);
  }

  List<(String, DateTime, DateTime)> _presets() {
    final t = widget.currentDay();
    final weekStart = addDays(t, -(t.weekday - 1));
    return [
      ('Эта неделя', weekStart, addDays(weekStart, 6)),
      ('Следующая', addDays(weekStart, 7), addDays(weekStart, 13)),
      ('14 дней', t, addDays(t, 13)),
      ('30 дней', t, addDays(t, 29)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final presets = _presets();
    final bottom = MediaQuery.paddingOf(context).bottom;
    return Scaffold(
      backgroundColor: cs.surface,
      body: SafeArea(
        top: true,
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: Column(
              children: [
                Padding(
                  padding: const JournalInsets.fromLTRB(4, 4, 16, 0),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Закрыть',
                        icon: const Icon(Icons.close_rounded),
                        onPressed: () =>
                            popCurrentJournalOverlay<void>(context),
                      ),
                      Expanded(
                        child: Semantics(
                          header: true,
                          child: Text(
                            widget.title,
                            style: context.tt.titleMedium?.copyWith(
                              fontWeight: JournalType.emphasis,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'К сегодняшнему дню',
                        icon: const Icon(Icons.today_rounded),
                        onPressed: () {
                          Haptics.selection();
                          _reveal(widget.currentDay());
                        },
                      ),
                      const SizedBox(width: 4),
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size(64, 44),
                        ),
                        onPressed: _start == null ? null : _done,
                        child: const Text('Готово'),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const JournalInsets.fromLTRB(24, 12, 24, 4),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Swap(
                      child: Text(
                        _summary,
                        key: ValueKey(_summary),
                        style: context.tt.headlineMedium?.copyWith(
                          fontWeight: JournalType.heading,
                          letterSpacing: -0.5,
                        ),
                      ),
                    ),
                  ),
                ),
                Padding(
                  padding: const JournalInsets.fromLTRB(24, 0, 24, 12),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Swap(
                      child: Text(
                        _caption,
                        key: ValueKey(_caption),
                        style: context.tt.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ),
                ),
                SizedBox(
                  height: 48,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const JournalInsets.symmetric(horizontal: 16),
                    itemCount: presets.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 8),
                    itemBuilder: (context, i) {
                      final p = presets[i];
                      final on =
                          _start != null &&
                          _end != null &&
                          sameDay(_start!, p.$2) &&
                          sameDay(_end!, p.$3);
                      return Center(
                        child: ChoiceChip(
                          label: Text(p.$1),
                          selected: on,
                          showCheckmark: false,
                          selectedColor: cs.secondaryContainer,
                          onSelected: (_) {
                            final current = _presets()[i];
                            _preset(current.$2, current.$3);
                          },
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(height: 8),
                const Padding(
                  padding: JournalInsets.symmetric(horizontal: 12),
                  child: CalendarWeekdays(),
                ),
                const SizedBox(height: 8),
                Divider(
                  height: 1,
                  color: cs.outlineVariant.withValues(alpha: 0.6),
                ),
                Expanded(
                  child: EdgeFade(
                    child: ListView.builder(
                      controller: _scroll,
                      padding: JournalInsets.fromLTRB(12, 0, 12, 16 + bottom),
                      itemCount: _count,
                      itemBuilder: (context, i) {
                        final month = _monthAt(i);
                        return SizedBox(
                          height: _monthHeight(month),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                height: _kMonthTitle,
                                child: Padding(
                                  padding: const JournalInsets.fromLTRB(
                                    12,
                                    8,
                                    12,
                                    0,
                                  ),
                                  child: Align(
                                    alignment: Alignment.bottomLeft,
                                    child: Semantics(
                                      header: true,
                                      child: Text(
                                        monthYear(month),
                                        style: context.tt.titleMedium?.copyWith(
                                          color: cs.primary,
                                          fontWeight: JournalType.heading,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                              CalendarMonthGrid(
                                month: month,
                                currentDay: widget.currentDay,
                                first: widget.first,
                                last: widget.last,
                                start: _start,
                                end: _end,
                                onTap: _tap,
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── выбор одной даты ─────────────────────────

/// Шторка выбора даты: месяцы листаются свайпом или стрелками. Возвращает null при закрытии.
Future<DateTime?> showDayPicker(
  BuildContext context,
  DateTime initial, {
  DateTime? first,
  DateTime? last,
  DateTime Function() currentDay = today,
}) {
  final a = dateOnly(first ?? DateTime(2020));
  final b = dateOnly(last ?? DateTime(2100));
  final init = dateOnly(initial);
  return showAdaptiveSheet<DateTime>(
    context,
    (ctx) => _DaySheet(
      initial: init.isBefore(a) ? a : (init.isAfter(b) ? b : init),
      first: a,
      last: b,
      currentDay: currentDay,
    ),
  );
}

class _DaySheet extends StatefulWidget {
  const _DaySheet({
    required this.initial,
    required this.first,
    required this.last,
    required this.currentDay,
  });
  final DateTime initial;
  final DateTime first;
  final DateTime last;
  final DateTime Function() currentDay;

  @override
  State<_DaySheet> createState() => _DaySheetState();
}

class _DaySheetState extends State<_DaySheet> {
  late DateTime _selected = widget.initial;
  late final DateTime _firstMonth = _monthStart(widget.first);
  late final int _count =
      _monthsBetween(_firstMonth, _monthStart(widget.last)) + 1;
  late int _page = _monthsBetween(_firstMonth, _monthStart(widget.initial));
  late final PageController _pc = PageController(initialPage: _page);

  int? _destination;
  int _trip = 0;
  bool get _quiet =>
      context.reduceMotion ||
      MediaQuery.accessibleNavigationOf(context) ||
      !TickerMode.valuesOf(context).enabled;
  int get _buttonMonth => _destination ?? _page;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pending = _destination;
    final trip = _trip;
    if (_quiet && pending != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            _quiet &&
            _trip == trip &&
            _destination == pending &&
            _pc.hasClients) {
          _pc.jumpToPage(pending);
          setState(() => _destination = null);
          _trip++;
        }
      });
    }
  }

  DateTime _monthAt(int i) => DateTime(_firstMonth.year, _firstMonth.month + i);

  @override
  void dispose() {
    _pc.dispose();
    super.dispose();
  }

  void _go(int index, {bool haptic = true}) {
    final i = index.clamp(0, _count - 1);
    if (!_pc.hasClients || i == _buttonMonth) return;
    if (haptic) Haptics.selection();
    final trip = ++_trip;
    // «Сегодня» не прокручивает годы страниц за долю секунды.
    if (_quiet || (i - (_pc.page ?? _page.toDouble())).abs() > 2.5) {
      _pc.jumpToPage(i);
      if (_destination != null) setState(() => _destination = null);
      return;
    }
    setState(() => _destination = i);
    _pc
        .animateToPage(i, duration: Motion.page, curve: Motion.dayPageCurve)
        .whenComplete(() {
          if (mounted && _trip == trip && _destination == i) {
            setState(() => _destination = null);
          }
        });
  }

  void _today() {
    final t = widget.currentDay();
    if (t.isBefore(widget.first) || t.isAfter(widget.last)) return;
    Haptics.selection();
    setState(() => _selected = t);
    _go(_monthsBetween(_firstMonth, _monthStart(t)), haptic: false);
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final month = _monthAt(_page);
    final compact =
        MediaQuery.sizeOf(context).width - 48 <
        MediaQuery.textScalerOf(context).scale(14) * 13;
    return SheetScaffold(
      title: 'Выберите дату',
      subtitle: dayCaption(_selected, relativeTo: widget.currentDay()),
      footer: OverflowBar(
        alignment: MainAxisAlignment.spaceBetween,
        overflowAlignment: OverflowBarAlignment.end,
        overflowSpacing: 4,
        children: [
          if (compact)
            TextButton(
              style: TextButton.styleFrom(
                padding: const JournalInsets.symmetric(horizontal: 6),
              ),
              onPressed: _today,
              child: const Text('Сегодня'),
            )
          else
            TextButton.icon(
              onPressed: _today,
              icon: const Icon(Icons.today_rounded),
              label: const Text('Сегодня'),
            ),
          FilledButton(
            style: compact
                ? FilledButton.styleFrom(
                    padding: const JournalInsets.symmetric(horizontal: 12),
                  )
                : null,
            onPressed: () {
              if (popCurrentJournalOverlay<DateTime>(context, _selected))
                Haptics.light();
            },
            child: const Text('Готово'),
          ),
        ],
      ),
      children: [
        Row(
          children: [
            IconButton.filledTonal(
              tooltip: 'Предыдущий месяц',
              icon: const Icon(Icons.chevron_left_rounded),
              onPressed: _buttonMonth > 0 ? () => _go(_buttonMonth - 1) : null,
            ),
            Expanded(
              child: Center(
                child: Swap(
                  alignment: Alignment.center,
                  child: Text(
                    monthYear(month),
                    key: ValueKey(monthKey(month)),
                    style: context.tt.titleMedium?.copyWith(
                      fontWeight: JournalType.heading,
                      color: cs.primary,
                    ),
                  ),
                ),
              ),
            ),
            IconButton.filledTonal(
              tooltip: 'Следующий месяц',
              icon: const Icon(Icons.chevron_right_rounded),
              onPressed: _buttonMonth < _count - 1
                  ? () => _go(_buttonMonth + 1)
                  : null,
            ),
          ],
        ),
        const SizedBox(height: 12),
        const CalendarWeekdays(),
        const SizedBox(height: 4),
        SizedBox(
          height: _kRow * 6,
          child: PageView.builder(
            controller: _pc,
            itemCount: _count,
            onPageChanged: (i) => setState(() => _page = i),
            itemBuilder: (context, i) => CalendarMonthGrid(
              month: _monthAt(i),
              currentDay: widget.currentDay,
              first: widget.first,
              last: widget.last,
              start: _selected,
              end: _selected,
              minRows: 6,
              onTap: (d) {
                Haptics.selection();
                setState(() => _selected = d);
              },
            ),
          ),
        ),
      ],
    );
  }
}
