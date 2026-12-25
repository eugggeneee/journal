import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../logic/grade_balance.dart';
import '../../logic/grade_calculator.dart';
import '../app/scope.dart';
import '../kit/components/overview.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart';

const gradeCalculatorActionLabel = 'Калькулятор среднего балла';

Future<void> showGradeCalculator(
  BuildContext context, {
  String? subject,
}) async {
  final store = StoreScope.of(context);
  final all = GradeBalance.of(store.grades);
  final grouped = {for (final name in store.knownSubjects()) name: <Grade>[]};
  if (subject != null) grouped.putIfAbsent(subject, () => []);
  for (final grade in store.grades) {
    grouped.putIfAbsent(grade.subject, () => []).add(grade);
  }
  final bySubject = grouped.map(
    (name, list) => MapEntry(name, GradeBalance.of(list)),
  );
  await showAdaptiveSheet<void>(
    context,
    (_) => _CalculatorSheet(
      all: all,
      bySubject: bySubject,
      initialSubject: subject ?? '',
      goals: Map.of(store.settings.goals),
    ),
  );
}

class _CalculatorSheet extends StatefulWidget {
  const _CalculatorSheet({
    required this.all,
    required this.bySubject,
    required this.initialSubject,
    required this.goals,
  });

  final String initialSubject;
  final Map<String, int> goals;

  final GradeBalance all;
  final Map<String, GradeBalance> bySubject;

  @override
  State<_CalculatorSheet> createState() => _CalculatorSheetState();
}

typedef _ScenarioDraft = ({
  String count,
  String okr,
  String target,
  String course,
  bool withCourse,
  GradeCalculationRule rule,
});

class _CalculatorSheetState extends State<_CalculatorSheet> {
  late String _subject = widget.initialSubject;
  GradeCalculationRule _rule = GradeCalculationRule.professional;
  late final _count = TextEditingController(text: '4');
  late final _okr = TextEditingController(text: '0');
  late final _target = TextEditingController(text: _initialTarget());
  final _course = TextEditingController();
  bool _withCourse = false;
  final _drafts = <String, _ScenarioDraft>{};

  GradeBalance get _recorded => widget.bySubject[_subject] ?? widget.all;
  bool get _professional => _rule == GradeCalculationRule.professional;
  bool get _okrOnly => _rule == GradeCalculationRule.finalOkr;
  static const _ruleNames = {
    GradeCalculationRule.professional: 'Текущие и ОКР',
    GradeCalculationRule.general: 'Простое среднее',
    GradeCalculationRule.finalOkr: 'Итоговая ОКР',
  };

  String _initialTarget() {
    final goal = widget.goals[_subject];
    if (goal != null) return fmtAvg(goal.toDouble());
    final balance = _recorded;
    if (balance.count == 0) return '8,00';
    final tenths = balance.numerator * 10 ~/ balance.denominator + 1;
    return fmtAvg(tenths.clamp(10, 100) / 10);
  }

  void _selectSubject(String subject) {
    if (subject == _subject) return;
    _drafts[_subject] = (
      count: _count.text,
      okr: _okr.text,
      target: _target.text,
      course: _course.text,
      withCourse: _withCourse,
      rule: _rule,
    );
    final draft = _drafts[subject];
    setState(() {
      _subject = subject;
      _rule = draft?.rule ?? GradeCalculationRule.professional;
      _count.text = draft?.count ?? '4';
      _okr.text = draft?.okr ?? '0';
      _target.text = draft?.target ?? _initialTarget();
      _course.text = draft?.course ?? '';
      _withCourse = draft?.withCourse ?? false;
    });
  }

  @override
  void dispose() {
    _target.dispose();
    _count.dispose();
    _okr.dispose();
    _course.dispose();
    super.dispose();
  }

  void _pickRule() {
    FocusScope.of(context).unfocus();
    showSelectSheet<GradeCalculationRule>(
      context,
      title: 'Как считать средний балл',
      options: [
        for (final entry in _ruleNames.entries)
          MenuOption(entry.key, entry.value, icon: Icons.functions_rounded),
      ],
      value: _rule,
      onSelected: (rule) => setState(() => _rule = rule),
    );
  }

  void _pickSubject() {
    FocusScope.of(context).unfocus();
    showSelectSheet<String>(
      context,
      title: 'Отметки для прогноза',
      options: [
        const MenuOption('', 'Все предметы', icon: Icons.menu_book_outlined),
        for (final subject in widget.bySubject.keys)
          MenuOption(subject, subject, icon: Icons.book_outlined),
      ],
      value: _subject,
      onSelected: _selectSubject,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final values = _recorded;
    final target = GradeCalculator.parseTarget(_target.text);
    final count = _okrOnly ? 0 : int.tryParse(_count.text);
    final okr = _okrOnly ? 1 : int.tryParse(_okr.text);
    final course = _professional && _withCourse
        ? int.tryParse(_course.text)
        : null;
    final limit = GradeCalculator.maxFutureCount;
    final currentAverage = GradeCalculator.recordedAverage(values, rule: _rule);

    final targetIssue = target == null
        ? 'Укажите цель от 1 до 10 (например, 8,60).'
        : null;
    final futureIssue =
        count == null || okr == null || count > limit || okr > limit
        ? 'Введите число от 0 до $limit в каждом поле будущих отметок.'
        : count + okr == 0
        ? 'Укажите хотя бы одну будущую текущую отметку или ОКР.'
        : null;
    final courseIssue =
        _professional &&
            _withCourse &&
            (course == null || course < 1 || course > 10)
        ? 'Укажите отметку за курсовую работу от 1 до 10.'
        : null;
    final result =
        targetIssue != null || futureIssue != null || courseIssue != null
        ? null
        : GradeCalculator.fromBalance(
            values,
            targetHundredths: target!,
            futureCount: count!,
            futureOkrCount: okr!,
            courseMark: course,
            rule: _rule,
          );

    Widget input({
      required String id,
      required String label,
      required String hint,
      required IconData icon,
      required TextEditingController controller,
      bool decimal = false,
      int digits = 3,
      bool last = false,
      String? error,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ExcludeSemantics(child: Text(label, style: tt.labelLarge)),
        const SizedBox(height: 4),
        Semantics(
          label: label,
          child: TextField(
            key: ValueKey(id),
            controller: controller,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            inputFormatters: decimal
                ? [
                    TextInputFormatter.withFunction(
                      (before, after) =>
                          RegExp(r'^\d{0,2}([,.]\d{0,2})?$')
                              .hasMatch(after.text)
                          ? after
                          : before,
                    ),
                  ]
                : [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(digits),
                  ],
            onChanged: (_) => setState(() {}),
            textInputAction: last ? TextInputAction.done : TextInputAction.next,
            decoration: InputDecoration(
              hintText: hint,
              prefixIcon: Icon(icon),
              // Не ограничиваем ошибку одной строкой при крупном шрифте.
              error: error == null
                  ? null
                  : Text(error, style: tt.bodySmall?.copyWith(color: cs.error)),
            ),
          ),
        ),
      ],
    );
    final currentField = input(
      id: 'grade-calculator-count',
      label: 'Будущие текущие',
      hint: '4',
      icon: Icons.format_list_numbered_rounded,
      controller: _count,
    );
    final okrField = input(
      id: 'grade-calculator-okr-count',
      label: 'Будущие ОКР',
      hint: '0',
      icon: Icons.assignment_outlined,
      controller: _okr,
      last: !_professional || !_withCourse,
    );

    Widget selector(
      String label,
      VoidCallback onPressed, {
      required Key key,
      required String semantic,
    }) => FilledButton.tonal(
      key: key,
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        minimumSize: const Size(48, 48),
        padding: const JournalInsets.symmetric(horizontal: 14, vertical: 8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(child: Text(label, semanticsLabel: semantic)),
          const SizedBox(width: 4),
          const Icon(Icons.expand_more_rounded, size: 20),
        ],
      ),
    );

    return SheetScaffold(
      title: gradeCalculatorActionLabel,
      subtitle: 'Прогноз по 10-балльной шкале',
      leading: const CookieIcon(icon: Icons.calculate_outlined, size: 52),
      scrollHeader: true,
      children: [
        Text(
          _okrOnly
              ? 'Прогноз по одной итоговой ОКР'
              : currentAverage == null
              ? 'Пока нет отметок'
              : 'Сейчас ${fmtApproxAvg(currentAverage)} · ${gradesText(values.count)}',
          style: tt.titleMedium?.copyWith(color: cs.onSurface),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            if (widget.bySubject.isNotEmpty)
              selector(
                _subject.isEmpty ? 'Все предметы' : _subject,
                _pickSubject,
                key: const ValueKey('grade-calculator-subject'),
                semantic:
                    'Предмет: ${_subject.isEmpty ? "все предметы" : _subject}',
              ),
            selector(
              _ruleNames[_rule]!,
              _pickRule,
              key: const ValueKey('grade-calculator-rule'),
              semantic: 'Правило расчёта: ${_ruleNames[_rule]}',
            ),
          ],
        ),
        if (_subject.isEmpty && widget.bySubject.isNotEmpty) ...[
          const SizedBox(height: 8),
          Text(
            'Общий сценарий. Для прогноза по предмету выберите его в списке.',
            style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: 16),
        input(
          id: 'grade-calculator-target',
          label: 'Цель',
          hint: '8,00',
          icon: Icons.flag_outlined,
          controller: _target,
          decimal: true,
          error: targetIssue,
          last: _okrOnly,
        ),
        if (!_okrOnly) const SizedBox(height: 12),
        if (!_okrOnly)
          LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              return box.maxWidth / scale < 280
                  ? Column(
                      children: [
                        currentField,
                        const SizedBox(height: 12),
                        okrField,
                      ],
                    )
                  : Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(child: currentField),
                        const SizedBox(width: 12),
                        Expanded(child: okrField),
                      ],
                    );
            },
          ),
        if (!_okrOnly && futureIssue != null) ...[
          const SizedBox(height: 4),
          Semantics(
            liveRegion: true,
            child: Text(
              futureIssue,
              style: tt.bodySmall?.copyWith(color: cs.error),
            ),
          ),
        ],
        if (_professional) ...[
          CheckboxListTile(
            key: const ValueKey('grade-calculator-course-toggle'),
            contentPadding: const JournalInsets.all(0),
            controlAffinity: ListTileControlAffinity.leading,
            title: Text('Учесть курсовую работу', style: tt.bodyMedium),
            value: _withCourse,
            onChanged: (v) => setState(() => _withCourse = v == true),
          ),
          if (_withCourse) ...[
            input(
              id: 'grade-calculator-course',
              label: 'Отметка за курсовую работу',
              hint: '1–10',
              icon: Icons.school_outlined,
              controller: _course,
              digits: 2,
              error: courseIssue,
              last: true,
            ),
            const SizedBox(height: 4),
            Text(
              'Добавляйте известную или ожидаемую отметку только один раз: её не должно быть среди внесённых текущих или ОКР.',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ],
        ],
        if (result != null) ...[
          const SizedBox(height: 16),
          _Forecast(
            result: result,
            count: count! + okr!,
            target: target!,
            mixed: okr > 0,
            rule: _rule,
          ),
        ],
        const SizedBox(height: 12),
        Text(switch (_rule) {
          GradeCalculationRule.professional => 'Среднее текущих считается одной отметкой. Каждая ОКР и предусмотренная курсовая работа учитываются отдельно.',
          GradeCalculationRule.general => 'Все отметки равновесны. Для аттестации нужны не менее трёх отметок и все обязательные работы.',
          GradeCalculationRule.finalOkr => 'Если по учебному плану итог определяет одна ОКР, нужна отметка именно за неё. Предыдущие отметки здесь не учитываются.',
        }, style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        const SizedBox(height: 4),
        Text(
          'Это прогноз, не итоговая отметка. Правило зависит от учебного плана и формы аттестации. Расчёт не меняет журнал.',
          style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => Navigator.pop(context),
          style: OutlinedButton.styleFrom(minimumSize: const Size(48, 48)),
          child: const Text('Готово'),
        ),
      ],
    );
  }
}

class _Forecast extends StatelessWidget {
  const _Forecast({
    required this.result,
    required this.count,
    required this.target,
    required this.mixed,
    required this.rule,
  });
  final GradeCalculator result;
  final int count;
  final int target;
  final bool mixed;
  final GradeCalculationRule rule;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final options = result.plans;
    final bestCount = result.minimumTens;
    final goal = fmtAvg(target / 100);
    final maximum = fmtAvg(result.maximumAverage);
    if (options.isEmpty) {
      return SegmentCard(
        key: const ValueKey('grade-calculator-unreachable'),
        index: 0,
        count: 1,
        appear: false,
        color: cs.surfaceContainerHigh,
        child: Padding(
          padding: const JournalInsets.all(JournalLayout.inset),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  ExcludeSemantics(
                    child: CookieIcon(
                      icon: Icons.flag_outlined,
                      size: 40,
                      bg: cs.tertiaryContainer,
                      fg: cs.onTertiaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'За $count ${plural(count, 'отметку', 'отметки', 'отметок')} цель $goal недостижима',
                      style: tt.titleMedium?.copyWith(color: cs.onSurface),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                maximum == goal
                    ? '≈ $maximum получится после округления. Точное значение ниже цели.'
                    : 'Максимальный средний балл: ≈ $maximum.',
                style: tt.bodyMedium?.copyWith(color: cs.onSurface),
              ),
              if (!mixed && rule != GradeCalculationRule.finalOkr) ...[
                const SizedBox(height: 4),
                Text(
                  bestCount == null
                      ? 'Новые текущие десятки не позволят достичь этой цели.'
                      : 'Минимум для цели: ${gradesText(bestCount)} по 10.',
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            rule == GradeCalculationRule.finalOkr
                ? 'Для цели $goal нужна ОКР не ниже ${(target + 99) ~/ 100}'
                : options.length == 1
                ? 'Вариант для цели $goal'
                : 'Варианты для цели $goal',
            style: tt.titleMedium?.copyWith(
              color: cs.onSurface,
              fontWeight: JournalType.heading,
            ),
          ),
        ),
        const SizedBox(height: 10),
        for (var i = 0; i < options.length; i++) ...[
          if (i > 0) const SizedBox(height: JournalLayout.groupGap),
          _PlanRow(index: i, last: i == options.length - 1, plan: options[i]),
        ],
      ],
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.index, required this.last, required this.plan});
  final int index;
  final bool last;
  final GradePlan plan;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;

    Widget line(
      String label,
      List<({int grade, int count})> groups, {
      required bool okr,
    }) {
      final smallCount = groups.fold<int>(0, (n, g) => n + g.count) <= 5;
      final entries = [
        for (final group in groups)
          if (smallCount)
            for (var i = 0; i < group.count; i++) (grade: group.grade, count: 1)
          else
            group,
      ];
      return Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Padding(
            padding: const JournalInsets.only(right: 2),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                ExcludeSemantics(
                  child: Icon(
                    okr ? Icons.assignment_outlined : Icons.short_text_rounded,
                    size: 16,
                    color: okr ? cs.tertiary : cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(width: 4),
                Flexible(
                  child: Text(
                    label,
                    style: tt.labelMedium?.copyWith(
                      color: okr ? cs.tertiary : cs.onSurfaceVariant,
                      fontWeight: JournalType.emphasis,
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (final mark in entries)
            Builder(
              builder: (context) {
                final tone = gradeTone(context, mark.grade);
                final a = tone.bg.computeLuminance() + .05;
                final b = tone.fg.computeLuminance() + .05;
                final ink = (a > b ? a / b : b / a) >= 4.5
                    ? tone.fg
                    : onColorFor(tone.bg);
                return DecoratedBox(
                  decoration: BoxDecoration(
                    color: tone.bg,
                    borderRadius: BorderRadius.circular(
                      okr ? JournalLayout.shapeXs : JournalLayout.shapeXl,
                    ),
                  ),
                  child: Padding(
                    padding: const JournalInsets.symmetric(
                      horizontal: 10,
                      vertical: 3,
                    ),
                    child: Text(
                      mark.count == 1
                          ? '${mark.grade}'
                          : '${mark.grade} × ${mark.count}',
                      style: tt.labelLarge?.copyWith(
                        color: ink,
                        fontWeight: JournalType.heading,
                      ),
                    ),
                  ),
                );
              },
            ),
        ],
      );
    }

    return DecoratedBox(
      key: ValueKey('grade-calculator-plan-$index'),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(
            index == 0 ? JournalLayout.cardRadius : JournalLayout.joinedRadius,
          ),
          bottom: Radius.circular(
            last ? JournalLayout.cardRadius : JournalLayout.joinedRadius,
          ),
        ),
      ),
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 16, vertical: 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ExcludeSemantics(
                      child: CookieIcon(
                        size: 28,
                        icon: Icons.route_outlined,
                        bg: cs.primaryContainer,
                        fg: cs.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: Text(
                        'Вариант ${index + 1}',
                        style: tt.titleSmall?.copyWith(
                          color: cs.onSurface,
                          fontWeight: JournalType.heading,
                        ),
                      ),
                    ),
                  ],
                ),
                ValuePill(
                  tone: primaryTone(cs),
                  child: Text(
                    fmtApproxAvg(plan.average),
                    semanticsLabel:
                        'Прогноз среднего балла: примерно ${fmtAvg(plan.average)}',
                    style: tt.titleMedium?.copyWith(
                      color: cs.onPrimaryContainer,
                      fontWeight: JournalType.heading,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (plan.groups.isNotEmpty)
              line('Текущие', plan.groups, okr: false),
            if (plan.groups.isNotEmpty && plan.okrGroups.isNotEmpty)
              const SizedBox(height: 6),
            if (plan.okrGroups.isNotEmpty)
              line('ОКР', plan.okrGroups, okr: true),
          ],
        ),
      ),
    );
  }
}
