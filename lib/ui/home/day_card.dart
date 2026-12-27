import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/animation/connected_band.dart';
import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../absences/absence_actions.dart';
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
import 'day_metrics.dart';
import 'home_metric_track.dart';
import 'countdown_roll.dart';
import 'countdown_lane.dart';
import 'hero_surface.dart';
import 'home_fold.dart';
import 'home_timer_handoff.dart';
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
  final DayMetrics Function(Tone, bool)? metrics;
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
    final foldedPlace =
        focus == null &&
        untimedSubject == null &&
        clock.phase == DayPhase.after &&
        completeTimes &&
        end != null;
    final place = focus != null
        ? _place(focus)
        : untimedSubject != null
        ? _title(untimedSubject)
        : foldedPlace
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
    final textContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _LessonHeading(
          title,
          maxLines: focus == null ? 3 : 1,
          // In a short portrait viewport, reserve the original line for
          // the title. Even after folding the clock and the metrics must
          // not push the last row behind navigation.
          singleLine:
              metrics != null &&
              !sideBySide &&
              availableHeight < scale.scale(300),
          style: stackedSummary
              ? tt.titleLarge!.copyWith(
                  color: fg,
                  height: 1.1,
                  fontWeight: JournalType.heading,
                )
              : titleStyle.copyWith(color: fg),
        ),
        if (place.isNotEmpty)
          Builder(
            builder: (context) {
              final row = Padding(
                padding: const JournalInsets.only(top: JournalLayout.space1),
                child: Text(
                  place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: tt.bodyMedium?.copyWith(color: fg),
                ),
              );
              return foldedPlace
                  ? HomeFoldReveal(
                      amount: 1 - HomeFold.of(context),
                      fit: true,
                      alignment: AlignmentDirectional.topStart,
                      child: row,
                    )
                  : row;
            },
          ),
      ],
    );
    // A real lesson change may breathe in the updated text. Keep the date,
    // footer, countdown and timeline at full opacity in their own coordinates.
    final lessonText = MotionScene(
      enter: false,
      brief: true,
      revision: (clock.phase, focus?.number, title, place),
      child: MotionPart(role: MotionRole.detail, child: textContent),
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
            ? SizedBox.square(
                dimension: 36,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    '${focus.number}',
                    style: tt.headlineSmall?.copyWith(
                      color: tone.bg,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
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
      icon: const HomeFoldChevron(useDownGlyph: false),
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
    const unitPadding = 6.0;
    const captionInsets = JournalInsets.fromLTRB(3, 3, 6, 3);
    const reasonIndent = 3.0;
    const unitGap = 6.0;
    const endPadding = 6.0;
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
    Widget note(double unitWidth, double wordWidth, {double? footerWidth}) =>
        LayoutBuilder(
          builder: (context, box) {
            final width = footerWidth ?? box.maxWidth;
            final innerWidth = width - captionInsets.horizontal;
            final stack =
                width < scale.scale(112) ||
                innerWidth < unitWidth + unitGap + wordWidth;
            final stackedReason = innerWidth - reasonIndent >= wordWidth
                ? reasonText
                : FittedBox(
                    alignment: AlignmentDirectional.centerStart,
                    fit: BoxFit.scaleDown,
                    child: SizedBox(width: wordWidth, child: reasonText),
                  );
            final unitSlot = SizedBox(
              width: unitWidth,
              child: Center(child: unit),
            );
            final caption = DecoratedBox(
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
                          unitSlot,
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
                          unitSlot,
                          const SizedBox(width: unitGap),
                          Flexible(child: reasonText),
                        ],
                      ),
              ),
            );
            final deadline = DecoratedBox(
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
                  horizontal: endPadding,
                  vertical: 5,
                ),
                child: Text(
                  'в $endTime',
                  key: const ValueKey('home-timer-end-time'),
                  style: labelStyle?.copyWith(color: readableInk(fg, tone.bg)),
                ),
              ),
            );
            const noteKey = ValueKey('home-timer-note');
            if (footerWidth != null) {
              return Row(
                key: noteKey,
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  deadline,
                  SizedBox(width: footerWidth, child: caption),
                ],
              );
            }
            return Align(
              key: noteKey,
              alignment: AlignmentDirectional.centerStart,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [caption, const SizedBox(height: 5), deadline],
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
    const timerShift = -8.0;
    final timer = LayoutBuilder(
      builder: (context, bounds) {
        final scaler = dense ? TextScaler.noScaling : scale;
        final measure = TextPainter(
          text: TextSpan(text: '88', style: digits),
          textDirection: Directionality.of(context),
          textScaler: scaler,
          locale: Localizations.maybeLocaleOf(context),
        )..layout();
        final plain = measure.size;
        measure
          ..text = TextSpan(text: '8:88', style: digits)
          ..layout();
        final hourWidth = measure.width;
        measure
          ..text = TextSpan(text: '88:88', style: digits)
          ..layout();
        final longHourWidth = measure.width;
        final style = DefaultTextStyle.of(context).style.merge(labelStyle);
        measure
          ..textScaler = scale
          ..text = TextSpan(text: reason, style: style)
          ..layout();
        // Keep the longest word intact even in the stacked caption.
        final wordWidth = measure.minIntrinsicWidth.ceilToDouble();
        measure
          ..text = TextSpan(text: 'ч:мин', style: style)
          ..layout();
        final unitWidth = measure.width.ceilToDouble() + 2 * unitPadding;
        measure
          ..text = TextSpan(text: 'в 88:88', style: style)
          ..layout();
        final lineHeight = measure.height;
        final minNote = math.max(
          math.max(unitWidth, wordWidth + reasonIndent) +
              captionInsets.horizontal,
          measure.width.ceilToDouble() + 2 * endPadding,
        );
        measure.dispose();

        // The ordinary reading keeps the exact previous two-digit slot.
        // On regular screens only, the caption yields its lane to hours.
        if (!dense &&
            !constrainedVertically &&
            scale.scale(1) <= 1.3 &&
            bounds.maxWidth >= 270) {
          const gap = 9.0;
          final available = math.max(0.0, bounds.maxWidth - gap);
          final minuteWidth = math.min(plain.width, available * .625);
          final factor = minuteWidth / plain.width;
          final height = plain.height * factor;
          // A readable trailing lane stays reserved for unit, condition and
          // finish time. Only the long numeral's horizontal fit changes;
          // its established 134dp height and leading edge are unchanged.
          final side = (minNote + 8).clamp(
            78.0,
            math.max(
              78.0,
              math.min(120.0, bounds.maxWidth - minuteWidth - gap),
            ),
          );
          final reservedHour = math.max(
            minuteWidth,
            math.min(longHourWidth * factor, bounds.maxWidth - side - gap),
          );
          final alignment = AlignmentDirectional.bottomStart.resolve(
            Directionality.of(context),
          );
          // Match the source minute geometry: original insets and no
          // artificially reserved "ч:мин" slot when only minutes are shown.
          Widget regularUnit(double p) {
            final unitStyle = labelStyle?.copyWith(
              color: Theme.of(context).brightness == Brightness.light
                  ? fg
                  : journalWhiteInk,
            );
            final unitPainter = TextPainter(
              text: TextSpan(text: 'мин', style: style),
              textDirection: Directionality.of(context),
              textScaler: scale,
              locale: Localizations.maybeLocaleOf(context),
            )..layout();
            final minuteInk = unitPainter.width;
            final inkHeight = unitPainter.height;
            unitPainter
              ..text = TextSpan(text: 'ч:мин', style: style)
              ..layout();
            final hourInk = unitPainter.width;
            unitPainter.dispose();
            final width = minuteInk + (hourInk - minuteInk) * p;
            Widget ink(String value, double opacity) => Opacity(
              opacity: opacity,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: AlignmentDirectional.centerStart,
                child: Text(value, style: unitStyle),
              ),
            );
            return DecoratedBox(
              key: const ValueKey('home-timer-minute-unit'),
              decoration: unit.decoration,
              child: Padding(
                padding: const JournalInsets.symmetric(
                  horizontal: 8,
                  vertical: 4,
                ),
                child: SizedBox(
                  width: width,
                  height: inkHeight,
                  child: Stack(
                    alignment: AlignmentDirectional.centerStart,
                    fit: StackFit.expand,
                    children: [
                      if (p < 1 || !showHours)
                        ExcludeSemantics(
                          excluding: showHours,
                          child: ink('мин', 1 - p),
                        ),
                      if (p > 0 || showHours)
                        ExcludeSemantics(
                          excluding: !showHours,
                          child: ink('ч:мин', p),
                        ),
                    ],
                  ),
                ),
              ),
            );
          }

          Widget regularCaption(double p) => LayoutBuilder(
            builder: (context, box) {
              final word = TextPainter(
                text: TextSpan(text: reason, style: style),
                textDirection: Directionality.of(context),
                textScaler: scale,
              )..layout();
              final wordWidth = word.minIntrinsicWidth.ceilToDouble();
              word
                ..text = TextSpan(text: 'мин', style: style)
                ..layout();
              final minuteInk = word.width;
              word
                ..text = TextSpan(text: 'ч:мин', style: style)
                ..layout();
              final actualUnit =
                  (minuteInk + (word.width - minuteInk) * p).ceilToDouble() +
                  16;
              word.dispose();
              const padding = JournalInsets.fromLTRB(3, 3, 9, 3);
              final inner = box.maxWidth - padding.horizontal;
              final stacked =
                  box.maxWidth < scale.scale(112) ||
                  inner < actualUnit + unitGap + wordWidth;
              final reasonLine = inner - 5 >= wordWidth
                  ? reasonText
                  : FittedBox(
                      alignment: AlignmentDirectional.centerStart,
                      fit: BoxFit.scaleDown,
                      child: SizedBox(width: wordWidth, child: reasonText),
                    );
              return DecoratedBox(
                key: const ValueKey('home-timer-caption'),
                decoration: BoxDecoration(
                  color: noteFill,
                  borderRadius: BorderRadiusDirectional.only(
                    topStart: Radius.circular(20 - 3 * p),
                    topEnd: Radius.circular(20 - 8 * p),
                    bottomStart: Radius.circular(7 + 4 * p),
                    bottomEnd: Radius.circular(14 + 2 * p),
                  ),
                ),
                child: Padding(
                  padding: padding,
                  child: stacked
                      ? Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            regularUnit(p),
                            const SizedBox(height: 3),
                            Padding(
                              padding: const JournalInsets.fromLTRB(5, 0, 0, 2),
                              child: reasonLine,
                            ),
                          ],
                        )
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            regularUnit(p),
                            const SizedBox(width: unitGap),
                            Flexible(child: reasonText),
                          ],
                        ),
                ),
              );
            },
          );
          final regularDeadline = DecoratedBox(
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
                style: labelStyle?.copyWith(color: readableInk(fg, tone.bg)),
              ),
            ),
          );
          final face = FittedBox(
            fit: BoxFit.scaleDown,
            alignment: alignment,
            child: Transform.translate(
              key: const ValueKey('home-timer-visual-offset'),
              offset: const Offset(0, timerShift),
              child: CountdownRoll(
                value: clockDigits,
                minutes: left,
                style: digits,
                textKey: const ValueKey('home-timer-clock'),
                face: (
                  size: Size(reservedHour / factor, plain.height),
                  alignment: alignment,
                ),
                keepFaceHeight: true,
                textScaler: scaler,
              ),
            ),
          );
          return MotionValue.sampled(
            target: showHours ? 1 : 0,
            speed: MotionSpeed.standard,
            builder: (context, progress, velocity, _) {
              final p = progress.clamp(0.0, 1.0);
              // The note's elastic rim carries the rendered spring velocity.
              // Stretch vertically and compress horizontally without changing
              // its layout, so the hero and day rail never follow the bounce.
              final expressive = MotionPolicy.levelOf(context) == 0;
              final strain = expressive
                  ? velocity.abs() / (12 + velocity.abs())
                  : 0.0;
              Widget stretch(Widget child, double strength) => Transform.scale(
                alignment: AlignmentDirectional.bottomEnd,
                scaleX: 1 - .13 * strain * strength,
                scaleY: 1 + .095 * strain * strength,
                child: child,
              );
              return CountdownLane(
                progress: progress,
                clockHeight: height,
                minuteWidth: minuteWidth,
                hourWidth: reservedHour,
                direction: Directionality.of(context),
                face: face,
                caption: stretch(regularCaption(p), 1),
                deadline: stretch(regularDeadline, .55),
              );
            },
          );
        }

        // Preserve the deployed two-digit height. Expand the horizontal
        // footprint independently so an hour needn't fit inside two digits.
        final available = math.max(0.0, bounds.maxWidth - 9);
        final plainFit = math.min(
          1.0,
          available * (constrainedVertically ? .5 : .625) / plain.width,
        );
        final clockHeight = math.min(
          plain.height * plainFit,
          constrainedVertically ? timerHeight : double.infinity,
        );
        final factor = clockHeight / plain.height;
        final preferred = hourWidth * factor;
        final inset = math.min(9.0, clockHeight * .06);
        // If a stacked caption must be fitted vertically, give it the
        // corresponding extra line width before breaking it into words.
        final labelFit = ((clockHeight - inset) / (4 * lineHeight + 34)).clamp(
          .5,
          1.0,
        );
        final column = minNote * labelFit;
        final gap = (bounds.maxWidth - preferred - column).clamp(4.0, 9.0);
        final remaining = bounds.maxWidth - gap - column;
        final footer = bounds.maxWidth - plain.width * factor - gap;
        // A single, stable choice for this viewport. Switching units cannot
        // move the day rail or force either line through a different layout.
        final below =
            !dense &&
            !sideBySide &&
            preferred <= bounds.maxWidth &&
            remaining < preferred &&
            footer >= unitWidth + scale.scale(84);
        // Tablets can also show the second hour digit at full height.
        // Leave the caption a line of breathing room before widening.
        final wide = constrainedVertically
            ? preferred
            : math.min(longHourWidth * factor, remaining - lineHeight);
        final clockWidth = below
            ? bounds.maxWidth
            : math.max(
                plain.width * factor,
                math.min(math.max(preferred, wide), remaining),
              );
        final noteWidth = math.max(
          minNote,
          (bounds.maxWidth - clockWidth - gap) / labelFit,
        );
        final alignment = below
            ? AlignmentDirectional.bottomStart.resolve(
                Directionality.of(context),
              )
            : Alignment.bottomCenter;
        final face = SizedBox(
          width: clockWidth,
          height: clockHeight,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: alignment,
            child: Transform.translate(
              key: const ValueKey('home-timer-visual-offset'),
              offset: const Offset(0, timerShift),
              child: CountdownRoll(
                value: clockDigits,
                minutes: left,
                style: digits,
                textKey: const ValueKey('home-timer-clock'),
                face: (
                  size: Size(
                    factor > 0 ? clockWidth / factor : plain.width,
                    plain.height,
                  ),
                  alignment: alignment,
                ),
                textScaler: scaler,
              ),
            ),
          ),
        );
        if (below) {
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              face,
              note(unitWidth, wordWidth, footerWidth: footer),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            face,
            SizedBox(width: gap),
            Expanded(
              child: Padding(
                padding: JournalInsets.only(bottom: inset),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: clockHeight - inset),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.bottomStart,
                    child: SizedBox(
                      width: noteWidth,
                      child: note(unitWidth, wordWidth),
                    ),
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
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
              unit: ' $unitLabel',
              suffix: ' $reason',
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
          ContactSurface(
            color: cs.surfaceContainerLow,
            radius: BorderRadius.circular(JournalLayout.cardRadius),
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
    final dateHeader = header(fg, inLesson && current != null);
    final currentActions = <Widget>[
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
    ];
    Widget layout(double open) {
      // Keep one accessible countdown while its two visual densities hand off
      // without overlapping their painted glyphs.
      Widget countdown() => reason.isEmpty
          ? const SizedBox.shrink()
          : Semantics(
              label: '$spokenDuration $reason в $endTime',
              excludeSemantics: true,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const SizedBox(height: JournalLayout.space3),
                  HomeTimerHandoff(
                    open: open,
                    compact: compactTimer,
                    expanded: timer,
                  ),
                ],
              ),
            );

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeMetricTrack(
            open: open,
            innerGap: dense ? JournalLayout.space2 : JournalLayout.space3,
            bottomInset: dense ? 8 : 12 + 4 * open,
            inside: expandedMetrics,
            outside: foldedMetrics,
            hero: (slot) => HeroSurface(
              tone: tone,
              revision: dateOnly(now),
              expansion: open,
              lessonLayout: true,
              tight: dense,
              header: dateHeader,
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
                    HomeFoldReveal(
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
                      HomeFoldReveal(
                        amount: open,
                        fit: true,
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
                  if (slot != null) ClipRect(child: slot),
                ],
              ),
            ),
          ),
          Padding(
            padding: const JournalInsets.symmetric(
              horizontal: JournalLayout.inset,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...currentActions,
                HomeFoldReveal(amount: open, child: expandedExtra),
              ],
            ),
          ),
        ],
      );
    }

    return HomeFold(folded: folded, builder: layout);
  }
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
    return ConnectedBand.actions(
      count: actions.length,
      child: IntrinsicHeight(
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
                            color: i == 0
                                ? cs.onPrimaryContainer
                                : cs.onSurface,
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
      ),
    );
  }
}

class _LessonHeading extends StatelessWidget {
  const _LessonHeading(
    this.title, {
    required this.style,
    required this.maxLines,
    required this.singleLine,
  });
  final bool singleLine;
  final String title;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    Widget label(TextStyle face, int lines, {String? preview}) => Text(
      preview ?? title,
      semanticsLabel: preview == null ? null : title,
      style: face,
      maxLines: lines,
      overflow: TextOverflow.ellipsis,
    );
    if (maxLines != 1) return label(style, maxLines);
    return MotionSize(
      duration: Motion.medium,
      curve: Motion.standard,
      alignment: AlignmentDirectional.topStart,
      child: LayoutBuilder(
        builder: (context, box) {
          final painter = TextPainter(
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
            locale: Localizations.maybeLocaleOf(context),
            maxLines: 1,
          );
          try {
            final first = title.split(' / ').first;
            final requiredText = first == title ? first : '$first…';
            final inherited = DefaultTextStyle.of(context).style;
            bool fits(String content, TextStyle face, int lines) {
              painter
                ..maxLines = lines
                ..text = TextSpan(text: content, style: inherited.merge(face))
                ..layout(maxWidth: box.maxWidth);
              return !painter.didExceedMaxLines;
            }

            if (fits(requiredText, style, 1)) return label(style, 1);
            final compact = style.copyWith(
              fontVariations: const [FontVariation('wdth', 68)],
              letterSpacing: -.4,
            );
            if (fits(requiredText, compact, 1)) return label(compact, 1);
            // Keep the first subject whole, reserving room for the continuation
            // of a subgroup list. Neither fold progress nor time affects wrapping.
            final limit = singleLine
                ? 1
                : first == title
                ? 4
                : 5;
            for (var lines = 2; lines <= limit; lines++) {
              for (final face in [style, compact]) {
                if (!fits(requiredText, face, lines)) continue;
                final words = RegExp(r'\S+').allMatches(first);
                if (words.every(
                  (word) =>
                      painter
                          .getBoxesForSelection(
                            TextSelection(
                              baseOffset: word.start,
                              extentOffset: word.end,
                            ),
                          )
                          .length ==
                      1,
                )) {
                  return label(face, lines);
                }
              }
            }
            // Extremely long subject: keep the identifying end as well as the
            // beginning. The full name remains available to assistive technology.
            final lines = math.min(3, limit);
            final words = first.split(RegExp(r'\s+'));
            if (words.length > 1) {
              // Prefer the whole distinguishing noun over a broken word.
              // Keep the longest prefix that fits beside the last word.
              final end = words.last;
              for (var n = math.min(8, words.length - 2); n > 0; n--) {
                final name = '${words.take(n).join(' ')}… $end';
                if (fits(name, compact, lines))
                  return label(compact, lines, preview: name);
              }
              final prefix = words.first.characters;
              for (final face in [
                compact,
                if (lines == 1)
                  compact.copyWith(
                    fontSize: style.fontSize! * .90,
                    fontVariations: const [FontVariation('wdth', 52)],
                  ),
              ]) {
                String short(int n) =>
                    n == 0 ? '…$end' : '${prefix.take(n)}… $end';
                if (!fits(short(0), face, lines)) continue;
                var start = 0, stop = math.min(32, prefix.length - 1);
                while (start < stop) {
                  final n = (start + stop + 1) ~/ 2;
                  if (fits(short(n), face, lines)) {
                    start = n;
                  } else {
                    stop = n - 1;
                  }
                }
                return label(face, lines, preview: short(start));
              }
            }
            final chars = first.characters;
            var low = 1, high = math.min(96, chars.length ~/ 2);
            String preview(int n) => '${chars.take(n)}…${chars.takeLast(n)}';
            while (low < high) {
              final n = (low + high + 1) ~/ 2;
              if (fits(preview(n), compact, lines)) {
                low = n;
              } else {
                high = n - 1;
              }
            }
            return label(compact, lines, preview: preview(low));
          } finally {
            painter.dispose();
          }
        },
      ),
    );
  }
}
