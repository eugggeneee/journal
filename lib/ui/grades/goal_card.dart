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
    late final reachedInk = gradeChartFill(
      context,
      10,
      background: journalGroupRow(cs),
    );
    final accent = f.reached ? reachedInk : cs.primary;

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
                    child: MotionValue(
                      target: f.reached ? 1 : 0,
                      bounds: (0, 1),
                      speed: MotionSpeed.fast,
                      builder: (context, phase, _) {
                        final rtl =
                            Directionality.of(context) == TextDirection.rtl;
                        final flagInk = phase == 0
                            ? cs.primary
                            : Color.lerp(cs.primary, reachedInk, phase)!;
                        final lean = 4 * phase * (1 - phase);
                        return Transform.rotate(
                          alignment: rtl
                              ? Alignment.bottomRight
                              : Alignment.bottomLeft,
                          angle: (rtl ? 1 : -1) * .10 * lean,
                          child: SizedBox.square(
                            dimension: 23,
                            child: Stack(
                              fit: StackFit.expand,
                              children: [
                                if (phase < 1)
                                  ClipPath(
                                    clipper: _FlagFold(
                                      phase,
                                      rtl,
                                      filled: false,
                                    ),
                                    child: Icon(
                                      Icons.flag_outlined,
                                      color: flagInk,
                                      size: 23,
                                    ),
                                  ),
                                if (phase > 0)
                                  ClipPath(
                                    clipper: _FlagFold(
                                      phase,
                                      rtl,
                                      filled: true,
                                    ),
                                    child: Icon(
                                      Icons.flag_rounded,
                                      color: flagInk,
                                      size: 23,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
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

/// Two complementary halves of the same fold, not two translucent icons.
/// The ink unfolds from the pole without smearing the label or the progress.
class _FlagFold extends CustomClipper<Path> {
  const _FlagFold(this.phase, this.rtl, {required this.filled});
  final double phase;
  final bool rtl, filled;

  @override
  Path getClip(Size size) {
    final x = size.width * (rtl ? 1 - phase : phase);
    final bow = (rtl ? -1 : 1) * size.width * .14 * 4 * phase * (1 - phase);
    final outside = filled != rtl ? 0.0 : size.width;
    return Path()
      ..moveTo(outside, 0)
      ..lineTo(x, 0)
      ..quadraticBezierTo(x + bow, size.height * .45, x, size.height)
      ..lineTo(outside, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_FlagFold old) =>
      phase != old.phase || filled != old.filled || rtl != old.rtl;
}
