import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../absences/absence_actions.dart';
import '../kit/animation/motion.dart';
import '../kit/components/widgets.dart';
import '../kit/components/shapes.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import '../schedule/lesson_card.dart';
import '../schedule/lesson_sheet.dart';
import '../grades/grade_sheet.dart';
import '../schedule/marks.dart';
import '../settings/bells_page.dart';
import 'day_bar.dart';
import 'countdown_roll.dart';
import 'hero_surface.dart';
import 'schedule_facts.dart';
import 'hero_reading.dart';

class DayCard extends StatelessWidget {
  const DayCard({
    super.key,
    required this.now,
    required this.slots,
    required this.profile,
    required this.store,
    required this.header,
    required this.onOpenDay,
    required this.viewportHeight,
    this.metrics,
  });
  final Widget Function(Tone, bool)? metrics;
  final double viewportHeight;
  final DateTime now;
  final List<LessonSlot> slots;
  final BellProfile profile;
  final AppStore store;
  final VoidCallback onOpenDay;
  final Widget Function(Color fg, bool hasLessonActions) header;

  String _title(LessonSlot slot) => slot.subjects.join(' / ');
  String _place(LessonSlot slot) {
    final rooms = <String, Set<String>>{};
    for (final entry in slot.entries) {
      final teachers = rooms.putIfAbsent(
        LessonCard.roomText(entry.room),
        () => <String>{},
      );
      if (entry.teacher.isNotEmpty) teachers.add(entry.teacher);
    }
    return rooms.entries
        .map(
          (entry) => [
            if (entry.key.isNotEmpty) entry.key,
            if (entry.value.isNotEmpty) entry.value.join(', '),
          ].join(' · '),
        )
        .where((text) => text.isNotEmpty)
        .join(' / ');
  }

  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, box) => _day(context, box.maxWidth));

  Widget _day(BuildContext context, double width) {
    final cs = context.cs;
    final tt = context.tt;
    final tone = Tone(cs.primaryContainer, cs.onPrimaryContainer);
    final fg = tone.fg;
    final minute = now.hour * 60 + now.minute;
    final numbers = slots.map((s) => s.number).toList();
    final completeTimes = numbers.every((n) => profile[n] != null);
    final clock = homeDayClock(profile, numbers, minute);
    final current = slots.where((s) => s.number == clock.pair).firstOrNull;
    final following = slots.where((s) => s.number > (clock.pair ?? 0)).toList()
      ..sort((a, b) => a.number.compareTo(b.number));
    final next = clock.next == null
        ? following.firstOrNull
        : slots.where((s) => s.number == clock.next).firstOrNull;
    final inLesson =
        clock.phase == DayPhase.lesson || clock.phase == DayPhase.innerBreak;
    final timedFocus =
        inLesson ||
        clock.phase == DayPhase.before ||
        clock.phase == DayPhase.gap;
    final focus = inLesson
        ? current
        : timedFocus
        ? next
        : null;
    final bell = current == null ? null : profile[current.number];
    final (:left, :reason) = dayCountdown(
      profile,
      clock,
      minute,
      hasNext: next != null,
    );
    final caption = switch (clock.phase) {
      DayPhase.lesson => 'Идёт сейчас',
      DayPhase.innerBreak =>
        bell!.lunchInside ? 'Обед внутри пары' : 'Перерыв внутри пары',
      DayPhase.gap =>
        gapBetween(profile, current!.number, next!.number) ?? 'Перерыв',
      DayPhase.before => 'Первая пара',
      DayPhase.after =>
        completeTimes
            ? 'Итог дня · ${pairsText(slots.length)}'
            : 'Без времени звонков',
      DayPhase.none => 'Без времени звонков',
    };
    final title = clock.phase == DayPhase.after && completeTimes
        ? 'Пары закончились'
        : focus != null
        ? _title(focus)
        : 'Расписание на сегодня';
    final bells = numbers.map((n) => profile[n]).whereType<BellSlot>().toList();
    final remaining = bells.where((b) => minute < b.end).length;
    final end = bells.isEmpty
        ? null
        : bells.map((b) => b.end).reduce((a, b) => a > b ? a : b);
    final folded = store.settings.dayCardFolded;

    final scale = MediaQuery.textScalerOf(context);
    final availableHeight = viewportHeight - MediaQuery.paddingOf(context).top;
    final sideBySide = width >= 560 && viewportHeight < 500;
    final titleStyle = tt.headlineMedium!.copyWith(
      height: 1.1,
      fontWeight: JournalType.heading,
    );
    // A real subject remains useful even when its bells are missing. It is
    // listed as timetable content, never labelled as current or upcoming.
    final untimedSubject =
        !completeTimes &&
            (clock.phase == DayPhase.none || clock.phase == DayPhase.after)
        ? (slots.where((slot) => profile[slot.number] == null).toList()
                ..sort((a, b) => a.number.compareTo(b.number)))
              .firstOrNull
        : null;
    final place = focus != null
        ? _place(focus)
        : untimedSubject != null
        ? _title(untimedSubject)
        : folded &&
              clock.phase == DayPhase.after &&
              completeTimes &&
              end != null
        ? 'Последний звонок в ${fmtMin(end)}'
        : '';
    final dense = availableHeight < scale.scale(560);
    // At large type on a narrow phone, keeping the badge and chevron next
    // to the lesson name cuts the useful text column almost in half.
    final stackedSummary = width < 420 && scale.scale(1) >= 1.5;
    final captionLabel = Text(
      caption,
      maxLines: dense ? 1 : null,
      overflow: dense ? TextOverflow.ellipsis : null,
      style: tt.labelLarge?.copyWith(color: fg),
    );
    // The badge already identifies the phase; avoid paying a second line for
    // a decorative glyph on short phones and at accessibility type sizes.
    final captionText = dense || stackedSummary
        ? captionLabel
        : Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: JournalLayout.space1,
            children: [
              ExcludeSemantics(
                child: Icon(
                  switch (clock.phase) {
                    DayPhase.lesson => Icons.play_arrow_rounded,
                    DayPhase.innerBreak || DayPhase.gap => Icons.pause_rounded,
                    DayPhase.before => Icons.schedule_rounded,
                    DayPhase.after => Icons.flag_outlined,
                    DayPhase.none => Icons.calendar_today_outlined,
                  },
                  color: fg,
                  size: 16,
                ),
              ),
              captionLabel,
            ],
          );
    final lessonText = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          maxLines: focus == null ? 3 : 1,
          overflow: TextOverflow.ellipsis,
          style: stackedSummary
              ? tt.titleLarge?.copyWith(
                  color: fg,
                  height: 1.1,
                  fontWeight: JournalType.heading,
                )
              : titleStyle.copyWith(color: fg),
        ),
        if (place.isNotEmpty) ...[
          const SizedBox(height: JournalLayout.space1),
          Text(
            place,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: tt.bodyMedium?.copyWith(color: fg),
          ),
        ],
      ],
    );
    final lessonBadge = MotionPart(
      stage: 2,
      role: MotionRole.badge,
      child: HomePhaseBadge(
        tone: tone,
        shape: switch (clock.phase) {
          DayPhase.lesson => JournalShape.cookie,
          DayPhase.innerBreak => JournalShape.clover,
          DayPhase.before => JournalShape.softCookie,
          DayPhase.gap => JournalShape.squircle,
          DayPhase.after when completeTimes => JournalShape.sunny,
          _ => JournalShape.squircle,
        },
        child: focus != null
            ? Text(
                '${focus.number}',
                style: tt.headlineSmall?.copyWith(
                  color: tone.bg,
                  fontWeight: FontWeight.w900,
                ),
              )
            : Icon(
                clock.phase == DayPhase.after && completeTimes
                    ? Icons.task_alt_rounded
                    : Icons.calendar_today_outlined,
                color: tone.bg,
                size: 24,
              ),
      ),
    );
    final foldButton = IconButton(
      tooltip: folded ? 'Развернуть карточку' : 'Свернуть карточку',
      color: fg,
      style: IconButton.styleFrom(backgroundColor: fg.withValues(alpha: .09)),
      icon: TweenAnimationBuilder<double>(
        tween: Tween(end: folded ? .5 : 0),
        duration: context.motion(Motion.medium),
        curve: Motion.standard,
        builder: (_, turns, icon) =>
            Transform.rotate(angle: turns * 2 * math.pi, child: icon),
        child: const Icon(Icons.keyboard_double_arrow_up_rounded),
      ),
      onPressed: () {
        Haptics.selection();
        store.setDayCardFolded(!folded);
      },
    );
    Widget openLesson(Widget child) => InkWell(
      onTap: focus != null
          ? () => showLessonSheet(context, now, focus)
          : untimedSubject != null
          ? () => showLessonSheet(context, now, untimedSubject)
          : onOpenDay,
      borderRadius: BorderRadius.circular(12),
      child: child,
    );
    final summary = stackedSummary
        ? Stack(
            key: const ValueKey('home-lesson-summary'),
            alignment: AlignmentDirectional.topEnd,
            children: [
              openLesson(
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        lessonBadge,
                        const SizedBox(width: JournalLayout.space2),
                        Expanded(child: captionText),
                        const SizedBox(width: 56),
                      ],
                    ),
                    const SizedBox(height: JournalLayout.space1),
                    lessonText,
                  ],
                ),
              ),
              foldButton,
            ],
          )
        : Row(
            key: const ValueKey('home-lesson-summary'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: openLesson(
                  Row(
                    children: [
                      lessonBadge,
                      const SizedBox(width: JournalLayout.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            captionText,
                            const SizedBox(height: JournalLayout.space1),
                            lessonText,
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: JournalLayout.space2),
              foldButton,
            ],
          );
    final endTime = fmtMin(minute + left);
    final showHours = left > 60;
    final unitLabel = showHours ? 'ч:мин' : 'мин';
    final hours = left ~/ 60;
    final minutes = showHours ? left % 60 : left;
    final minuteDigits = showHours
        ? minutes.toString().padLeft(2, '0')
        : '$minutes';
    final clockDigits = showHours ? '$hours:$minuteDigits' : minuteDigits;
    final spokenMinutes = plural(minutes, 'минута', 'минуты', 'минут');
    final spokenDuration = showHours
        ? '${hoursText(hours)} $minutes $spokenMinutes'
        : '$minutes $spokenMinutes';
    final digits = TextStyle(
      color: fg,
      fontFamily: 'JournalTimerDigits',
      fontSize: 134,
      height: 1,
      letterSpacing: -2,
      fontFeatures: const [FontFeature.tabularFigures()],
    );

    Color tint(double amount) =>
        Color.alphaBlend(fg.withValues(alpha: amount), tone.bg);
    Color readableInk(Color background, Color preferred) {
      final a = background.computeLuminance();
      final b = preferred.computeLuminance();
      final ratio = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
      return ratio >= 4.5 ? preferred : onColorFor(background);
    }

    final noteFill = tint(.16);
    final unitFill = tint(.32);
    final labelStyle = tt.labelMedium?.copyWith(
      fontWeight: JournalType.emphasis,
      height: 1.12,
    );
    const unitPadding = 8.0;
    const captionInsets = JournalInsets.fromLTRB(3, 3, 9, 3);
    const reasonIndent = 5.0;
    const unitGap = 6.0;
    final unit = DecoratedBox(
      key: const ValueKey('home-timer-minute-unit'),
      decoration: BoxDecoration(
        color: unitFill,
        borderRadius: const BorderRadiusDirectional.only(
          topStart: Radius.circular(14),
          topEnd: Radius.circular(8),
          bottomStart: Radius.circular(5),
          bottomEnd: Radius.circular(12),
        ),
      ),
      child: Padding(
        padding: const JournalInsets.symmetric(
          horizontal: unitPadding,
          vertical: 4,
        ),
        child: Text(
          unitLabel,
          style: labelStyle?.copyWith(
            color: Theme.of(context).brightness == Brightness.light
                ? fg
                : journalWhiteInk,
          ),
        ),
      ),
    );
    final reasonText = Text(
      reason,
      key: const ValueKey('home-timer-reason'),
      style: labelStyle?.copyWith(color: readableInk(noteFill, fg)),
    );
    final note = LayoutBuilder(
      builder: (context, box) {
        final scaler = MediaQuery.textScalerOf(context);
        // Flutter wraps oversized words by letters. Measure the actual type
        // (including the system text scale) before choosing a compact row.
        final style = DefaultTextStyle.of(context).style.merge(labelStyle);
        final measure = TextPainter(
          text: TextSpan(text: reason, style: style),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          locale: Localizations.maybeLocaleOf(context),
        )..layout();
        final wordWidth = measure.minIntrinsicWidth.ceilToDouble();
        measure
          ..text = TextSpan(text: unitLabel, style: style)
          ..layout();
        final unitWidth = measure.width.ceilToDouble() + 2 * unitPadding;
        measure.dispose();

        final innerWidth = box.maxWidth - captionInsets.horizontal;
        final stack =
            box.maxWidth < scaler.scale(112) ||
            innerWidth < unitWidth + unitGap + wordWidth;
        final stackedReason = innerWidth - reasonIndent >= wordWidth
            ? reasonText
            : FittedBox(
                alignment: AlignmentDirectional.centerStart,
                fit: BoxFit.scaleDown,
                child: SizedBox(width: wordWidth, child: reasonText),
              );
        return Align(
          key: const ValueKey('home-timer-note'),
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              DecoratedBox(
                key: const ValueKey('home-timer-caption'),
                decoration: BoxDecoration(
                  color: noteFill,
                  borderRadius: const BorderRadiusDirectional.only(
                    topStart: Radius.circular(20),
                    topEnd: Radius.circular(20),
                    bottomStart: Radius.circular(7),
                    bottomEnd: Radius.circular(14),
                  ),
                ),
                child: Padding(
                  padding: captionInsets,
                  child: stack
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            unit,
                            const SizedBox(height: 3),
                            Padding(
                              padding: const JournalInsets.fromLTRB(
                                reasonIndent,
                                0,
                                0,
                                2,
                              ),
                              child: stackedReason,
                            ),
                          ],
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            unit,
                            const SizedBox(width: unitGap),
                            Flexible(child: reasonText),
                          ],
                        ),
                ),
              ),
              const SizedBox(height: 5),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: fg,
                  borderRadius: const BorderRadiusDirectional.only(
                    topStart: Radius.circular(7),
                    topEnd: Radius.circular(18),
                    bottomStart: Radius.circular(16),
                    bottomEnd: Radius.circular(18),
                  ),
                ),
                child: Padding(
                  padding: const JournalInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  child: Text(
                    'в $endTime',
                    key: const ValueKey('home-timer-end-time'),
                    style: labelStyle?.copyWith(
                      color: readableInk(fg, tone.bg),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );

    // Keep the summary, countdown, timeline and metrics on the same surface
    // above navigation on short phones without changing the user’s type scale.
    final shortPane =
        isShortLandscape(MediaQuery.sizeOf(context)) &&
        availableHeight < 450 &&
        !sideBySide;
    final constrainedVertically =
        shortPane || (availableHeight < 520 && scale.scale(1) >= 1.5);
    final timerHeight = shortPane && scale.scale(1) < 1.5 ? 102.0 : 80.0;
    final timerRow = LayoutBuilder(
      builder: (context, bounds) {
        // Keep the original maximum width of the clock, but offer its unused
        // width to the caption rather than partitioning the whole row by flex.
        const gap = 9.0;
        final available = (bounds.maxWidth - gap).clamp(0.0, double.infinity);
        // Keep the two-digit optical slot through 10→9 and 61→60. The note
        // is not allowed to shift with the number of characters. Full hours
        // fit in that exact allocated width with their existing digit face.
        final measure = TextPainter(
          text: TextSpan(text: '88', style: digits),
          textDirection: Directionality.of(context),
          textScaler: dense
              ? TextScaler.noScaling
              : MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout();
        final opticalWidth = measure.width;
        final clockWidth = math.min(
          opticalWidth,
          available * (constrainedVertically ? .5 : .625),
        );
        final clockHeight =
            measure.height *
            (measure.width > 0 ? clockWidth / measure.width : 1);
        measure.dispose();
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            SizedBox(
              width: clockWidth,
              height: clockHeight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.bottomStart,
                child: Transform.translate(
                  key: const ValueKey('home-timer-visual-offset'),
                  offset: const Offset(0, -8),
                  child: CountdownRoll(
                    value: clockDigits,
                    minutes: left,
                    style: digits,
                    textKey: const ValueKey('home-timer-clock'),
                    opticalWidth: opticalWidth,
                    textScaler: dense ? TextScaler.noScaling : null,
                  ),
                ),
              ),
            ),
            const SizedBox(width: gap),
            Flexible(
              child: Padding(
                padding: const JournalInsets.only(bottom: 9),
                child: note,
              ),
            ),
          ],
        );
      },
    );
    final timer = constrainedVertically
        ? LayoutBuilder(
            builder: (context, box) => ConstrainedBox(
              constraints: BoxConstraints(maxHeight: timerHeight),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: SizedBox(width: box.maxWidth, child: timerRow),
              ),
            ),
          )
        : timerRow;
    final compactTimer = Align(
      alignment: AlignmentDirectional.centerStart,
      child: DecoratedBox(
        key: const ValueKey('home-compact-countdown'),
        decoration: BoxDecoration(
          color: fg,
          borderRadius: BorderRadius.circular(100),
        ),
        child: Padding(
          padding: const JournalInsets.symmetric(
            horizontal: JournalLayout.space3,
            vertical: 6,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: CountdownRoll(
              value: clockDigits,
              minutes: left,
              suffix: ' $unitLabel $reason',
              textKey: const ValueKey('home-compact-timer-text'),
              style: tt.labelMedium!.copyWith(color: tone.bg),
            ),
          ),
        ),
      ),
    );
    final completed = clock.phase == DayPhase.after && completeTimes;
    final untimedOverview =
        !completeTimes &&
        (clock.phase == DayPhase.none || clock.phase == DayPhase.after);
    final reading = completed || untimedOverview
        ? HomeHeroReading(
            key: const ValueKey('home-summary-reading'),
            tone: tone,
            // A count is known from the timetable even with missing bells;
            // it is the day's total, never an estimate of remaining lessons.
            value: completed && end != null ? fmtMin(end) : '${slots.length}',
            detail: completed && bells.isNotEmpty
                ? 'Начало в ${fmtMin(bells.map((b) => b.start).reduce(math.min))}'
                : null,
            caption: completed
                ? 'Последний звонок'
                : '${plural(slots.length, 'пара', 'пары', 'пар')} в расписании',
          )
        : null;
    final timelineHeading = Wrap(
      alignment: WrapAlignment.spaceBetween,
      spacing: JournalLayout.space2,
      children: [
        Text(
          'Ход дня',
          style: tt.labelLarge?.copyWith(
            color: fg,
            fontWeight: JournalType.emphasis,
          ),
        ),
        Text(
          remaining > 0 && completeTimes
              ? 'ещё ${pairsText(remaining)} · до ${fmtMin(end!)}'
              : completeTimes
              ? pairsText(slots.length)
              : 'Время указано не для всех пар',
          style: tt.labelLarge?.copyWith(color: fg),
        ),
      ],
    );
    final expandedMetrics = metrics?.call(tone, dense);
    final foldedMetrics = metrics?.call(tone, false);
    final expandedExtra = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!completeTimes && slots.isNotEmpty)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: cs.onSurface),
              icon: const Icon(Icons.schedule_rounded),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => BellsPage(initialKey: store.bellKeyOn(now)),
                ),
              ),
              label: const Text('Выбрать звонки'),
            ),
          ),
        if (inLesson && next != null) ...[
          const SizedBox(height: 16),
          Material(
            color: cs.surfaceContainerLow,
            borderRadius: BorderRadius.circular(JournalLayout.cardRadius),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => showLessonSheet(context, now, next),
              child: Padding(
                padding: const JournalInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            [
                              'Следующая пара',
                              if (profile[next.number] case final upcoming?)
                                fmtMin(upcoming.start),
                            ].join(' · '),
                            style: tt.labelMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            _title(next),
                            style: tt.titleLarge?.copyWith(color: cs.onSurface),
                          ),
                          if (_place(next).isNotEmpty)
                            Text(
                              _place(next),
                              style: tt.bodySmall?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    CookieIcon(
                      icon: Icons.chevron_right_rounded,
                      size: 40,
                      bg: cs.surfaceContainerHigh,
                      fg: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
    final duration = context.motion(Motion.medium);
    Widget layout(double open) {
      // A single accessible countdown survives the visual handoff. The
      // treatments briefly overlap only at very low opacity, not full strength.
      const showCompact = Interval(0, .56);
      const showExpanded = Interval(.42, 1);
      final compactLabel = 1 - showCompact.transform(open);
      final expandedLabel = showExpanded.transform(open);
      Widget countdown() => reason.isEmpty
          ? const SizedBox.shrink()
          : Semantics(
              label: '$spokenDuration $reason в $endTime',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: JournalLayout.space3),
                  _DayReveal(
                    amount: 1 - open,
                    opacity: compactLabel,
                    child: compactTimer,
                  ),
                  _DayReveal(
                    amount: open,
                    opacity: expandedLabel,
                    child: timer,
                  ),
                ],
              ),
            );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HeroSurface(
            tone: tone,
            revision: (
              dateOnly(now),
              clock.phase,
              focus?.number,
              title,
              place,
              lessonRevision(slots),
            ),
            expansion: open,
            tight: dense,
            header: (fg) => header(fg, inLesson && current != null),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sideBySide && reason.isNotEmpty)
                  Row(
                    children: [
                      Expanded(child: summary),
                      const SizedBox(width: JournalLayout.space4),
                      Expanded(child: countdown()),
                    ],
                  )
                else ...[
                  summary,
                  countdown(),
                ],
                if (reading != null)
                  _DayReveal(
                    amount: open,
                    child: Padding(
                      padding: const JournalInsets.only(
                        top: JournalLayout.space3,
                      ),
                      child: reading,
                    ),
                  ),
                if (end != null && completeTimes) ...[
                  SizedBox(
                    height: constrainedVertically
                        ? JournalLayout.space1
                        : JournalLayout.space2,
                  ),
                  if (!dense && !completed)
                    _DayReveal(
                      amount: open,
                      child: Padding(
                        padding: const JournalInsets.only(
                          bottom: JournalLayout.space2,
                        ),
                        child: timelineHeading,
                      ),
                    ),
                  // The row supplies its own continuous spatial transition.
                  // Fading/scaling it a second time would mask the handoff.
                  DayBar(
                    slots: slots,
                    profile: profile,
                    minute: minute,
                    fg: fg,
                    bg: tone.bg,
                    expansion: dense ? 0 : open,
                    onOpen: (slot) => showLessonSheet(context, now, slot),
                  ),
                ],
                if (expandedMetrics != null)
                  _DayReveal(
                    amount: open,
                    opacity: expandedLabel,
                    child: Padding(
                      padding: JournalInsets.only(
                        top: dense
                            ? JournalLayout.space2
                            : JournalLayout.space3,
                      ),
                      child: expandedMetrics,
                    ),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const JournalInsets.symmetric(
              horizontal: JournalLayout.inset,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (foldedMetrics != null)
                  _DayReveal(
                    amount: 1 - open,
                    opacity: compactLabel,
                    child: Padding(
                      padding: const JournalInsets.only(
                        top: JournalLayout.space3,
                      ),
                      child: foldedMetrics,
                    ),
                  ),
                if (inLesson && current != null) ...[
                  const SizedBox(height: 16),
                  _LessonActions(date: now, slot: current, store: store),
                  if (store.markFor(now, current.number) case final mark?)
                    Padding(
                      padding: const JournalInsets.only(top: 8),
                      child: Align(
                        alignment: Alignment.centerLeft,
                        child: Pill(
                          mark.label,
                          tone: neutralTone(context),
                          icon: markIcon(mark.label),
                        ),
                      ),
                    ),
                ],
                _DayReveal(amount: open, child: expandedExtra),
              ],
            ),
          ),
        ],
      );
    }

    return duration == Duration.zero
        ? layout(folded ? 0 : 1)
        : TweenAnimationBuilder<double>(
            tween: Tween(end: folded ? 0 : 1),
            duration: duration,
            curve: Motion.standard,
            builder: (_, open, _) => layout(open),
          );
  }
}

/// Reveals the existing child from its start edge instead of substituting an
/// instant layout and stretching the outer card around the new snapshot.
class _DayReveal extends StatelessWidget {
  const _DayReveal({required this.amount, required this.child, this.opacity});

  final double amount;
  final double? opacity;
  final Widget child;

  @override
  Widget build(BuildContext context) => amount == 0
      ? const SizedBox.shrink()
      : ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: amount,
            child: IgnorePointer(
              ignoring: amount < 1,
              child: ExcludeFocus(
                excluding: amount < 1,
                child: ExcludeSemantics(
                  excluding: amount < 1,
                  child: Opacity(opacity: opacity ?? amount, child: child),
                ),
              ),
            ),
          ),
        );
}

class _LessonActions extends StatelessWidget {
  const _LessonActions({
    required this.date,
    required this.slot,
    required this.store,
  });
  final DateTime date;
  final LessonSlot slot;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final absent = store.absenceFor(date, slot.number) != null;
    final mark = store.markFor(date, slot.number);
    final actions = <(IconData, String, VoidCallback)>[
      (
        Icons.star_outline_rounded,
        'Отметка',
        () {
          showGradeSheet(
            context,
            date: date,
            subject:
                store.absenceFor(date, slot.number)?.subject ?? slot.subject,
          );
        },
      ),
      (
        absent ? Icons.event_available_rounded : Icons.event_busy_outlined,
        absent ? 'Снять пропуск' : 'Пропуск',
        () => toggleLessonAbsence(context, store, date, slot),
      ),
      (
        Icons.edit_outlined,
        'Пометка',
        () => showMarkSheet(
          context,
          date,
          lesson: slot.number,
          edit: mark,
          customEntry: true,
        ),
      ),
    ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < actions.length; i++) ...[
            if (i != 0) const SizedBox(width: JournalLayout.groupGap),
            Expanded(
              child: GroupTile(
                index: i,
                count: actions.length,
                color: i == 0 ? cs.primaryContainer : cs.surfaceContainerHigh,
                onTap: actions[i].$3,
                child: Padding(
                  padding: const JournalInsets.symmetric(
                    horizontal: 4,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        actions[i].$1,
                        color: i == 0 ? cs.onPrimaryContainer : cs.onSurface,
                        size: 22,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        actions[i].$2,
                        textAlign: TextAlign.center,
                        style: context.tt.labelMedium?.copyWith(
                          color: i == 0 ? cs.onPrimaryContainer : cs.onSurface,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
