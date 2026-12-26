import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/forecast.dart';
import '../../logic/grade_balance.dart';
import '../kit/components/expressive.dart';
import '../kit/animation/physical_motion.dart';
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
        ? gradeChartFill(context, 10, background: journalGroupRow(cs))
        : cs.primary;

    // JournalGroupRow уже рисует и обрезает карточку. Внутри нужен лишь
    // доступный InkWell: отдельные плиты под флагом и карандашом не нужны.
    return Semantics(
      button: true,
      child: InkWell(
        key: const ValueKey('subject-goal-card'),
        onTap: () => _pick(context),
        child: Padding(
          padding: const JournalInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  ExcludeSemantics(
                    child: MotionValue.sampled(
                      target: f.reached ? 1 : 0,
                      speed: MotionSpeed.fast,
                      builder: (_, _, velocity, flag) => Transform.rotate(
                        // Наклон флага вокруг основания, без движения строки.
                        alignment: AlignmentDirectional.bottomStart.resolve(
                          Directionality.of(context),
                        ),
                        angle:
                            (Directionality.of(context) == TextDirection.ltr
                                ? -1
                                : 1) *
                            .095 *
                            velocity /
                            (4 + velocity.abs()),
                        child: flag,
                      ),
                      child: Icon(
                        f.reached ? Icons.flag_rounded : Icons.flag_outlined,
                        color: accent,
                        size: 23,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Цель по предмету',
                      style: tt.titleMedium?.copyWith(
                        fontWeight: JournalType.heading,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ExcludeSemantics(
                    child: Icon(
                      Icons.edit_outlined,
                      color: cs.onSurfaceVariant,
                      size: 20,
                    ),
                  ),
                ],
              ),
              if (goal == null) ...[
                const SizedBox(height: 6),
                Text(
                  'Выберите средний балл',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ] else if (avg != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      fmtApproxAvg(avg),
                      style: tt.headlineLarge?.copyWith(
                        fontWeight: JournalType.heading,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'цель $goal',
                      style: tt.labelLarge?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                // ExpressiveProgress уже интерполирует значение и уважает Reduced Motion.
                ExpressiveProgress(
                  value: (avg / goal).clamp(0.0, 1.0).toDouble(),
                  color: accent,
                  trackColor: Color.alphaBlend(
                    accent.withValues(alpha: .18),
                    journalGroupRow(cs),
                  ),
                  height: 18,
                  semanticLabel: 'Прогресс до цели',
                ),
                const SizedBox(height: 10),
                Text(
                  forecastText(f, goal),
                  style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ] else ...[
                const SizedBox(height: 6),
                Text(
                  'Средний балл $goal',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
