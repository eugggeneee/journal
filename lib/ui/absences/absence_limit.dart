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
              : 'За ${semester.title.toLowerCase()} осталось ${hoursText(kSemesterLimit - semesterHours)} без уважительной причины',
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
    return Padding(
      padding: const JournalInsets.only(bottom: 12),
      child: Semantics(
        container: true,
        label: '$title. $text',
        child: Container(
          width: double.infinity,
          padding: const JournalInsets.fromLTRB(16, 14, 6, 14),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Row(
            children: [
              TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0.5, end: 1),
                duration: context.motion(Motion.ms(650)),
                curve: Motion.spring,
                builder: (context, v, child) =>
                    Transform.scale(scale: v, child: child),
                child: CookieIcon(
                  icon: reached
                      ? Icons.warning_amber_rounded
                      : Icons.hourglass_bottom_rounded,
                  size: 48,
                  bg: accent,
                  fg: onColorFor(accent),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: context.tt.titleMedium?.copyWith(
                        color: fg,
                        fontWeight: JournalType.heading,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      text,
                      style: context.tt.bodyMedium?.copyWith(
                        color: fg.withValues(alpha: 0.92),
                        height: 1.3,
                      ),
                    ),
                  ],
                ),
              ),
              if (onClose != null)
                IconButton(
                  tooltip: 'Скрыть',
                  icon: Icon(Icons.close_rounded, color: fg),
                  onPressed: onClose,
                )
              else
                const SizedBox(width: 10),
            ],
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
    final ink = cs.onSurface;
    final light = Theme.of(context).brightness == Brightness.light;
    return Material(
      color: cs.surfaceContainerLow,
      clipBehavior: Clip.antiAlias,
      borderRadius: const BorderRadiusDirectional.only(
        topStart: Radius.circular(32),
        topEnd: Radius.circular(32),
        bottomStart: Radius.circular(28),
        bottomEnd: Radius.circular(36),
      ),
      child: Stack(
        children: [
          PositionedDirectional(
            top: -46,
            end: -10,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.primary.withValues(alpha: light ? .09 : .11),
                ),
                child: const SizedBox.square(dimension: 102),
              ),
            ),
          ),
          PositionedDirectional(
            top: -32,
            end: -20,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: cs.tertiary.withValues(alpha: light ? .12 : .16),
                ),
                child: const SizedBox.square(dimension: 70),
              ),
            ),
          ),
          Padding(
            padding: const JournalInsets.fromLTRB(13, 15, 13, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const JournalInsets.fromLTRB(5, 0, 2, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Запас часов',
                              style: context.tt.headlineSmall?.copyWith(
                                color: ink,
                                fontWeight: JournalType.heading,
                                height: 1.04,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Без уважительной причины',
                              style: context.tt.bodySmall?.copyWith(color: ink),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      ExcludeSemantics(
                        child: SizedBox.square(
                          dimension: 41,
                          child: DecoratedBox(
                            decoration: ShapeDecoration(
                              color: cs.tertiaryContainer,
                              shape: MaterialShapeBorder(
                                shape: MaterialShapes.flower,
                              ),
                            ),
                            child: Icon(
                              Icons.hourglass_bottom_rounded,
                              color: cs.onTertiaryContainer,
                              size: 21,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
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
                  accent: cs.primary,
                ),
                const SizedBox(height: 5),
                _LimitTrack(
                  id: 'semester',
                  title: 'За семестр',
                  subtitle: semester.upcoming
                      ? 'Каникулы'
                      : '${semester.number}-й сем.',
                  hours: semesterHours,
                  limit: kSemesterLimit,
                  warnFrom: kSemesterWarnFrom,
                  accent: cs.tertiary,
                  onTap: onSemesterTap,
                ),
              ],
            ),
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
    required this.accent,
    this.onTap,
  });

  final String id, title, subtitle;
  final int hours, limit, warnFrom;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final ink = cs.onSurface;
    final muted = ink.withValues(alpha: .82);
    final level = limitLevel(hours, warnFrom: warnFrom, limit: limit);
    final fill = switch (level) {
      LimitLevel.reached => absenceAccent(context, excused: false),
      LimitLevel.near => gradeAccent(context, 4),
      LimitLevel.ok => accent,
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
        '$title, $subtitle. Осталось ${hoursText(remaining)}, использовано '
        '${hoursText(hours)} из ${hoursText(limit)}.'
        '${level == LimitLevel.ok ? '' : ' $status'}';
    final captionStyle = context.tt.labelSmall?.copyWith(color: muted);
    final period = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: context.tt.titleSmall?.copyWith(
            color: ink,
            fontWeight: JournalType.heading,
          ),
        ),
        const SizedBox(height: 2),
        Text('$hours из $limit ч · $subtitle', style: captionStyle),
      ],
    );
    final amount = Text(
      '$remaining ч',
      style: context.tt.headlineMedium?.copyWith(
        color: ink,
        fontWeight: JournalType.heading,
        letterSpacing: -.85,
        height: 1,
      ),
    );
    final chevron = Icon(acrossChevron(context), size: 16, color: ink);
    Widget content = Padding(
      padding: const JournalInsets.symmetric(horizontal: 14, vertical: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          LayoutBuilder(
            builder: (context, constraints) {
              final compact =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(212);
              final summary = Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Flexible(child: amount),
                  if (onTap != null) chevron,
                ],
              );
              if (compact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [period, const SizedBox(height: 6), summary],
                );
              }
              return Row(
                children: [
                  Expanded(child: period),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxWidth: constraints.maxWidth * .46,
                    ),
                    child: summary,
                  ),
                ],
              );
            },
          ),
          const SizedBox(height: 4),
          _ReserveFill(
            id: id,
            fraction: level == LimitLevel.reached ? 1 : remaining / limit,
            color: fill,
            trackColor: Color.alphaBlend(
              fill.withValues(alpha: .16),
              cs.surfaceContainerLow,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            status,
            style: captionStyle?.copyWith(
              color: level == LimitLevel.reached
                  ? absenceAccent(context, excused: false)
                  : muted,
            ),
          ),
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

  static IconData acrossChevron(BuildContext context) =>
      Directionality.of(context) == TextDirection.ltr
      ? Icons.chevron_right_rounded
      : Icons.chevron_left_rounded;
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
                child: LayoutBuilder(
                  builder: (context, box) => DecoratedBox(
                    decoration: BoxDecoration(
                      color: color,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: box.maxWidth < 14
                        ? null
                        : Align(
                            alignment: AlignmentDirectional.centerEnd,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 4),
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: context.cs.onPrimary.withValues(
                                    alpha: .40,
                                  ),
                                  shape: BoxShape.circle,
                                ),
                                child: const SizedBox.square(dimension: 4),
                              ),
                            ),
                          ),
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
