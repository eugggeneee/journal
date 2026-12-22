import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../schedule/marks.dart';
import 'hero_surface.dart';
import 'hero_reading.dart';

/// Выходной использует тот же герой, что и учебный день на главной.
/// Следующий день и итоги недели остаются доступны под основной карточкой.
class HomeRestHero extends StatelessWidget {
  const HomeRestHero({
    super.key,
    required this.date,
    required this.store,
    required this.openDay,
    required this.header,
    required this.reason,
    required this.showNote,
    this.note,
    this.metrics,
  });
  final DateTime date;
  final AppStore store;
  final ValueChanged<DateTime> openDay;
  final Widget Function(Color) header;
  final RestReason? reason;
  final bool showNote;
  final String? note;
  final Widget Function(Tone, bool)? metrics;

  String get _caption => switch (reason) {
    RestReason.sunday => 'Воскресенье · нет расписания',
    RestReason.saturdayNoLessons => 'Суббота · нет расписания',
    RestReason.deadline => 'Расписание пока не опубликовано',
    RestReason.possible => 'Ждём публикацию расписания',
    null => 'Расписание на сегодня',
  };

  DaySchedule? _nextDay() {
    for (var k = 1; k <= 8; k++) {
      final result = store.cachedSchedule(
        store.settings.group,
        addDays(date, k),
      );
      if (result != null && result.slots.isNotEmpty) return result;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final tone = Tone(cs.primaryContainer, cs.onPrimaryContainer);
    final folded = store.settings.dayCardFolded;
    final next = _nextDay();
    final from = addDays(date, -6);
    var pairs = 0;
    for (var k = 0; k < 7; k++) {
      pairs +=
          store
              .cachedSchedule(store.settings.group, addDays(from, k))
              ?.slots
              .length ??
          0;
    }
    final hours = store.absences
        .where(
          (a) =>
              !dateOnly(a.date).isBefore(from) &&
              !dateOnly(a.date).isAfter(date),
        )
        .fold(0, (total, a) => total + a.hours);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroSurface(
          revision: (date, reason, note, showNote),
          tone: tone,
          compact: folded,
          header: header,
          footer: !folded ? metrics?.call(tone, false) : null,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              LayoutBuilder(
                builder: (context, box) {
                  final compactWidth =
                      box.maxWidth <
                      MediaQuery.textScalerOf(context).scale(240);
                  final badge = HomePhaseBadge(
                    tone: tone,
                    shape: reason == null
                        ? JournalShape.clover
                        : JournalShape.softCookie,
                    child: Icon(
                      reason == null
                          ? Icons.wb_sunny_outlined
                          : Icons.event_outlined,
                      color: tone.bg,
                      size: 24,
                    ),
                  );
                  final title = Semantics(
                    header: true,
                    child: Text(
                      reason == null ? 'Выходной' : 'Возможно, выходной',
                      style: tt.headlineMedium?.copyWith(
                        color: tone.fg,
                        height: 1.1,
                        fontWeight: JournalType.heading,
                      ),
                    ),
                  );
                  final caption = Text(
                    _caption,
                    style: tt.labelLarge?.copyWith(color: tone.fg),
                  );
                  final control = IconButton(
                    tooltip: folded
                        ? 'Развернуть карточку'
                        : 'Свернуть карточку',
                    style: IconButton.styleFrom(
                      backgroundColor: tone.fg.withValues(alpha: .09),
                      foregroundColor: tone.fg,
                    ),
                    icon: Icon(
                      folded
                          ? Icons.keyboard_double_arrow_down_rounded
                          : Icons.keyboard_double_arrow_up_rounded,
                    ),
                    onPressed: () {
                      Haptics.selection();
                      store.setDayCardFolded(!folded);
                    },
                  );
                  if (compactWidth) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(children: [badge, const Spacer(), control]),
                        const SizedBox(height: JournalLayout.space2),
                        caption,
                        const SizedBox(height: JournalLayout.space1),
                        title,
                      ],
                    );
                  }
                  return Row(
                    children: [
                      badge,
                      const SizedBox(width: JournalLayout.space3),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            caption,
                            const SizedBox(height: JournalLayout.space1),
                            title,
                          ],
                        ),
                      ),
                      const SizedBox(width: JournalLayout.space2),
                      control,
                    ],
                  );
                },
              ),
              if (!folded) ...[
                const SizedBox(height: JournalLayout.space3),
                HomeHeroReading(
                  key: const ValueKey('home-rest-reading'),
                  tone: tone,
                  motif: reason == null
                      ? HomeHeroMotif.sun
                      : HomeHeroMotif.horizon,
                  caption: reason == null
                      ? 'Занятий сегодня нет.'
                      : showNote && note != null
                      ? note!
                      : reason == RestReason.possible
                      ? 'После 16:00 по Минску проверьте расписание ещё раз.'
                      : 'Если колледж опубликует пары, они появятся здесь после обновления.',
                ),
                if (reason == null && showNote && note != null)
                  Text(note!, style: tt.bodySmall?.copyWith(color: tone.fg)),
              ],
              SizedBox(
                height: folded ? JournalLayout.space2 : JournalLayout.space3,
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _DayNoteAction(
                  tone: tone,
                  editing: store.markFor(date, 0) != null,
                  onPressed: () => showRestDayMarkMenu(context, date),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const JournalInsets.symmetric(horizontal: 16),
          child: Column(
            children: [
              if (folded && metrics != null) ...[
                const SizedBox(height: 12),
                metrics!(tone, false),
              ],
              if (!folded && next != null) ...[
                const SizedBox(height: 16),
                SegmentCard(
                  index: 0,
                  count: 1,
                  onTap: () => openDay(next.date),
                  child: JournalRow(
                    leading: IconBox(
                      icon: Icons.calendar_today_rounded,
                      tone: neutralTone(context),
                    ),
                    title: 'Дальше: ${relativeDay(next.date).toLowerCase()}',
                    subtitle:
                        '${shortDate(next.date)} · ${pairsText(next.slots.length)}',
                    trailing: CookieIcon(
                      icon: Icons.chevron_right_rounded,
                      size: 40,
                      bg: cs.surfaceContainerHigh,
                      fg: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
              if (!folded && (pairs != 0 || hours != 0)) ...[
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _RecapTile(
                        label: 'Пары за неделю',
                        value: '$pairs',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _RecapTile(
                        label: 'Пропущено',
                        value: hours == 0 ? 'без пропусков' : hoursText(hours),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// A secondary action on the hero itself. The expressive leading inset is
/// decorative, not a second hit target: keyboard and assistive actions stay
/// on the native Material button.
class _DayNoteAction extends StatelessWidget {
  const _DayNoteAction({
    required this.tone,
    required this.editing,
    required this.onPressed,
  });
  final Tone tone;
  final bool editing;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final fill = Color.alphaBlend(tone.fg.withValues(alpha: .13), tone.bg);
    final a = tone.fg.computeLuminance(), b = fill.computeLuminance();
    final contrast = a > b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    final ink = contrast >= 4.5 ? tone.fg : onColorFor(fill);
    const restShape = RoundedRectangleBorder(
      borderRadius: BorderRadiusDirectional.only(
        topStart: Radius.circular(14),
        bottomStart: Radius.circular(8),
        topEnd: Radius.circular(24),
        bottomEnd: Radius.circular(24),
      ),
    );
    const pressedShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.all(Radius.circular(12)),
    );
    return FilledButton.tonalIcon(
      key: const ValueKey('home-rest-note-action'),
      style:
          FilledButton.styleFrom(
            minimumSize: const Size(48, 48),
            tapTargetSize: MaterialTapTargetSize.padded,
            visualDensity: VisualDensity.standard,
            backgroundColor: fill,
            foregroundColor: ink,
            padding: const EdgeInsetsDirectional.fromSTEB(8, 7, 16, 7),
            textStyle: context.tt.labelLarge?.copyWith(
              fontWeight: JournalType.emphasis,
            ),
          ).copyWith(
            shape: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.pressed)
                  ? pressedShape
                  : restShape,
            ),
            side: WidgetStateProperty.resolveWith(
              (states) => states.contains(WidgetState.focused)
                  ? BorderSide(color: ink, width: 2)
                  : BorderSide.none,
            ),
          ),
      onPressed: onPressed,
      icon: ExcludeSemantics(
        child: SizedBox.square(
          dimension: 30,
          child: DecoratedBox(
            decoration: ShapeDecoration(
              shape: expressiveShape(JournalShape.squircle),
              color: ink,
            ),
            child: Icon(
              editing ? Icons.edit_note_rounded : Icons.bookmark_add_outlined,
              size: 19,
              color: fill,
            ),
          ),
        ),
      ),
      label: Text(editing ? 'Изменить пометку' : 'Добавить пометку'),
    );
  }
}

class _RecapTile extends StatelessWidget {
  const _RecapTile({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const JournalInsets.all(16),
    decoration: BoxDecoration(
      color: context.cs.surfaceContainerLow,
      borderRadius: BorderRadius.circular(JournalLayout.shapeL),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: context.tt.labelMedium?.copyWith(
            color: context.cs.onSurfaceVariant,
          ),
        ),
        Text(value, style: context.tt.titleMedium),
      ],
    ),
  );
}
