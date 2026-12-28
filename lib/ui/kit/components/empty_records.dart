import 'package:material_ui/material_ui.dart';

import '../animation/scene.dart';
import '../foundation/journal_theme.dart';
import '../foundation/window_layout.dart';
import '../sheets/scroll_edges.dart';
import 'widgets.dart';
import 'overview.dart';
import 'matte_chrome.dart';

enum EmptyRecordsKind { grades, absences }

/// Пустой экран без прокрутки, кроме тесного окна с увеличенным шрифтом.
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
        bottom: usesLandscapeLayout(context),
        left: false,
        right: false,
        // У неподвижного пустого экрана нет последнего sliver, как у
        // LargePage. Зарезервируем высоту навигации и системной зоны,
        // которую уже вычислила оболочка.
        child: Padding(
          padding: JournalInsets.only(
            bottom: CoreChromeScope.bottomInsetOf(context),
          ),
          child: LayoutBuilder(
            builder: (context, box) => Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(
                    minHeight: box.maxHeight < 320
                        ? kCompactHeaderHeight
                        : pageToolbarHeight(context),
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
    final landscape = usesLandscapeLayout(context);
    return Align(
      alignment: AlignmentDirectional.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: landscape ? 720 : 520),
        child: LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            if (landscape &&
                box.maxWidth >= 520 &&
                box.maxHeight >= 178 &&
                scale <= 1.5) {
              return _EmptyRecordsLandscape(
                kind: kind,
                onAdd: onAdd,
                onDetails: onDetails,
              );
            }
            final compact = box.maxHeight < 450 || box.maxWidth / scale < 235;
            var hasArt = box.maxHeight >= (compact ? 420 : 450);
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
            final heading = grades ? 'Пока нет отметок' : 'Пропусков нет';
            final message = compact
                ? (grades
                      ? 'Запишите первую отметку.'
                      : 'Здесь появятся пропуски и остаток часов.')
                : (grades
                      ? 'Запишите первую отметку. Здесь появятся средний балл и динамика по предметам.'
                      : 'Если пропустите занятие, запишите его здесь. Journal посчитает часы и остаток за семестр.');
            final headingStyle =
                (compact ? context.tt.headlineSmall : context.tt.displaySmall)
                    ?.copyWith(color: cs.onSurface, height: 1.08);
            final messageStyle =
                (compact ? context.tt.bodyMedium : context.tt.bodyLarge)
                    ?.copyWith(color: cs.onSurfaceVariant);
            final contentWidth = box.maxWidth - inset * 2;
            final outerPadding = JournalInsets.fromLTRB(
              inset,
              compact ? 12 : 28,
              inset,
              compact ? 8 : 24,
            );
            Widget editorial({required bool art}) => Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (art) ...[
                  Align(
                    child: SizedBox(
                      height: compact
                          ? 74
                          : (box.maxHeight * .31)
                                .clamp(138.0, 218.0)
                                .toDouble(),
                      child: FittedBox(
                        fit: BoxFit.contain,
                        child: _RecordIllustration(kind: kind),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 10 : 22),
                ],
                if (!compact) ...[
                  Text(
                    grades ? 'Шкала от 1 до 10' : 'Запас часов не тронут',
                    style: context.tt.labelLarge?.copyWith(color: cs.primary),
                  ),
                  const SizedBox(height: 8),
                ],
                Semantics(
                  header: true,
                  child: Text(heading, style: headingStyle),
                ),
                SizedBox(height: compact ? 6 : 10),
                Text(message, style: messageStyle),
              ],
            );
            final actions = Wrap(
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
            );
            // В тесном окне с увеличенным шрифтом нельзя уменьшать текст
            // до нечитаемого размера ради закреплённых кнопок. Измеряем
            // реальные строки; если даже без иллюстрации места недостаточно,
            // оставляем полноразмерный текст и прокручиваем страницу.
            if (compact && scale >= 1.6) {
              Size measure(String text, TextStyle? style, double width) {
                final painter = TextPainter(
                  text: TextSpan(text: text, style: style),
                  textDirection: Directionality.of(context),
                  textScaler: MediaQuery.textScalerOf(context),
                )..layout(maxWidth: width);
                final result = painter.size;
                painter.dispose();
                return result;
              }

              final labelWidth = (contentWidth - 20).clamp(
                1.0,
                double.infinity,
              );
              final addLabel = measure(
                action,
                context.tt.labelLarge,
                labelWidth,
              );
              final detailsText = measure(
                detailsLabel,
                context.tt.labelLarge,
                labelWidth,
              );
              final addHeight = (addLabel.height + 12).clamp(
                56.0,
                double.infinity,
              );
              final detailsHeight = (detailsText.height + 12).clamp(
                48.0,
                double.infinity,
              );
              final footerHeight = details == null
                  ? addHeight
                  : addLabel.width + detailsText.width + 52 <= contentWidth
                  ? (addHeight > detailsHeight ? addHeight : detailsHeight)
                  : addHeight + 4 + detailsHeight;
              final needed =
                  measure(heading, headingStyle, contentWidth).height +
                  6 +
                  measure(message, messageStyle, contentWidth).height +
                  footerHeight +
                  28;
              if (needed > box.maxHeight) {
                return EdgeFade(
                  extent: JournalLayout.space3,
                  child: SingleChildScrollView(
                    padding: outerPadding,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        editorial(art: false),
                        const SizedBox(height: 8),
                        actions,
                      ],
                    ),
                  ),
                );
              }
              // Если полноразмерный текст помещается без иллюстрации,
              // именно иллюстрация освобождает место для него.
              if (needed + 84 > box.maxHeight) hasArt = false;
            }
            return Padding(
              padding: outerPadding,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: AlignmentDirectional.topStart,
                      child: SizedBox(
                        width: contentWidth,
                        child: editorial(art: hasArt),
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 8 : 22),
                  actions,
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EmptyRecordsLandscape extends StatelessWidget {
  const _EmptyRecordsLandscape({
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
    return Padding(
      padding: const JournalInsets.fromLTRB(20, 4, 20, 12),
      child: Row(
        key: const ValueKey('empty-records-landscape'),
        children: [
          Expanded(
            flex: 2,
            child: Padding(
              padding: const JournalInsets.symmetric(
                horizontal: 12,
                vertical: 14,
              ),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: _RecordIllustration(kind: kind),
              ),
            ),
          ),
          const SizedBox(width: 20),
          Expanded(
            flex: 3,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerStart,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          header: true,
                          child: Text(
                            grades ? 'Пока нет отметок' : 'Пропусков нет',
                            style: context.tt.headlineMedium,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          grades
                              ? 'Запишите первую отметку.'
                              : 'Здесь появится остаток часов.',
                          style: context.tt.bodyMedium,
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    FilledButton(
                      onPressed: onAdd,
                      child: Text(grades ? 'Добавить отметку' : 'Пропуск'),
                    ),
                    if (onDetails != null)
                      TextButton(
                        onPressed: onDetails,
                        child: const Text('Подробнее о семестре'),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Как на стартовых экранах, все формы стоят на общей опорной сетке:
/// крупная тема, один поясняющий спутник и лёгкие встречные акценты.
class _RecordIllustration extends StatelessWidget {
  const _RecordIllustration({required this.kind});

  final EmptyRecordsKind kind;

  @override
  Widget build(BuildContext context) {
    final grades = kind == EmptyRecordsKind.grades;
    final cs = context.cs;
    final main = primaryTone(cs);
    final companion = grades
        ? gradeTone(context, 9)
        : absenceTone(context, excused: true);
    final warm = gradeTone(context, 4);
    final soft = grades ? secondaryTone(cs) : absenceEmptyArtTone(context);
    final orbit = cs.primary.withValues(alpha: context.isDark ? .44 : .36);
    final contour = MaterialShapeBorder(
      shape: grades
          ? MaterialShapes.cookie9Sided
          : MaterialShapes.cookie12Sided,
    );
    final anchor = MaterialShapeBorder(
      shape: grades
          ? MaterialShapes.cookie7Sided
          : MaterialShapes.cookie12Sided,
    );
    final satellite = MaterialShapeBorder(
      shape: grades ? MaterialShapes.clover4Leaf : MaterialShapes.cookie6Sided,
    );
    return ExcludeSemantics(
      child: IgnorePointer(
        child: SizedBox(
          width: 326,
          height: 224,
          child: MotionScene(
            revision: kind,
            child: Stack(
              children: [
                _piece(
                  at: const Offset(152, 108),
                  diameter: 212,
                  shape: contour,
                  outline: orbit,
                ),
                _piece(
                  at: const Offset(152, 108),
                  diameter: 195,
                  shape: contour,
                  outline: orbit.withValues(alpha: .19),
                ),
                _piece(
                  at: const Offset(56, 49),
                  diameter: 50,
                  shape: MaterialShapeBorder(shape: MaterialShapes.clover4Leaf),
                  tone: warm,
                ),
                _piece(
                  at: const Offset(271, 44),
                  diameter: 42,
                  shape: MaterialShapeBorder(
                    shape: MaterialShapes.cookie4Sided,
                  ),
                  outline: orbit,
                ),
                _piece(
                  at: const Offset(51, 166),
                  diameter: 49,
                  shape: MaterialShapeBorder(
                    shape: MaterialShapes.cookie6Sided,
                  ),
                  tone: soft,
                ),
                _piece(
                  at: const Offset(152, 108),
                  diameter: 172,
                  shape: anchor,
                  tone: main,
                  icon: grades
                      ? Icons.menu_book_rounded
                      : Icons.calendar_month_rounded,
                  iconSize: 74,
                  angle: grades ? -.12 : .08,
                ),
                _piece(
                  at: const Offset(246, 153),
                  diameter: 112,
                  shape: satellite,
                  tone: Tone(cs.surface, cs.onSurface),
                  angle: grades ? .12 : -.1,
                ),
                _piece(
                  at: const Offset(246, 153),
                  diameter: 99,
                  shape: satellite,
                  tone: companion,
                  icon: grades
                      ? Icons.show_chart_rounded
                      : Icons.schedule_rounded,
                  iconSize: 45,
                  angle: grades ? .12 : -.1,
                ),
                _piece(
                  at: const Offset(301, 101),
                  diameter: 30,
                  shape: MaterialShapeBorder(shape: MaterialShapes.clover4Leaf),
                  tone: soft,
                ),
                _piece(
                  at: const Offset(109, 200),
                  diameter: 33,
                  shape: MaterialShapeBorder(
                    shape: MaterialShapes.cookie4Sided,
                  ),
                  outline: orbit,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _piece({
    required Offset at,
    required double diameter,
    required ShapeBorder shape,
    Tone? tone,
    Color? outline,
    IconData? icon,
    double? iconSize,
    double angle = 0,
  }) => Positioned(
    left: at.dx - diameter / 2,
    top: at.dy - diameter / 2,
    width: diameter,
    height: diameter,
    child: MotionPart(
      stage: diameter >= 150
          ? 0
          : diameter >= 90
          ? 1
          : 2,
      role: diameter >= 90 ? MotionRole.badge : MotionRole.ornament,
      child: Transform.rotate(
        angle: angle,
        child: Builder(
          builder: (context) => CustomPaint(
            painter: _RecordForm(
              diameter > 90 ? RecordPresence.shapeOf(context, shape) : shape,
              fill: tone?.bg,
              outline: outline,
            ),
            child: icon == null
                ? null
                : Center(
                    child: Icon(icon, size: iconSize, color: tone?.fg),
                  ),
          ),
        ),
      ),
    ),
  );
}

class _RecordForm extends CustomPainter {
  const _RecordForm(this.shape, {this.fill, this.outline});

  final ShapeBorder shape;
  final Color? fill, outline;

  @override
  void paint(Canvas canvas, Size size) {
    final path = shape.getOuterPath(Offset.zero & size);
    if (fill case final color?) {
      canvas.drawPath(path, Paint()..color = color);
    }
    if (outline case final color?) {
      canvas.drawPath(
        path,
        Paint()
          ..color = color
          ..strokeWidth = 1.6
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_RecordForm old) =>
      old.shape != shape || old.fill != fill || old.outline != outline;
}
