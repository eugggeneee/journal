part of 'settings_pages.dart';

class AbsenceSettingsPage extends StatelessWidget {
  const AbsenceSettingsPage({super.key});

  /// Экран выбора и подтверждение работают с одной календарной границей,
  /// даже если дата на устройстве меняется, пока открыт диалог.
  static Future<void> reviewSemesterEnd(
    BuildContext context,
    DateTime t,
  ) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final originalSettings = store.settings;
    final sem = store.semesterOn(t);
    final grades = store.semesterResetCandidates(t)
      ..sort((a, b) {
        final subject = a.subject.compareTo(b.subject);
        if (subject != 0) return subject;
        final day = b.date.compareTo(a.date);
        return day != 0 ? day : compareGradeIds(b.id, a.id);
      });
    final selected = grades.isEmpty
        ? <Grade>{}
        : await Navigator.of(context).push<Set<Grade>>(
            MaterialPageRoute(
              builder: (_) => SemesterGradePicker(grades: grades),
            ),
          );
    if (selected == null || !context.mounted) return;
    final ok = await confirmDialog(
      context,
      icon: Icons.flag_outlined,
      title: 'Завершить 1-й семестр?',
      message:
          'С ${fullDate(t)} начнётся 2-й семестр: счётчик в $kSemesterLimit часов начнётся заново и закончится '
          '1 августа ${sem.year + 1}. Пропуски 1-го семестра останутся в журнале.\n\n'
          '${selected.isEmpty ? 'Все отметки сохранятся.' : 'Будут удалены только выбранные отметки: ${selected.length}. Остальные сохранятся.'}',
      confirmLabel: selected.isEmpty ? 'Завершить' : 'Завершить и удалить',
      destructive: selected.isNotEmpty,
    );
    if (!ok || !context.mounted || !identical(store.settings, originalSettings))
      return;
    final undo = store.finishFirstSemester(t, reset: selected);
    if (undo == null) return;
    if (!await store.flushData()) {
      undo();
      if (context.mounted) {
        showProblem(
          messenger,
          'Не удалось сохранить переход. Семестр и отметки оставлены без изменений.',
        );
      }
      return;
    }
    if (!context.mounted) return;
    Haptics.medium();
    showUndo(messenger, 'Начался 2-й семестр', undo);
  }

  Future<void> _reopen(BuildContext context) async {
    final store = StoreScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final sem = store.semesterOn();
    final split = semesterSplit(sem.year, store.settings.semesterSplits);
    final ok = await confirmDialog(
      context,
      title: 'Вернуть 1-й семестр?',
      message: 'Завершение 1-го семестра отменится, а пропуски 2-го семестра снова будут считаться в 1-м. Удалённые отметки не восстановятся.',
      confirmLabel: 'Вернуть',
      destructive: true,
    );
    if (!ok || !context.mounted || split == null) return;
    store.reopenFirstSemester(sem.year);
    Haptics.medium();
    showUndo(
      messenger,
      '1-й семестр возвращён',
      () => store.endFirstSemester(split),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final now = journalNow();
    final sem = store.semesterOn(now);
    final hours = semesterUnexcusedHours(store.absences, sem);
    final month = monthUnexcusedHours(store.absences, now);
    final canEnd = canEndSemester(now, store.settings.semesterSplits);
    final second = sem.number == 2;
    final tone = Tone(cs.primaryContainer, cs.onPrimaryContainer);

    final String period;
    if (sem.upcoming) {
      period = 'Каникулы. ${sem.title} начнётся ${fullDate(sem.start)}.';
    } else if (second) {
      period =
          'Идёт с ${fullDate(sem.start)} и закончится ${fullDate(sem.end)}.';
    } else {
      period =
          'Идёт с ${fullDate(sem.start)}. Закончится, когда вы нажмёте кнопку ниже.';
    }

    return SettingsScaffold(
      title: 'Пропуски',
      children: [
        SettingsGroup.controls(
          'Быстрый пропуск',
          children: [const HoursSelector()],
        ),
        SettingsGroup.controls(
          'Семестр',
          children: [
            Appear(
              index: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: tone.bg,
                  borderRadius: SettingsHeroArtwork.radius,
                ),
                child: SettingsHeroArtwork(
                  color: cs.primary,
                  child: Padding(
                    padding: const JournalInsets.all(20),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        LayoutBuilder(
                          builder: (context, box) {
                            final title = Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  sem.title,
                                  style: context.tt.titleLarge?.copyWith(
                                    color: tone.fg,
                                    fontWeight: JournalType.heading,
                                  ),
                                ),
                                Text(
                                  'Учебный год ${sem.years}',
                                  style: context.tt.bodyMedium?.copyWith(
                                    color: tone.fg,
                                  ),
                                ),
                              ],
                            );
                            final hoursLabel = Text(
                              '$hours / $kSemesterLimit ч',
                              style: context.tt.titleMedium?.copyWith(
                                color: tone.fg,
                                fontWeight: JournalType.heading,
                              ),
                            );
                            if (box.maxWidth /
                                    (MediaQuery.textScalerOf(context)
                                            .scale(16) /
                                        16) <
                                225) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  title,
                                  const SizedBox(height: 8),
                                  hoursLabel,
                                ],
                              );
                            }
                            return Row(
                              children: [
                                Expanded(child: title),
                                const SizedBox(width: 8),
                                hoursLabel,
                              ],
                            );
                          },
                        ),
                        const SizedBox(height: 14),
                        TweenAnimationBuilder<double>(
                          tween: Tween<double>(end: hours / kSemesterLimit),
                          duration: context.motion(Motion.long),
                          curve: Motion.standard,
                          builder: (context, v, _) => ExpressiveProgress(
                            value: v,
                            color: hours >= kSemesterLimit
                                ? absenceAccent(context, excused: false)
                                : cs.primary,
                            trackColor: cs.surface,
                            semanticLabel: 'Пропуски за семестр',
                          ),
                        ),
                        const SizedBox(height: 12),
                        Text(
                          period,
                          style: context.tt.bodyMedium?.copyWith(
                            color: tone.fg,
                            height: 1.35,
                          ),
                        ),
                        Smooth(
                          child: canEnd
                              ? Padding(
                                  key: const ValueKey('end'),
                                  padding: const JournalInsets.only(top: 16),
                                  child: FilledButton.icon(
                                    icon: const Icon(Icons.flag_rounded),
                                    label: const Text('Завершить 1-й семестр'),
                                    onPressed: () =>
                                        reviewSemesterEnd(context, today()),
                                  ),
                                )
                              : second
                              ? Padding(
                                  key: const ValueKey('reopen'),
                                  padding: const JournalInsets.only(top: 16),
                                  child: OutlinedButton.icon(
                                    icon: const Icon(Icons.undo_rounded),
                                    label: const Text('Вернуть 1-й семестр'),
                                    onPressed: () => _reopen(context),
                                  ),
                                )
                              : const SizedBox.shrink(key: ValueKey('none')),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        SettingsGroup(
          'Лимиты',
          children: [
            SegmentCard(
              index: 0,
              count: 2,
              child: SettingsTile(
                icon: Icons.calendar_month_rounded,
                title: 'В месяц: $kMonthLimit ч',
                subtitle:
                    'Сейчас $month ч без уважительной. Счётчик обнуляется с 1-го числа каждого месяца',
              ),
            ),
            SegmentCard(
              index: 1,
              count: 2,
              child: SettingsTile(
                icon: Icons.school_rounded,
                title: 'В семестр: $kSemesterLimit ч',
                subtitle:
                    'Предупреждение с $kSemesterWarnFrom ч без уважительной причины',
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Выбор только формирует набор. Запись в журнал происходит после отдельного
/// подтверждения на предыдущем экране.
class SemesterGradePicker extends StatefulWidget {
  const SemesterGradePicker({super.key, required this.grades});

  final List<Grade> grades;

  @override
  State<SemesterGradePicker> createState() => _SemesterGradePickerState();
}

class _SemesterGradePickerState extends State<SemesterGradePicker> {
  final _selected = <Grade>{};
  late RecordRows<Grade> _rows = _rowsFor(widget.grades);

  static RecordRows<Grade> _rowsFor(List<Grade> grades) =>
      RecordRows(grades, (grade) => 'semester-grade-${grade.id}');

  @override
  void didUpdateWidget(covariant SemesterGradePicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.grades, widget.grades)) {
      _rows = _rowsFor(widget.grades);
      final current = widget.grades.toSet();
      _selected.removeWhere((grade) => !current.contains(grade));
    }
  }

  @override
  Widget build(BuildContext context) {
    final all = _selected.length == widget.grades.length;
    return Scaffold(
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            const SubHeader('Отметки семестра'),
            Inset(
              children: [
                SettingsGroup(
                  'Какие отметки удалить?',
                  children: [
                    const JournalGroupContent(
                      child: Padding(
                        padding: JournalInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                        child: Text(
                          'Выберите только те отметки, которые больше не нужны. Без выбора все останутся в журнале.',
                        ),
                      ),
                    ),
                    CheckboxListTile(
                      tristate: true,
                      value: all ? true : (_selected.isEmpty ? false : null),
                      title: const Text('Выбрать все'),
                      subtitle: Text(
                        'Выбрано: ${_selected.length} из ${widget.grades.length}',
                      ),
                      onChanged: (_) => setState(() {
                        if (all) {
                          _selected.clear();
                        } else {
                          _selected.addAll(widget.grades);
                        }
                      }),
                    ),
                  ],
                ),
              ],
            ),
            RecordSliver<Grade>(
              rows: _rows,
              itemBuilder: (context, index, grade, key) {
                final tone = gradeTone(context, grade.value);
                return SegmentCard(
                  key: key,
                  index: index,
                  count: _rows.entries.length,
                  appear: false,
                  child: CheckboxListTile(
                    value: _selected.contains(grade),
                    selected: _selected.contains(grade),
                    secondary: CircleAvatar(
                      backgroundColor: tone.bg,
                      foregroundColor: tone.fg,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text('${grade.value}'),
                      ),
                    ),
                    title: Text(
                      grade.subject.isEmpty ? 'Без предмета' : grade.subject,
                    ),
                    subtitle: Text(
                      [
                        fullDate(grade.date),
                        if (grade.kind.isNotEmpty) grade.kind,
                        if (grade.note.isNotEmpty) grade.note,
                      ].join(' · '),
                    ),
                    onChanged: (v) => setState(() {
                      if (v == true) {
                        _selected.add(grade);
                      } else {
                        _selected.remove(grade);
                      }
                    }),
                  ),
                );
              },
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 16)),
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const JournalInsets.fromLTRB(16, 8, 16, 12),
          child: Align(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: () =>
                      Navigator.pop(context, Set<Grade>.of(_selected)),
                  child: Text(
                    _selected.isEmpty ? 'Сохранить все отметки' : 'Продолжить',
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
