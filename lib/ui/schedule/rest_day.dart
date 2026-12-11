import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../app/scope.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/settings_tiles.dart';
import 'marks.dart';
import 'schedule_state_panel.dart';

/// Состояние дня без пар (выходной, нет занятий): что делать дальше и, по желанию, итоги недели.
/// Показывает ближайший учебный день из сохранённых расписаний; нажатие открывает его.
class RestDay extends StatelessWidget {
  const RestDay({
    super.key,
    required this.date,
    required this.store,
    required this.onJump,
    required this.icon,
    required this.title,
    required this.message,
    this.eyebrow,
    this.onChooseGroup,
    this.recap = false,
  });
  final DateTime date;
  final AppStore store;
  final ValueChanged<DateTime> onJump;
  final IconData icon;
  final String title;
  final String message;
  final String? eyebrow;
  final VoidCallback? onChooseGroup;

  /// Показывать итоги прошедшей недели (для воскресенья).
  final bool recap;

  /// Ближайший день после [date] (в пределах недели), у которого сохранены пары.
  DaySchedule? _nextStudyDay() {
    for (var k = 1; k <= 8; k++) {
      final s = store.cachedSchedule(store.settings.group, addDays(date, k));
      if (s != null && s.slots.isNotEmpty) return s;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final next = _nextStudyDay();
    final rows = <_Info>[];

    if (next != null) {
      final profile = store.bellProfileFor(next.date);
      final bells = [for (final s in next.slots) profile[s.number]]
          .whereType<BellSlot>()
          .toList();
      var span = '';
      if (bells.isNotEmpty) {
        final from = bells.map((b) => b.start).reduce((a, b) => a < b ? a : b);
        final to = bells.map((b) => b.end).reduce((a, b) => a > b ? a : b);
        span = ' · ${shortRange(from, to)}';
      }
      final target = next.date;
      rows.add(
        _Info(
          icon: Icons.event_rounded,
          tone: Tone(cs.surfaceContainerHigh, cs.onSurfaceVariant),
          title: 'Дальше: ${relativeDay(target)}',
          subtitle:
              '${shortDate(target)} · ${pairsText(next.slots.length)}$span',
          onTap: () => onJump(target),
        ),
      );
    }

    if (recap) {
      final from = addDays(date, -6);
      var pairs = 0;
      for (var k = 0; k < 7; k++) {
        final s = store.cachedSchedule(store.settings.group, addDays(from, k));
        if (s != null) pairs += s.slots.length;
      }
      var hours = 0;
      for (final a in store.absences) {
        final d = dateOnly(a.date);
        if (!d.isBefore(from) && !d.isAfter(date)) hours += a.hours;
      }
      if (pairs > 0 || hours > 0) {
        rows.add(
          _Info(
            icon: Icons.insights_rounded,
            tone: hours > 0
                ? absenceTone(context, excused: false)
                : Tone(cs.surfaceContainerHigh, cs.onSurfaceVariant),
            title: 'Итоги недели',
            subtitle: hours > 0
                ? '${pairsText(pairs)} · пропущено ${hoursText(hours)}'
                : '${pairsText(pairs)} · без пропусков',
          ),
        );
      }
    }

    final existing = store.markFor(date, 0);
    final markAction = (
      run: () => showRestDayMarkMenu(context, date),
      label: existing == null ? 'Добавить пометку' : 'Изменить пометку',
      icon: existing == null
          ? Icons.bookmark_add_outlined
          : Icons.edit_outlined,
    );
    return ScheduleStatePanel(
      date: date,
      icon: icon,
      title: title,
      message: message,
      eyebrow: eyebrow,
      highlighted: onChooseGroup == null,
      tonal: onChooseGroup != null,
      action: onChooseGroup == null
          ? markAction
          : (
              icon: Icons.groups_outlined,
              label: 'Выбрать группу',
              run: onChooseGroup!,
            ),
      next: next == null
          ? null
          : (
              icon: Icons.arrow_forward_rounded,
              label: rows.first.title,
              run: () => onJump(next.date),
            ),
      details: [
        if (store.marksOn(date).isNotEmpty)
          Builder(
            builder: (context) => MarksSection(
              date: date,
              store: StoreScope.of(context),
              slots: const [],
            ),
          ),
        if (onChooseGroup != null)
          Builder(
            builder: (context) => OutlinedButton.icon(
              onPressed: () {
                Navigator.of(context).pop();
                markAction.run();
              },
              icon: Icon(markAction.icon),
              label: Text(markAction.label),
            ),
          ),
        for (var i = 0; i < rows.length; i++)
          Builder(
            builder: (context) => SegmentCard(
              index: i,
              count: rows.length,
              onTap: rows[i].onTap == null
                  ? null
                  : () {
                      Navigator.of(context).pop();
                      rows[i].onTap!();
                    },
              child: BadgeRow(
                icon: rows[i].icon,
                title: rows[i].title,
                subtitle: rows[i].subtitle,
                tone: rows[i].tone,
                showChevron: rows[i].onTap != null,
              ),
            ),
          ),
      ],
    );
  }
}

class _Info {
  const _Info({
    required this.icon,
    required this.tone,
    required this.title,
    required this.subtitle,
    this.onTap,
  });
  final IconData icon;
  final Tone tone;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
}
