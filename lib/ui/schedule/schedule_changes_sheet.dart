import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/schedule_changes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';
import 'calendar_grid.dart';
import 'lesson_card.dart';

Future<void> showScheduleChanges(
  BuildContext context, {
  required DaySchedule schedule,
  required AppStore store,
}) async {
  final before = schedule.previousSlots;
  if (before == null) return;
  final changes = compareScheduleSlots(before, schedule.slots);
  if (changes.isEmpty) return;
  await showAdaptiveSheet<void>(
    context,
    (_) => _ScheduleChangesSheet(
      schedule: schedule,
      store: store,
      changes: changes,
    ),
  );
}

class ScheduleChangesButton extends StatelessWidget {
  const ScheduleChangesButton({
    super.key,
    required this.schedule,
    required this.store,
    this.compact = false,
  });

  final DaySchedule schedule;
  final AppStore store;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final before = schedule.previousSlots;
    if (before == null) return const SizedBox.shrink();
    final changes = compareScheduleSlots(before, schedule.slots);
    if (changes.isEmpty) return const SizedBox.shrink();
    final cs = context.cs;
    void open() =>
        showScheduleChanges(context, schedule: schedule, store: store);
    final count = changes.length.toString();
    return Semantics(
      button: true,
      label: 'Что изменилось: ' + pairsText(changes.length),
      excludeSemantics: true,
      onTap: open,
      child: FilledButton.tonal(
        key: const ValueKey('schedule-changes'),
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, JournalLayout.touchTarget),
          padding: const JournalInsets.symmetric(horizontal: 12, vertical: 6),
        ),
        onPressed: open,
        child: Wrap(
          alignment: WrapAlignment.center,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            const Icon(Icons.history_rounded, size: 20),
            if (!compact) const Text('Что изменилось'),
            DecoratedBox(
              decoration: BoxDecoration(
                color: cs.surface,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Padding(
                padding: const JournalInsets.symmetric(
                  horizontal: 8,
                  vertical: 2,
                ),
                child: Text(
                  count,
                  style: context.tt.labelMedium?.copyWith(color: cs.onSurface),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ScheduleChangesSheet extends StatelessWidget {
  const _ScheduleChangesSheet({
    required this.schedule,
    required this.store,
    required this.changes,
  });

  final DaySchedule schedule;
  final AppStore store;
  final List<LessonChange> changes;

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    final cs = context.cs;
    final beforeTones = darkerLessons(schedule.previousSlots!);
    final afterTones = darkerLessons(schedule.slots);
    Widget caption(String text, {bool current = false}) => Padding(
      padding: const JournalInsets.fromLTRB(2, 0, 0, 6),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: tt.labelLarge?.copyWith(
            color: current ? cs.primary : cs.onSurfaceVariant,
          ),
        ),
      ),
    );
    Widget lesson(LessonSlot slot, Set<int> tones) => LessonCard(
      slot: slot,
      date: schedule.date,
      store: store,
      darker: tones.contains(slot.number),
      readOnly: true,
    );
    return SheetScaffold(
      title: 'Что изменилось',
      subtitle: [
        longDate(schedule.date),
        'группа ' + schedule.group,
      ].join(' · '),
      leading: CookieIcon(
        icon: Icons.history_rounded,
        size: 56,
        bg: cs.primaryContainer,
        fg: cs.onPrimaryContainer,
      ),
      adaptiveChrome: true,
      footer: FilledButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Понятно'),
      ),
      children: [
        Text(
          'На экране расписания уже показана последняя сохранённая версия.',
          style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        for (final (i, change) in changes.indexed) ...[
          if (i > 0) ...[
            const SizedBox(height: 12),
            const Divider(height: 1),
            const SizedBox(height: 12),
          ],
          if (change.before case final before?) ...[
            caption(
              change.after == null ? 'Было · убрано из расписания' : 'Было',
            ),
            lesson(before, beforeTones),
          ],
          if (change.before != null && change.after != null)
            const SizedBox(height: 8),
          if (change.after case final after?) ...[
            caption(
              change.before == null
                  ? 'Стало · добавлено в расписание'
                  : 'Стало',
              current: true,
            ),
            lesson(after, afterTones),
          ],
        ],
      ],
    );
  }
}
