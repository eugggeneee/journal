import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/forecast.dart';
import '../../logic/grade_balance.dart';
import '../kit/animation/motion.dart';
import '../kit/components/expressive.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/select_sheet.dart';

/// Цель по предмету: свой целевой средний балл, полоса прогресса к нему и прогноз
/// «сколько нужно получить, чтобы дотянуть». Нажатие меняет цель.
class GoalCard extends StatelessWidget {
  const GoalCard({
    super.key,
    required this.subject,
    required this.balance,
    required this.store,
  });
  final String subject;
  final GradeBalance balance;
  final AppStore store;

  void _pick(BuildContext context) {
    final goal = store.settings.goals[subject];
    Haptics.selection();
    showSelectSheet<int>(
      context,
      title: 'Цель по предмету',
      subtitle: 'Какого среднего балла вы хотите',
      value: goal,
      options: [
        for (var g = 10; g >= 4; g--)
          MenuOption(g, 'Средний балл $g', icon: Icons.flag_rounded),
      ],
      leading: const CookieIcon(icon: Icons.flag_outlined, size: 56),
      footerAction: goal == null
          ? null
          : MenuAction(
              icon: Icons.close_rounded,
              label: 'Снять цель',
              onTap: () => store.setGoal(subject, null),
            ),
      onSelected: (v) => store.setGoal(subject, v),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final goal = store.settings.goals[subject];
    final avg = balance.average;
    final f = goal == null
        ? Forecast.none
        : Forecast.fromBalance(balance, goal);
    final accent = f.reached
        ? absenceAccent(context, excused: true)
        : cs.primary;

    return SegmentCard(
      index: 0,
      count: 2,
      onTap: () => _pick(context),
      child: Padding(
        padding: const JournalInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            LayoutBuilder(
              builder: (context, box) {
                final compact =
                    box.maxWidth / MediaQuery.textScalerOf(context).scale(1) <
                    225;
                return Row(
                  children: [
                    CookieIcon(
                      icon: Icons.flag_outlined,
                      size: compact ? 36 : 48,
                      bg: cs.primaryContainer,
                      fg: cs.onPrimaryContainer,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Цель по предмету',
                            style: tt.titleMedium?.copyWith(
                              fontWeight: JournalType.emphasis,
                              height: 1.2,
                            ),
                          ),
                          Text(
                            goal == null
                                ? 'Не задана: нажмите, чтобы выбрать'
                                : 'Средний балл $goal',
                            style: tt.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!compact)
                      ExcludeSemantics(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: cs.surfaceContainerHigh,
                            shape: BoxShape.circle,
                          ),
                          child: SizedBox.square(
                            dimension: 48,
                            child: Icon(
                              Icons.edit_outlined,
                              size: 20,
                              color: cs.onSurface,
                            ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            if (goal != null && avg != null) ...[
              const SizedBox(height: 14),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.end,
                spacing: 4,
                children: [
                  Text(
                    fmtApproxAvg(avg),
                    style: tt.headlineSmall?.copyWith(
                      fontWeight: JournalType.heading,
                    ),
                  ),
                  Text(
                    'из $goal',
                    style: tt.titleMedium?.copyWith(color: cs.onSurfaceVariant),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TweenAnimationBuilder<double>(
                tween: Tween<double>(
                  end: (avg / goal).clamp(0.0, 1.0).toDouble(),
                ),
                duration: context.motion(Motion.long),
                curve: Motion.standard,
                builder: (context, v, _) => ExpressiveProgress(
                  value: v,
                  color: accent,
                  trackColor: f.reached
                      ? context.accents.mint.bg
                      : cs.primaryContainer,
                  semanticLabel: 'Прогресс до цели',
                ),
              ),
              const SizedBox(height: 10),
              Text(
                forecastText(f, goal),
                style: tt.labelLarge?.copyWith(color: cs.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
