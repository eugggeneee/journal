import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/schedule_changes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/sheet.dart';
import 'lesson_card.dart' show LessonCard;

const _title = 'Что изменилось';

void showScheduleChanges(
  BuildContext context,
  DaySchedule schedule,
  AppStore store,
) {
  final before = schedule.previousSlots;
  if (before == null) return;
  final changes = compareScheduleSlots(before, schedule.slots);
  if (changes.isEmpty) return;
  _showChanges(context, schedule, changes);
}

void _showChanges(
  BuildContext context,
  DaySchedule schedule,
  List<LessonChange> changes,
) => showAdaptiveSheet<void>(
  context,
  (_) => _ScheduleChangesSheet(schedule: schedule, changes: changes),
);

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
    void open() => _showChanges(context, schedule, changes);

    const outer = Radius.circular(JournalLayout.shapeXl);
    const inner = Radius.circular(JournalLayout.joinedRadius);
    const leadingShape = BorderRadiusDirectional.horizontal(
      start: outer,
      end: inner,
    );
    const trailingShape = BorderRadiusDirectional.horizontal(
      start: inner,
      end: outer,
    );
    final label = context.tt.labelLarge?.copyWith(
      fontWeight: JournalType.emphasis,
    );
    return Semantics(
      button: true,
      label: '$_title: ${pairsText(changes.length)}',
      excludeSemantics: true,
      onTap: open,
      child: TextButton(
        key: const ValueKey('schedule-changes'),
        style: TextButton.styleFrom(
          minimumSize: const Size(48, JournalLayout.touchTarget),
          padding: JournalInsets.zero,
          foregroundColor: cs.onPrimaryContainer,
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
        onPressed: open,
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minHeight: JournalLayout.touchTarget,
          ),
          child: IntrinsicHeight(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: Ink(
                    decoration: ShapeDecoration(
                      color: cs.primaryContainer,
                      shape: const RoundedRectangleBorder(
                        borderRadius: leadingShape,
                      ),
                    ),
                    padding: JournalInsets.symmetric(
                      horizontal: compact ? 12 : 16,
                      vertical: 8,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.history_rounded, size: 20),
                        if (!compact) ...[
                          const SizedBox(width: JournalLayout.space2),
                          Flexible(child: Text(_title, style: label)),
                        ],
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: JournalLayout.groupGap),
                Ink(
                  decoration: ShapeDecoration(
                    color: cs.secondaryContainer,
                    shape: const RoundedRectangleBorder(
                      borderRadius: trailingShape,
                    ),
                  ),
                  padding: const JournalInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${changes.length}',
                        style: label?.copyWith(color: cs.onSecondaryContainer),
                      ),
                      const SizedBox(width: JournalLayout.space1),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 20,
                        color: cs.onSecondaryContainer,
                      ),
                    ],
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

class _ScheduleChangesSheet extends StatelessWidget {
  const _ScheduleChangesSheet({required this.schedule, required this.changes});

  final DaySchedule schedule;
  final List<LessonChange> changes;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final cs = context.cs;
      final size = MediaQuery.sizeOf(context);
      final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
      // Короткая шторка оставляет видимым выбранный день. На коротком экране
      // или при крупном тексте отдаём больше места прокручиваемым правкам.
      final fraction = switch ((size.width, size.height, scale)) {
        (_, < 500, _) || (_, _, > 1.3) => .94,
        (>= 700, _, _) => .86,
        _ => .53,
      };
      final visible = changes.take(3);
      final details = visible
          .fold(
            0,
            (total, change) => total + _summarize(change).details.length - 1,
          )
          .clamp(0, 3);
      final base = size.height * fraction;
      final floor = 154.0 + visible.length * 88;
      final sizing = fraction == .53
          ? (base < floor ? floor : base) + details * JournalLayout.shapeL
          : base;
      final height = sizing.clamp(0.0, constraints.maxHeight).toDouble();
      return SizedBox(
        height: height,
        child: SheetScaffold(
          title: _title,
          subtitle: '${longDate(schedule.date)} · группа ${schedule.group}',
          leading: CookieIcon(
            icon: Icons.history_rounded,
            size: 52,
            bg: cs.primaryContainer,
            fg: cs.onPrimaryContainer,
          ),
          adaptiveChrome: true,
          footer: FilledButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Понятно'),
          ),
          children: [
            for (final (index, change) in changes.indexed) ...[
              if (index > 0) const SizedBox(height: JournalLayout.groupGap),
              _ChangeRow(
                key: ValueKey('schedule-change-${change.number}'),
                change: change,
                index: index,
                count: changes.length,
              ),
            ],
          ],
        ),
      );
    },
  );
}

enum _ChangeKind {
  room('кабинет', Icons.meeting_room_outlined),
  subject('предмет', Icons.swap_horiz_rounded),
  teacher('преподаватель', Icons.person_outline_rounded),
  updated('уточнена', Icons.compare_arrows_rounded),
  added('добавлена', Icons.event_available_outlined),
  removed('убрана', Icons.event_busy_outlined);

  const _ChangeKind(this.caption, this.icon);
  final String caption;
  final IconData icon;

  Tone tone(BuildContext context) {
    final cs = context.cs;
    return switch (this) {
      room => Tone(cs.primaryContainer, cs.onPrimaryContainer),
      subject ||
      teacher ||
      updated => Tone(cs.secondaryContainer, cs.onSecondaryContainer),
      added => context.accents.mint.tone,
      removed => context.accents.rose.tone,
    };
  }
}

typedef _Detail = ({String text, String? spoken});
typedef _ChangeSummary = ({
  _ChangeKind kind,
  String title,
  List<_Detail> details,
});

_Detail _detail(String text, {String? spoken}) => (text: text, spoken: spoken);

String _normalized(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();

String _shown(String value) => value.trim().isEmpty ? 'не указано' : value;

String _titleFor(LessonSlot slot) {
  final names = slot.subjects.where((subject) => subject.trim().isNotEmpty);
  return names.isEmpty ? 'Пара' : names.join(' / ');
}

String _where(LessonEntry entry) => [
  if (entry.room.trim().isNotEmpty) LessonCard.roomText(entry.room),
  if (entry.teacher.trim().isNotEmpty) entry.teacher,
].join(' · ');

String _entry(LessonEntry entry) => [
  _shown(entry.subject),
  if (_where(entry).isNotEmpty) _where(entry),
].join(' · ');

_ChangeSummary _summarize(LessonChange change) {
  final before = change.before;
  final after = change.after;
  if (before == null || after == null) {
    final slot = (after ?? before)!;
    final removed = after == null;
    return (
      kind: removed ? _ChangeKind.removed : _ChangeKind.added,
      title: _titleFor(slot),
      details: [
        _detail(removed ? 'В расписании больше нет' : 'Появилась в расписании'),
        if (slot.entries.length == 1 && _where(slot.entries.single).isNotEmpty)
          _detail(_where(slot.entries.single)),
        if (slot.entries.length > 1)
          for (final entry in slot.entries) _detail(_entry(entry)),
      ],
    );
  }
  if (before.entries.length == 1 && after.entries.length == 1) {
    final a = before.entries.single;
    final b = after.entries.single;
    final fields = <(_ChangeKind, String, String)>[
      (_ChangeKind.subject, a.subject, b.subject),
      (_ChangeKind.room, a.room, b.room),
      (_ChangeKind.teacher, a.teacher, b.teacher),
    ].where((f) => _normalized(f.$2) != _normalized(f.$3)).toList();
    if (fields.length == 1) {
      final (kind, old, current) = fields.single;
      final detail = kind == _ChangeKind.subject && old.trim().isNotEmpty
          ? _detail('Вместо «$old»')
          : _detail(
              '${_shown(old)} → ${_shown(current)}',
              spoken: 'Было: ${_shown(old)}. Стало: ${_shown(current)}',
            );
      return (kind: kind, title: _titleFor(after), details: [detail]);
    }
    return (
      kind: _ChangeKind.updated,
      title: _titleFor(after),
      details: [
        for (final (kind, old, current) in fields)
          _detail(
            '${kind.caption}: ${_shown(old)} → ${_shown(current)}',
            spoken:
                '${kind.caption}. Было: ${_shown(old)}. '
                'Стало: ${_shown(current)}',
          ),
      ],
    );
  }
  // Нельзя надёжно сопоставить подгруппы по порядку строк: сохраняем обе
  // версии целиком, не приписывая аудиторию или преподавателя другой группе.
  return (
    kind: _ChangeKind.updated,
    title: _titleFor(after),
    details: [
      _detail('Было: ${before.entries.map(_entry).join(' / ')}'),
      _detail('Стало: ${after.entries.map(_entry).join(' / ')}'),
    ],
  );
}

class _ChangeRow extends StatelessWidget {
  const _ChangeRow({
    super.key,
    required this.change,
    required this.index,
    required this.count,
  });

  final LessonChange change;
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) {
    final (:kind, :title, :details) = _summarize(change);
    final tt = context.tt;
    final muted = context.cs.onSurfaceVariant;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: context.cs.surfaceContainer,
        borderRadius: segmentRadius(index, count),
      ),
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 12, vertical: 12),
        child: Row(
          children: [
            ExcludeSemantics(
              child: IconBox(
                icon: kind.icon,
                size: 40,
                tone: kind.tone(context),
              ),
            ),
            const SizedBox(width: JournalLayout.space3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${change.number}-я пара · ${kind.caption}',
                    style: tt.bodySmall?.copyWith(color: muted),
                  ),
                  Text(
                    title,
                    style: tt.titleMedium?.copyWith(
                      fontWeight: JournalType.emphasis,
                    ),
                  ),
                  for (final detail in details)
                    Text(
                      detail.text,
                      semanticsLabel: detail.spoken,
                      // Сохраняем порядок «было → стало» и в зеркальной шапке.
                      textDirection: detail.spoken == null
                          ? null
                          : TextDirection.ltr,
                      textAlign: Directionality.of(context) == TextDirection.rtl
                          ? TextAlign.right
                          : TextAlign.left,
                      style: tt.bodyMedium?.copyWith(color: muted),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
