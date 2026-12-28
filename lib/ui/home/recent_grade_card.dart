import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';

/// The grade and its subject form one destination. Both parts share the
/// existing SegmentCard contact shape, ink response, and touch target; the
/// narrow seam belongs to the page, not another painted parent card.
class HomeRecentGradeCard extends StatelessWidget {
  const HomeRecentGradeCard({
    super.key,
    required this.grade,
    required this.index,
    required this.count,
    required this.onTap,
  });

  final Grade grade;
  final int index, count;
  final VoidCallback onTap;

  static const _seamRadius = Radius.circular(JournalLayout.joinedRadius);

  @override
  Widget build(BuildContext context) {
    final tone = gradeTone(context, grade.value);
    final spoken = [
      'Отметка ${grade.value}',
      grade.subject,
      if (grade.kind.isNotEmpty) grade.kind,
      longDate(grade.date),
    ].join(', ');

    return MergeSemantics(
      child: SegmentCard(
        index: index,
        count: count,
        color: const Color(0x00000000),
        onTap: onTap,
        child: Semantics(
          label: spoken,
          excludeSemantics: true,
          child: LayoutBuilder(
            builder: (context, box) {
              final scaler = MediaQuery.textScalerOf(context);
              // Keep both digits legible at large text sizes, without
              // consuming the width needed by the complete subject/date.
              final gradeWidth = math.min(
                box.maxWidth * .32,
                (scaler.scale(22) * 1.5 + 8).clamp(64.0, 80.0).toDouble(),
              );
              final effectiveTextWidth =
                  (box.maxWidth - gradeWidth - JournalLayout.groupGap - 52) /
                  (scaler.scale(16) / 16);
              final stackDate = effectiveTextWidth < 168;
              // A long word should not be cut into a dozen fragments simply
              // because a 200% text setting shares a narrow horizontal row.
              // The same joined two-color surface becomes vertical only when
              // the right-hand reading column can no longer remain useful.
              if (effectiveTextWidth < 112) {
                return _stacked(context, tone);
              }
              return Stack(
                fit: StackFit.passthrough,
                children: [
                  Padding(
                    padding: JournalInsets.only(
                      left: Directionality.of(context) == TextDirection.ltr
                          ? gradeWidth + JournalLayout.groupGap
                          : 0,
                      right: Directionality.of(context) == TextDirection.rtl
                          ? gradeWidth + JournalLayout.groupGap
                          : 0,
                    ),
                    child: Ink(
                      key: ValueKey('home-recent-detail-${grade.id}'),
                      decoration: BoxDecoration(
                        color: journalGroupRow(context.cs),
                        borderRadius: const BorderRadiusDirectional.only(
                          topStart: _seamRadius,
                          bottomStart: _seamRadius,
                        ),
                      ),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 60),
                        child: Padding(
                          padding: const JournalInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
                          child: Row(
                            children: [
                              Expanded(
                                child: _labels(context, stackDate: stackDate),
                              ),
                              const SizedBox(width: 8),
                              Icon(
                                Icons.chevron_right_rounded,
                                size: 20,
                                color: context.cs.onSurfaceVariant,
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  // A positioned start block fills EXACTLY the label's
                  // measured height, even for long text / accessibility.
                  // No intrinsic pass or fixed-height overflow can occur.
                  PositionedDirectional(
                    start: 0,
                    top: 0,
                    bottom: 0,
                    width: gradeWidth,
                    child: Ink(
                      key: ValueKey('home-recent-color-${grade.id}'),
                      decoration: BoxDecoration(
                        color: tone.bg,
                        borderRadius: const BorderRadiusDirectional.only(
                          topEnd: _seamRadius,
                          bottomEnd: _seamRadius,
                        ),
                      ),
                      child: _number(tone),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _labels(BuildContext context, {required bool stackDate}) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        grade.subject,
        style: context.tt.titleMedium?.copyWith(
          fontWeight: JournalType.emphasis,
          height: 1.2,
        ),
      ),
      const SizedBox(height: 2),
      _GradeDetails(grade: grade, stackDate: stackDate),
    ],
  );

  Widget _number(Tone tone) => Padding(
    padding: const JournalInsets.symmetric(horizontal: 6),
    child: Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '${grade.value}',
          style: TextStyle(
            fontFamily: 'RobotoFlex',
            fontSize: 22,
            fontWeight: JournalType.heading,
            color: tone.fg,
            height: 1,
          ),
        ),
      ),
    ),
  );

  Widget _stacked(BuildContext context, Tone tone) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    mainAxisSize: MainAxisSize.min,
    children: [
      Ink(
        key: ValueKey('home-recent-color-${grade.id}'),
        decoration: BoxDecoration(
          color: tone.bg,
          borderRadius: const BorderRadius.vertical(bottom: _seamRadius),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Row(
            children: [
              const SizedBox(width: 32),
              Expanded(child: _number(tone)),
              Padding(
                padding: const JournalInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: tone.fg,
                ),
              ),
            ],
          ),
        ),
      ),
      const SizedBox(height: JournalLayout.groupGap),
      Ink(
        key: ValueKey('home-recent-detail-${grade.id}'),
        decoration: BoxDecoration(
          color: journalGroupRow(context.cs),
          borderRadius: const BorderRadius.vertical(top: _seamRadius),
        ),
        child: Padding(
          padding: const JournalInsets.symmetric(horizontal: 12, vertical: 10),
          child: _labels(context, stackDate: true),
        ),
      ),
    ],
  );
}

class _GradeDetails extends StatelessWidget {
  const _GradeDetails({required this.grade, required this.stackDate});

  final Grade grade;
  final bool stackDate;

  @override
  Widget build(BuildContext context) {
    final body = context.tt.bodyMedium?.copyWith(
      color: context.cs.onSurfaceVariant,
      height: 1.25,
    );
    if (grade.kind.isEmpty) return Text(longDate(grade.date), style: body);

    final date = Text(
      shortDate(grade.date),
      style: context.tt.labelMedium?.copyWith(
        color: context.cs.onSurfaceVariant,
      ),
    );
    final kind = Text(grade.kind, style: body);
    if (stackDate) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [kind, const SizedBox(height: 2), date],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(child: kind),
        const SizedBox(width: 8),
        date,
      ],
    );
  }
}
