import 'package:material_ui/material_ui.dart';

import '../foundation/journal_theme.dart';
import 'shapes.dart';

enum EmptyRecordsKind { grades, absences }

/// Первый шаг в журнале. Иллюстрация и текст лежат прямо на фоне страницы.
class EmptyRecords extends StatelessWidget {
  const EmptyRecords({
    super.key,
    required this.kind,
    required this.onAdd,
    this.onDetails,
  });

  final EmptyRecordsKind kind;
  final VoidCallback onAdd;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final grades = kind == EmptyRecordsKind.grades;
    final cs = context.cs;
    return Align(
      alignment: AlignmentDirectional.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: Padding(
          padding: const JournalInsets.fromLTRB(24, 28, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: _RecordIllustration(kind: kind),
              ),
              const SizedBox(height: 22),
              Text(
                grades ? 'Шкала от 1 до 10' : 'Запас часов не тронут',
                style: context.tt.labelLarge?.copyWith(color: cs.primary),
              ),
              const SizedBox(height: 8),
              Semantics(
                header: true,
                child: Text(
                  grades ? 'Пока нет отметок' : 'Пропусков нет',
                  style: context.tt.displaySmall?.copyWith(
                    color: cs.onSurface,
                    height: 1.08,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                grades
                    ? 'Запишите первую отметку. Здесь появятся средний балл и динамика по предметам.'
                    : 'Если пропустите занятие, запишите его здесь. Journal посчитает часы и остаток за семестр.',
                style: context.tt.bodyLarge?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 22),
              Wrap(
                spacing: 12,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: Text(grades ? 'Добавить отметку' : 'Пропуск'),
                    onPressed: onAdd,
                  ),
                  if (onDetails case final details?)
                    TextButton.icon(
                      icon: const Icon(Icons.school_outlined),
                      label: const Text('Подробнее о семестре'),
                      onPressed: details,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Статичная композиция: раскрытый журнал и метки оценок / календарь и часы.
/// Фигуры декоративные: не получают фокус и не озвучиваются как реальные записи.
class _RecordIllustration extends StatelessWidget {
  const _RecordIllustration({required this.kind});

  final EmptyRecordsKind kind;

  @override
  Widget build(BuildContext context) {
    final grades = kind == EmptyRecordsKind.grades;
    final cs = context.cs;
    final base = primaryTone(cs);
    final companion = grades
        ? gradeTone(context, 9)
        : absenceTone(context, excused: true);
    final accent = grades ? gradeTone(context, 4) : secondaryTone(cs);
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          width: 184,
          height: 124,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              PositionedDirectional(
                start: 5,
                bottom: 10,
                child: Transform.rotate(
                  angle: grades ? -.18 : -.36,
                  child: _Emblem(
                    width: 124,
                    height: 72,
                    shape: grades ? JournalShape.pill : JournalShape.softCookie,
                    tone: companion,
                  ),
                ),
              ),
              PositionedDirectional(
                top: 0,
                end: 22,
                child: _Emblem(
                  width: grades ? 30 : 36,
                  height: grades ? 30 : 36,
                  shape: grades ? JournalShape.clover : JournalShape.squircle,
                  tone: accent,
                ),
              ),
              PositionedDirectional(
                start: 29,
                top: 8,
                child: Transform.rotate(
                  angle: grades ? -.16 : .12,
                  child: _Emblem(
                    width: 92,
                    height: 92,
                    shape: grades ? JournalShape.squircle : JournalShape.clover,
                    tone: base,
                    icon: grades
                        ? Icons.menu_book_rounded
                        : Icons.calendar_month_rounded,
                    iconSize: 41,
                  ),
                ),
              ),
              PositionedDirectional(
                end: 2,
                bottom: 7,
                child: Transform.rotate(
                  angle: grades ? -.12 : .12,
                  child: _Emblem(
                    width: 55,
                    height: 55,
                    shape: grades ? JournalShape.softCookie : JournalShape.pill,
                    tone: companion,
                    icon: grades
                        ? Icons.show_chart_rounded
                        : Icons.schedule_rounded,
                    iconSize: 28,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Emblem extends StatelessWidget {
  const _Emblem({
    required this.width,
    required this.height,
    required this.shape,
    required this.tone,
    this.icon,
    this.iconSize,
  });

  final double width, height;
  final JournalShape shape;
  final Tone tone;
  final IconData? icon;
  final double? iconSize;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: height,
    child: DecoratedBox(
      decoration: ShapeDecoration(
        color: tone.bg,
        shape: expressiveShape(shape),
      ),
      child: icon == null
          ? null
          : Center(
              child: Icon(icon, size: iconSize, color: tone.fg),
            ),
    ),
  );
}
