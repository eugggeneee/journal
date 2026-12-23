import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
import '../kit/components/overview.dart';
import '../kit/components/shapes.dart';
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
          key: ValueKey('m-reached-$monthHours'),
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
          key: ValueKey('s-${semLevel.name}-$semesterHours'),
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
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: .5, end: 1),
        duration: context.motion(Motion.ms(650)),
        curve: Motion.spring,
        builder: (context, v, child) => Transform.scale(scale: v, child: child),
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

/// Запас часов без уважительной причины. Периоды считаются независимо,
/// а шкала показывает, какая доля каждого лимита ещё не израсходована.
class LimitCounters extends StatelessWidget {
  const LimitCounters({
    super.key,
    required this.monthHours,
    required this.semesterHours,
    required this.semester,
    required this.onSemesterTap,
  });

  final int monthHours;
  final int semesterHours;
  final Semester semester;
  final VoidCallback onSemesterTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tone = primaryTone(cs);
    return HeroCard(
      key: const ValueKey('reserve-hero'),
      tone: tone,
      expressive: true,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          // The same clipped soft cookie as GradesHero is painted by HeroCard.
          // A cropped clover adds a second, quiet silhouette in its corner.
          PositionedDirectional(
            top: -38,
            end: -37,
            child: IgnorePointer(
              child: ExcludeSemantics(
                child: Transform.rotate(
                  angle: -.22,
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      color: tone.fg.withValues(alpha: .055),
                      shape: expressiveShape(JournalShape.clover),
                    ),
                    child: const SizedBox.square(dimension: 120),
                  ),
                ),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Запас часов',
                style: context.tt.headlineSmall?.copyWith(
                  color: tone.fg,
                  fontWeight: JournalType.heading,
                  height: 1.04,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Без уважительной причины',
                style: context.tt.labelMedium?.copyWith(color: tone.fg),
              ),
              const SizedBox(height: 20),
              _LimitTrack(
                id: 'month',
                title: 'За месяц',
                subtitle: monthYear(journalNow())
                    .split(' ')
                    .first
                    .toLowerCase(),
                hours: monthHours,
                limit: kMonthLimit,
                warnFrom: kMonthWarnFrom,
                tone: tone,
              ),
              const SizedBox(height: 12),
              _LimitTrack(
                id: 'semester',
                title: 'За семестр',
                subtitle: semester.upcoming
                    ? 'Каникулы'
                    : '${semester.number}-й семестр',
                hours: semesterHours,
                limit: kSemesterLimit,
                warnFrom: kSemesterWarnFrom,
                tone: tone,
                onTap: onSemesterTap,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LimitTrack extends StatelessWidget {
  const _LimitTrack({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.hours,
    required this.limit,
    required this.warnFrom,
    required this.tone,
    this.onTap,
  });

  final String id, title, subtitle;
  final int hours, limit, warnFrom;
  final Tone tone;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ink = tone.fg;
    final track = Color.alphaBlend(ink.withValues(alpha: .20), tone.bg);
    final level = limitLevel(hours, warnFrom: warnFrom, limit: limit);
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
    final label =
        '$title, $subtitle. До лимита ${hoursRemaining(remaining)}. '
        'Использовано: ${hoursText(hours)}. Лимит: ${hoursText(limit)}.'
        '${level == LimitLevel.ok ? '' : ' $status'}';
    final captionStyle = context.tt.labelMedium?.copyWith(color: ink);
    final period = Text(
      title,
      style: context.tt.titleSmall?.copyWith(
        color: ink,
        fontWeight: JournalType.heading,
      ),
    );
    final amount = Text(
      '$remaining ч',
      style: context.tt.headlineMedium?.copyWith(
        color: ink,
        fontWeight: JournalType.heading,
        fontFeatures: const [FontFeature.tabularFigures()],
        letterSpacing: -.85,
        height: 1.04,
      ),
    );
    final detail = Text(subtitle, style: captionStyle);
    final usage = Text(
      '$hours из $limit ч',
      style: context.tt.labelLarge?.copyWith(color: ink),
    );
    // Material mirrors this directional glyph automatically in RTL.
    final chevron = Icon(Icons.chevron_right_rounded, size: 20, color: ink);
    Widget content = Padding(
      padding: const JournalInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 10,
            runSpacing: 4,
            children: [
              period,
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 5,
                children: [detail, if (onTap != null) chevron],
              ),
            ],
          ),
          const SizedBox(height: 5),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 10,
            runSpacing: 4,
            children: [amount, usage],
          ),
          const SizedBox(height: 6),
          _ReserveFill(
            id: id,
            fraction: level == LimitLevel.reached ? 1 : remaining / limit,
            color: fill,
            trackColor: track,
          ),
          const SizedBox(height: 1),
          Text(status, style: captionStyle),
        ],
      ),
    );
    if (onTap != null) {
      content = InkWell(
        onTap: onTap,
        excludeFromSemantics: true,
        borderRadius: BorderRadius.circular(21),
        child: content,
      );
    }
    return Semantics(
      key: ValueKey('reserve-$id'),
      container: true,
      button: onTap != null,
      onTap: onTap,
      label: label,
      excludeSemantics: true,
      child: content,
    );
  }
}

class _ReserveFill extends StatelessWidget {
  const _ReserveFill({
    required this.id,
    required this.fraction,
    required this.color,
    required this.trackColor,
  });

  final String id;
  final double fraction;
  final Color color;
  final Color trackColor;

  @override
  Widget build(BuildContext context) {
    final duration = context.motion(Motion.medium);
    Widget track(double value) => SizedBox(
      height: 14,
      child: Padding(
        padding: const JournalInsets.symmetric(vertical: 2),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(5),
          child: ColoredBox(
            color: trackColor,
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: FractionallySizedBox(
                key: ValueKey('reserve-fill-$id'),
                widthFactor: value,
                heightFactor: 1,
                alignment: AlignmentDirectional.centerStart,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: color,
                    borderRadius: BorderRadius.circular(5),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (duration == Duration.zero) return track(fraction);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: fraction),
      duration: duration,
      curve: Motion.standard,
      builder: (context, value, _) => track(value.clamp(0, 1).toDouble()),
    );
  }
}
