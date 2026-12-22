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

Future<void> showGradeCalculator(BuildContext context) async {
  final store = StoreScope.of(context);
  final all = GradeBalance.of(store.grades);
  final grouped = {for (final name in store.knownSubjects()) name: <Grade>[]};
  for (final grade in store.grades) {
    grouped.putIfAbsent(grade.subject, () => []).add(grade);
  }
  final bySubject = grouped.map(
    (name, list) => MapEntry(name, GradeBalance.of(list)),
  );
  await showAdaptiveSheet<void>(
    context,
    (_) => _CalculatorSheet(all: all, bySubject: bySubject),
  );
}

class _CalculatorSheet extends StatefulWidget {
  const _CalculatorSheet({required this.all, required this.bySubject});

  final GradeBalance all;
  final Map<String, GradeBalance> bySubject;

  @override
  State<_CalculatorSheet> createState() => _CalculatorSheetState();
}

class _CalculatorSheetState extends State<_CalculatorSheet> {
  String _subject = '';
  late final _count = TextEditingController(text: '4');
  late final _target = TextEditingController(text: _initialTarget());

  GradeBalance get _recorded => widget.bySubject[_subject] ?? widget.all;

  String _initialTarget() {
    final values = widget.all;
    if (values.count == 0) return '8,00';
    final nextTenth = (values.numerator * 10 ~/ values.denominator + 1).clamp(
      10,
      100,
    );
    return fmtAvg(nextTenth / 10);
  }

  @override
  void dispose() {
    _target.dispose();
    _count.dispose();
    super.dispose();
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
      onSelected: (subject) => setState(() => _subject = subject),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final values = _recorded;
    final target = GradeCalculator.parseTarget(_target.text);
    final count = int.tryParse(_count.text);
    final validCount =
        count != null && count >= 1 && count <= GradeCalculator.maxFutureCount;
    final result = target == null || !validCount
        ? null
        : GradeCalculator.fromBalance(
            values,
            targetHundredths: target,
            futureCount: count,
          );

    Widget input({
      required String id,
      required String label,
      required TextEditingController controller,
      required List<TextInputFormatter> formatters,
      bool decimal = false,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(label, style: tt.labelLarge),
        const SizedBox(height: 8),
        Semantics(
          label: label,
          child: TextField(
            key: ValueKey(id),
            controller: controller,
            keyboardType: TextInputType.numberWithOptions(decimal: decimal),
            inputFormatters: formatters,
            onChanged: (_) => setState(() {}),
            textInputAction: decimal
                ? TextInputAction.next
                : TextInputAction.done,
            decoration: InputDecoration(
              hintText: decimal ? '8,00' : '4',
              prefixIcon: Icon(
                decimal
                    ? Icons.flag_outlined
                    : Icons.format_list_numbered_rounded,
              ),
            ),
          ),
        ),
      ],
    );
    final targetInput = input(
      id: 'grade-calculator-target',
      label: 'Цель',
      controller: _target,
      decimal: true,
      formatters: [
        TextInputFormatter.withFunction(
          (before, after) =>
              RegExp(r'^\d{0,2}([,.]\d{0,2})?$').hasMatch(after.text)
              ? after
              : before,
        ),
      ],
    );
    final countInput = input(
      id: 'grade-calculator-count',
      label: 'Будущих отметок',
      controller: _count,
      formatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(3),
      ],
    );

    return SheetScaffold(
      title: gradeCalculatorActionLabel,
      subtitle: 'Прогноз по 10-балльной шкале',
      leading: const CookieIcon(icon: Icons.calculate_outlined, size: 52),
      scrollHeader: true,
      children: [
        Text(
          values.count == 0
              ? 'Пока нет отметок'
              : 'Сейчас ${fmtApproxAvg(values.average!)} · ${gradesText(values.count)}',
          style: tt.titleMedium?.copyWith(color: cs.onSurface),
        ),
        if (widget.bySubject.isNotEmpty) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
              onPressed: _pickSubject,
              style: FilledButton.styleFrom(
                minimumSize: const Size(48, 48),
                padding: const JournalInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(_subject.isEmpty ? 'Все предметы' : _subject),
                  ),
                  const SizedBox(width: 8),
                  const Icon(Icons.expand_more_rounded, size: 20),
                ],
              ),
            ),
          ),
        ],
        const SizedBox(height: 20),
        LayoutBuilder(
          builder: (context, box) {
            final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
            return box.maxWidth / scale < 280
                ? Column(
                    children: [
                      targetInput,
                      const SizedBox(height: 12),
                      countInput,
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: targetInput),
                      const SizedBox(width: 12),
                      Expanded(child: countInput),
                    ],
                  );
          },
        ),
        const SizedBox(height: 20),
        if (result == null)
          Text(
            target == null
                ? 'Укажите цель от 1 до 10 (например, 8,60).'
                : 'Укажите от 1 до ${GradeCalculator.maxFutureCount} будущих отметок.',
            style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          )
        else
          _Forecast(result: result, count: count!, target: target!),
        const SizedBox(height: 16),
        Text(
          'Среднее текущих отметок и каждая ОКР имеют одинаковый вес. Будущие отметки в прогнозе — текущие. Расчёт не меняет журнал.',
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
  });
  final GradeCalculator result;
  final int count;
  final int target;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final options = result.plans;
    final bestCount = result.minimumTens;
    final goal = fmtAvg(target / 100);
    final maximum = fmtAvg(result.maximumAverage);
    return HeroCard(
      tone: options.isEmpty ? tertiaryTone(cs) : primaryTone(cs),
      expressive: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (options.isEmpty) ...[
            Text(
              'За $count ${plural(count, 'отметку', 'отметки', 'отметок')} цель $goal недостижима',
              style: tt.titleMedium?.copyWith(color: cs.onTertiaryContainer),
            ),
            const SizedBox(height: 8),
            Text(
              maximum == goal
                  ? '≈ $maximum получится после округления. Точное значение ниже цели.'
                  : 'Максимальный средний балл: ≈ $maximum.',
              style: tt.bodyMedium?.copyWith(color: cs.onTertiaryContainer),
            ),
            const SizedBox(height: 4),
            Text(
              bestCount == null
                  ? 'Новые текущие десятки не позволят достичь этой цели.'
                  : 'Минимум для цели: ${gradesText(bestCount)} по 10.',
              style: tt.bodyMedium?.copyWith(color: cs.onTertiaryContainer),
            ),
          ] else ...[
            Text(
              options.length == 1
                  ? 'Вариант для цели $goal'
                  : 'Варианты для цели $goal',
              style: tt.titleMedium?.copyWith(color: cs.onPrimaryContainer),
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < options.length; i++) ...[
              if (i > 0) const SizedBox(height: 6),
              _PlanRow(index: i, plan: options[i]),
            ],
          ],
        ],
      ),
    );
  }
}

class _PlanRow extends StatelessWidget {
  const _PlanRow({required this.index, required this.plan});
  final int index;
  final GradePlan plan;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final smallCount = plan.groups.fold<int>(0, (n, g) => n + g.count) <= 5;
    final entries = [
      for (final group in plan.groups)
        if (smallCount)
          for (var i = 0; i < group.count; i++) (grade: group.grade, count: 1)
        else
          group,
    ];
    return DecoratedBox(
      key: ValueKey('grade-calculator-plan-$index'),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        borderRadius: BorderRadius.circular(JournalLayout.shapeM),
      ),
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 12, vertical: 8),
        child: Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (final mark in entries)
                  ValuePill(
                    tone: gradeTone(context, mark.grade),
                    child: Text(
                      mark.count == 1
                          ? '${mark.grade}'
                          : '${mark.grade} × ${mark.count}',
                      style: tt.labelLarge?.copyWith(
                        color: gradeTone(context, mark.grade).fg,
                      ),
                    ),
                  ),
              ],
            ),
            Text(
              fmtApproxAvg(plan.average),
              semanticsLabel: 'Средний балл примерно ${fmtAvg(plan.average)}',
              style: tt.titleMedium?.copyWith(color: cs.onSurface),
            ),
          ],
        ),
      ),
    );
  }
}
