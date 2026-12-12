import 'package:material_ui/material_ui.dart';

import '../foundation/journal_theme.dart';
import 'shapes.dart';
import 'widgets.dart';

enum EmptyRecordsKind { grades, absences }

/// У пустого экрана нет прокрутки: действия и настройки всегда на странице.
class EmptyRecordsPage extends StatelessWidget {
  const EmptyRecordsPage({
    super.key,
    required this.kind,
    required this.onAdd,
    required this.settingsAction,
    this.onDetails,
  });

  final EmptyRecordsKind kind;
  final VoidCallback onAdd;
  final Widget settingsAction;
  final VoidCallback? onDetails;

  @override
  Widget build(BuildContext context) {
    final grades = kind == EmptyRecordsKind.grades;
    return ContentFrame(
      child: SafeArea(
        bottom: false,
        left: false,
        right: false,
        child: LayoutBuilder(
          builder: (context, box) => Column(
            children: [
              ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: box.maxHeight < 320 ? 56 : kHeaderHeight,
                ),
                child: Padding(
                  padding: const JournalInsets.fromLTRB(16, 0, 4, 0),
                  child: Row(
                    children: [
                      Expanded(
                        child: PageTitle(
                          grades ? 'Отметки' : 'Пропуски',
                          subtitle: grades ? null : 'Посещаемость',
                        ),
                      ),
                      settingsAction,
                      const SizedBox(width: 4),
                    ],
                  ),
                ),
              ),
              Expanded(
                child: EmptyRecords(
                  kind: kind,
                  onAdd: onAdd,
                  onDetails: onDetails,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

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
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            final compact = box.maxHeight < 450 || box.maxWidth / scale < 235;
            final hasArt = box.maxHeight >= (compact ? 420 : 450);
            final inset = box.maxWidth < 300 ? 16.0 : 24.0;
            final action = grades ? 'Добавить отметку' : 'Пропуск';
            Widget compactLabel(String text) =>
                Text(text, textAlign: TextAlign.center);
            final buttonPadding = const JournalInsets.symmetric(
              horizontal: 10,
              vertical: 6,
            );
            final add = compact
                ? FilledButton(
                    onPressed: onAdd,
                    style: FilledButton.styleFrom(
                      textStyle: context.tt.labelLarge,
                      padding: buttonPadding,
                    ),
                    child: compactLabel(action),
                  )
                : FilledButton.icon(
                    icon: const Icon(Icons.add_rounded),
                    label: Text(action),
                    onPressed: onAdd,
                  );
            final details = onDetails;
            const detailsLabel = 'Подробнее о семестре';
            return Padding(
              padding: JournalInsets.fromLTRB(
                inset,
                compact ? 12 : 28,
                inset,
                compact ? 8 : 24,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Иллюстрация и подпись первыми уступают место тексту.
                  // Только в очень коротком окне FittedBox уменьшает сам
                  // редакционный блок; кнопки остаются при полном масштабе.
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.topStart,
                      child: SizedBox(
                        width: box.maxWidth - inset * 2,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (hasArt) ...[
                              if (compact)
                                SizedBox(
                                  width: 110,
                                  height: 74,
                                  child: FittedBox(
                                    child: _RecordIllustration(kind: kind),
                                  ),
                                )
                              else
                                _RecordIllustration(kind: kind),
                              SizedBox(height: compact ? 10 : 22),
                            ],
                            if (!compact) ...[
                              Text(
                                grades
                                    ? 'Шкала от 1 до 10'
                                    : 'Запас часов не тронут',
                                style: context.tt.labelLarge?.copyWith(
                                  color: cs.primary,
                                ),
                              ),
                              const SizedBox(height: 8),
                            ],
                            Semantics(
                              header: true,
                              child: Text(
                                grades ? 'Пока нет отметок' : 'Пропусков нет',
                                style:
                                    (compact
                                            ? context.tt.headlineSmall
                                            : context.tt.displaySmall)
                                        ?.copyWith(
                                          color: cs.onSurface,
                                          height: 1.08,
                                        ),
                              ),
                            ),
                            SizedBox(height: compact ? 6 : 10),
                            Text(
                              compact
                                  ? (grades
                                        ? 'Запишите первую отметку.'
                                        : 'Здесь появятся пропуски и остаток часов.')
                                  : (grades
                                        ? 'Запишите первую отметку. Здесь появятся средний балл и динамика по предметам.'
                                        : 'Если пропустите занятие, запишите его здесь. Journal посчитает часы и остаток за семестр.'),
                              style:
                                  (compact
                                          ? context.tt.bodyMedium
                                          : context.tt.bodyLarge)
                                      ?.copyWith(color: cs.onSurfaceVariant),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 8 : 22),
                  Wrap(
                    spacing: 12,
                    runSpacing: compact ? 4 : 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      add,
                      if (details != null)
                        if (compact)
                          TextButton(
                            onPressed: details,
                            style: TextButton.styleFrom(
                              textStyle: context.tt.labelLarge,
                              padding: buttonPadding,
                            ),
                            child: compactLabel(detailsLabel),
                          )
                        else
                          TextButton.icon(
                            icon: const Icon(Icons.school_outlined),
                            label: const Text(detailsLabel),
                            onPressed: details,
                          ),
                    ],
                  ),
                ],
              ),
            );
          },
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
        shape: shape == JournalShape.pill
            ? MaterialShapeBorder(shape: MaterialShapes.pill)
            : expressiveShape(shape),
      ),
      child: icon == null
          ? null
          : Center(
              child: Icon(icon, size: iconSize, color: tone.fg),
            ),
    ),
  );
}
