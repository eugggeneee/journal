import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
import '../kit/components/shapes.dart';
import '../kit/components/overview.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';

/// Предупреждения о лимитах над счётчиками.
///
/// Месяц: с 7 часов без уважительной причины — «лимит близко», с 10 — «лимит достигнут» (его можно скрыть крестиком до конца месяца).
/// Семестр: с 62 часов — «лимит близко», с 72 — «лимит достигнут»; оба скрываются крестиком до следующего уровня.
/// С нового месяца (или семестра) счётчики начинаются заново, скрытые предупреждения возвращаются сами.
class LimitBanners extends StatelessWidget {
  const LimitBanners({
    super.key,
    required this.monthHours,
    required this.semesterHours,
    required this.semester,
  });
  final int monthHours;
  final int semesterHours;
  final Semester semester;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = journalNow();
    final monthKeyStr = monthDismissKey(now);
    final semKeyStr = semesterDismissKey(semester);

    final monthLevel = limitLevel(
      monthHours,
      warnFrom: kMonthWarnFrom,
      limit: kMonthLimit,
    );
    final semLevel = limitLevel(
      semesterHours,
      warnFrom: kSemesterWarnFrom,
      limit: kSemesterLimit,
    );

    final items = <Widget>[];

    if (monthLevel == LimitLevel.reached &&
        store.dismissedLevel(monthKeyStr) < LimitLevel.reached.index) {
      items.add(
        _Banner(
          key: ValueKey('m-reached-$monthKeyStr'),
          kind: _BannerKind.reached,
          title: 'Лимит месяца',
          text: monthHours == kMonthLimit
              ? 'Набрано ${hoursText(monthHours)} без уважительной причины за ${_monthName(now)}'
              : 'Набрано ${hoursText(monthHours)} без уважительной причины — лимит $kMonthLimit ч превышен',
          onClose: () =>
              _dismiss(context, store, monthKeyStr, LimitLevel.reached.index),
        ),
      );
    }

    if (semLevel != LimitLevel.ok &&
        !semester.upcoming &&
        store.dismissedLevel(semKeyStr) < semLevel.index) {
      final reached = semLevel == LimitLevel.reached;
      items.add(
        _Banner(
          key: ValueKey('s-${semLevel.name}-$semKeyStr'),
          kind: reached ? _BannerKind.reached : _BannerKind.near,
          title: reached ? 'Лимит семестра' : 'Лимит семестра близко',
          text: reached
              ? (semesterHours == kSemesterLimit
                    ? 'Набрано ${hoursText(semesterHours)} без уважительной причины за ${semester.title.toLowerCase()}'
                    : 'Набрано ${hoursText(semesterHours)} без уважительной причины — лимит $kSemesterLimit ч превышен')
              : 'За ${semester.title.toLowerCase()} ${hoursRemaining(kSemesterLimit - semesterHours)} без уважительной причины',
          onClose: () => _dismiss(context, store, semKeyStr, semLevel.index),
        ),
      );
    }

    return Smooth(
      child: items.isEmpty
          ? const SizedBox(
              key: ValueKey('banners-none'),
              width: double.infinity,
            )
          : Column(
              key: ValueKey(items.map((e) => e.key.toString()).join('|')),
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: items,
            ),
    );
  }

  void _dismiss(BuildContext context, AppStore store, String key, int level) {
    final messenger = ScaffoldMessenger.of(context);
    final previous = store.dismissedLevel(key);
    Haptics.selection();
    store.dismissLimit(key, level);
    showUndo(
      messenger,
      'Предупреждение скрыто',
      () => store.undoDismissLimit(key, previous),
    );
  }

  /// «ноябрь» (в сочетании «за ноябрь» форма не меняется).
  static String _monthName(DateTime d) =>
      monthYear(d).split(' ').first.toLowerCase();
}

enum _BannerKind { near, reached }

class _Banner extends StatelessWidget {
  const _Banner({
    super.key,
    required this.kind,
    required this.title,
    required this.text,
    this.onClose,
  });
  final _BannerKind kind;
  final String title;
  final String text;
  final VoidCallback? onClose;

  @override
  Widget build(BuildContext context) {
    final reached = kind == _BannerKind.reached;
    final tone = reached
        ? absenceTone(context, excused: false)
        : gradeTone(context, 4);
    final accent = reached
        ? absenceAccent(context, excused: false)
        : gradeAccent(context, 4);
    final bg = tone.bg;
    final fg = tone.fg;
    final symbol = ExcludeSemantics(
      child: MotionValue(
        initialValue: .94,
        target: 1,
        speed: MotionSpeed.fast,
        builder: (_, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: CookieIcon(
          icon: reached
              ? Icons.warning_amber_rounded
              : Icons.hourglass_bottom_rounded,
          size: 48,
          bg: accent,
          fg: onColorFor(accent),
        ),
      ),
    );
    final close = onClose == null
        ? null
        : IconButton(
            tooltip: 'Скрыть предупреждение: $title',
            icon: Icon(Icons.close_rounded, color: fg),
            onPressed: onClose,
          );
    final copy = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            style: context.tt.titleMedium?.copyWith(
              color: fg,
              fontWeight: JournalType.heading,
            ),
          ),
        ),
        const SizedBox(height: JournalLayout.space1),
        Text(text, style: context.tt.bodyMedium?.copyWith(color: fg)),
      ],
    );
    return Padding(
      padding: const JournalInsets.only(bottom: JournalLayout.itemGap),
      child: Semantics(
        container: true,
        explicitChildNodes: true,
        child: Container(
          width: double.infinity,
          padding: const JournalInsets.all(JournalLayout.inset),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
          ),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              if (box.maxWidth / scale < 250) {
                // На 200% текст не зажат между значком и кнопкой закрытия.
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [symbol, ?close],
                    ),
                    const SizedBox(height: JournalLayout.itemGap),
                    copy,
                  ],
                );
              }
              return Row(
                children: [
                  symbol,
                  const SizedBox(width: JournalLayout.titleGap),
                  Expanded(child: copy),
                  if (close != null) ...[
                    const SizedBox(width: JournalLayout.space1),
                    close,
                  ],
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Запас часов без уважительной причины. Месяц и семестр независимы.
class LimitCounters extends StatelessWidget {
  const LimitCounters({
    super.key,
    required this.monthHours,
    required this.semesterHours,
    required this.semester,
    required this.onSemesterTap,
    this.animateEntrance = true,
  });
  final bool animateEntrance;
  final int monthHours, semesterHours;
  final Semester semester;
  final VoidCallback onSemesterTap;

  @override
  Widget build(BuildContext context) {
    final tone = primaryTone(context.cs);
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    _LimitDial month({double titleHeight = 0, double subtitleHeight = 20}) =>
        _LimitDial(
          titleHeight: titleHeight,
          subtitleHeight: subtitleHeight,
          id: 'month',
          animateEntrance: animateEntrance,
          title: 'За месяц',
          subtitle: monthYear(journalNow()).split(' ').first.toLowerCase(),
          hours: monthHours,
          limit: kMonthLimit,
          warnFrom: kMonthWarnFrom,
          tone: tone,
        );
    _LimitDial term({double titleHeight = 0, double subtitleHeight = 20}) =>
        _LimitDial(
          titleHeight: titleHeight,
          subtitleHeight: subtitleHeight,
          id: 'semester',
          animateEntrance: animateEntrance,
          title: 'За семестр',
          subtitle: semester.upcoming
              ? 'Каникулы'
              : '${semester.number}-й семестр',
          hours: semesterHours,
          limit: kSemesterLimit,
          warnFrom: kSemesterWarnFrom,
          tone: tone,
          onTap: onSemesterTap,
        );
    return SegmentCard(
      key: const ValueKey('reserve-hero'),
      appear: animateEntrance,
      index: 0,
      count: 1,
      color: tone.bg,
      borderRadius: const BorderRadius.vertical(
        top: Radius.circular(40),
        bottom: Radius.circular(8),
      ),
      child: Stack(
        children: [
          if (!MediaQuery.highContrastOf(context))
            PositionedDirectional(
              top: -80,
              end: -64,
              child: IgnorePointer(
                child: Builder(
                  builder: (context) => DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tone.fg.withValues(alpha: .065),
                      shape: RecordPresence.shapeOf(
                        context,
                        expressiveShape(JournalShape.softCookie),
                      ),
                    ),
                    child: const SizedBox.square(dimension: 230),
                  ),
                ),
              ),
            ),
          Padding(
            padding: const JournalInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Запас часов',
                            style: context.tt.headlineSmall?.copyWith(
                              color: tone.fg,
                              fontWeight: JournalType.heading,
                              height: 1.04,
                            ),
                          ),
                          const SizedBox(height: 5),
                          Text(
                            'Без уважительной причины',
                            style: context.tt.labelMedium?.copyWith(
                              color: tone.fg,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (scale <= 1.3) ...[
                      const SizedBox(width: 8),
                      ExcludeSemantics(
                        child: CookieIcon(
                          icon: Icons.hourglass_empty_rounded,
                          size: 42,
                          bg: Color.alphaBlend(
                            tone.fg.withValues(alpha: .1),
                            tone.bg,
                          ),
                          fg: tone.fg,
                        ),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 18),
                LayoutBuilder(
                  builder: (context, box) {
                    if (box.maxWidth < 250 || box.maxWidth / scale < 230) {
                      return Column(
                        children: [month(), const SizedBox(height: 20), term()],
                      );
                    }
                    final width = (box.maxWidth - 12) / 2;
                    double height(
                      String value,
                      TextStyle? style,
                      double available,
                    ) {
                      final painter = TextPainter(
                        text: TextSpan(text: value, style: style),
                        textDirection: Directionality.of(context),
                        textScaler: MediaQuery.textScalerOf(context),
                        locale: Localizations.maybeLocaleOf(context),
                      )..layout(maxWidth: math.max(1, available));
                      final result = painter.height;
                      painter.dispose();
                      return result;
                    }

                    final m = month();
                    final t = term();
                    final titleStyle = context.tt.titleMedium?.copyWith(
                      fontWeight: JournalType.heading,
                      height: 1.10,
                    );
                    final captionStyle = context.tt.labelMedium?.copyWith(
                      fontWeight: FontWeight.w500,
                    );
                    final titleHeight = math.max(
                      height(m.title, titleStyle, width),
                      height(t.title, titleStyle, width),
                    );
                    final subtitleHeight = math.max(
                      20.0,
                      math.max(
                        height(m.subtitle, captionStyle, width),
                        height(t.subtitle, captionStyle, width - 24),
                      ),
                    );
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: month(
                            titleHeight: titleHeight,
                            subtitleHeight: subtitleHeight,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: term(
                            titleHeight: titleHeight,
                            subtitleHeight: subtitleHeight,
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _LimitDial extends StatelessWidget {
  const _LimitDial({
    required this.id,
    required this.animateEntrance,
    required this.title,
    required this.subtitle,
    required this.hours,
    required this.limit,
    required this.warnFrom,
    required this.tone,
    this.onTap,
    required this.titleHeight,
    required this.subtitleHeight,
  });
  final double titleHeight, subtitleHeight;
  final bool animateEntrance;
  final String id, title, subtitle;
  final int hours, limit, warnFrom;
  final Tone tone;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final ink = tone.fg;
    final level = limitLevel(hours, warnFrom: warnFrom, limit: limit);
    // Кольцо всегда показывает остаток. При достижении лимита оно пустое,
    // красный след и явная подпись отличают ноль от свободного лимита.
    final trackInk = level == LimitLevel.reached
        ? absenceAccent(context, excused: false)
        : ink;
    final track = Color.alphaBlend(
      trackInk.withValues(
        alpha: MediaQuery.highContrastOf(context)
            ? .42
            : level == LimitLevel.reached
            ? .32
            : .18,
      ),
      tone.bg,
    );
    final fill = switch (level) {
      LimitLevel.reached => gradeChartFill(context, 1, background: track),
      LimitLevel.near => gradeChartFill(context, 4, background: track),
      LimitLevel.ok => ink,
    };
    final remaining = math.max(0, limit - hours);
    final status = hours > limit
        ? 'Превышено на ${hoursText(hours - limit)}'
        : hours == limit
        ? 'Лимит достигнут'
        : level == LimitLevel.near
        ? 'Близко к лимиту'
        : 'Осталось';
    final captionStyle = context.tt.labelMedium?.copyWith(
      color: ink,
      fontWeight: FontWeight.w500,
    );
    final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
    final inRing = level == LimitLevel.ok && scale <= 1.35;
    final content = Column(
      children: [
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: titleHeight),
          child: Center(
            child: Text(
              title,
              textAlign: TextAlign.center,
              style: context.tt.titleMedium?.copyWith(
                color: ink,
                fontWeight: JournalType.heading,
                height: 1.10,
              ),
            ),
          ),
        ),
        const SizedBox(height: 3),
        ConstrainedBox(
          constraints: BoxConstraints(minHeight: subtitleHeight),
          child: Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    subtitle,
                    style: captionStyle,
                    textAlign: TextAlign.center,
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(Icons.chevron_right_rounded, size: 20, color: ink),
                ],
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, box) {
            final diameter = math.min(
              box.maxWidth,
              math.max(112.0, 86 * scale),
            );
            final amount = Text(
              '$remaining ч',
              style: context.tt.headlineMedium?.copyWith(
                color: ink,
                fontSize: 31,
                letterSpacing: -.8,
                height: 1.04,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            );
            final ring = SizedBox.square(
              dimension: diameter,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _ReserveFill(
                    animateEntrance: animateEntrance,
                    id: id,
                    fraction: remaining / limit,
                    color: fill,
                    trackColor: track,
                  ),
                  Padding(
                    padding: const JournalInsets.all(14),
                    child: Center(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            amount,
                            if (inRing) Text(status, style: captionStyle),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
            return ring;
          },
        ),
        if (!inRing) ...[
          const SizedBox(height: 5),
          Text(status, textAlign: TextAlign.center, style: captionStyle),
        ],
        const SizedBox(height: 8),
        Text(
          '$hours из $limit ч',
          textAlign: TextAlign.center,
          style: context.tt.labelLarge?.copyWith(color: ink),
        ),
      ],
    );
    final label =
        '$title, $subtitle. До лимита ${hoursRemaining(remaining)}. Использовано: ${hoursText(hours)}. Лимит: ${hoursText(limit)}.${level == LimitLevel.ok ? '' : ' $status'}';
    return Semantics(
      key: ValueKey('reserve-$id'),
      container: true,
      button: onTap != null,
      onTap: onTap,
      label: label,
      excludeSemantics: true,
      child: onTap == null
          ? content
          : InkWell(
              onTap: onTap,
              excludeFromSemantics: true,
              borderRadius: BorderRadius.circular(24),
              child: content,
            ),
    );
  }
}

class _ReserveFill extends StatefulWidget {
  const _ReserveFill({
    required this.id,
    required this.animateEntrance,
    required this.fraction,
    required this.color,
    required this.trackColor,
  });
  final bool animateEntrance;
  final String id;
  final double fraction;
  final Color color, trackColor;

  @override
  State<_ReserveFill> createState() => _ReserveFillState();
}

class _ReserveFillState extends State<_ReserveFill> {
  bool _shownWithoutMotion = false;

  @override
  Widget build(BuildContext context) {
    Widget gauge(double value) => ReserveGauge(
      key: ValueKey('reserve-fill-${widget.id}'),
      fraction: value.clamp(0, 1).toDouble(),
      color: widget.color,
      trackColor: widget.trackColor,
    );
    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      // Не создаём контроллер. Если движение включат позже, не рисуем
      // фиктивный нулевой остаток перед уже показанным значением.
      _shownWithoutMotion = true;
      return gauge(widget.fraction);
    }
    return MotionValue(
      key: ValueKey('reserve-fraction-transition-${widget.id}'),
      initialValue: widget.animateEntrance && !_shownWithoutMotion ? 0 : null,
      target: widget.fraction,
      domain: MotionDomain.effects,
      builder: (context, value, _) => gauge(value),
    );
  }
}

/// Реальная доля остатка, а не декоративное кольцо.
class ReserveGauge extends StatelessWidget {
  const ReserveGauge({
    super.key,
    required this.fraction,
    required this.color,
    required this.trackColor,
  });
  final double fraction;
  final Color color, trackColor;
  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ReservePainter(
      fraction,
      color,
      trackColor,
      Directionality.of(context),
    ),
  );
}

class _ReservePainter extends CustomPainter {
  const _ReservePainter(
    this.fraction,
    this.color,
    this.trackColor,
    this.direction,
  );
  final double fraction;
  final Color color, trackColor;
  final TextDirection direction;
  @override
  void paint(Canvas canvas, Size size) {
    if (size.shortestSide <= 14) return;
    final r = size.shortestSide / 2 - 7;
    final center = size.center(Offset.zero);
    final p = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round
      ..color = trackColor;
    canvas.drawCircle(center, r, p);
    if (fraction <= 0) return;
    p.color = color;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: r),
      -math.pi / 2,
      2 * math.pi * fraction * (direction == TextDirection.rtl ? -1 : 1),
      false,
      p,
    );
  }

  @override
  bool shouldRepaint(_ReservePainter old) =>
      old.fraction != fraction ||
      old.color != color ||
      old.trackColor != trackColor ||
      old.direction != direction;
}
