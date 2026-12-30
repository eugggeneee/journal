part of 'shell.dart';

/// Open a fixed, validated widget destination without replacing a live editor.
extension _WidgetNavigation on _ShellState {
  Future<void> _openWidget() async {
    // A native reply can arrive after a manual selection, even when the
    // user has already returned to the original tab.
    final request = _widgetSerial;
    String? key;
    try {
      key = await WidgetSync.channel.invokeMethod<String>('open');
    } on MissingPluginException {
      return;
    } on PlatformException {
      return;
    }
    if (!mounted || key == null || request != _widgetSerial) return;
    final route = parseWidgetRoute(key, StoreScope.repoOf(context).clock());
    if (route == null) return;
    final target = route.destination;
    final current = ModalRoute.of(context)?.isCurrent == true;
    if (!current &&
        target != WidgetDestination.checkToday &&
        target != WidgetDestination.checkTomorrow)
      return;
    final serial = ++_widgetSerial;
    switch (target) {
      case WidgetDestination.grades:
        _select(2);
      case WidgetDestination.absences:
        _select(3);
      case WidgetDestination.tasks:
        Navigator.of(context)
            .push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
      case WidgetDestination.addTask:
        showTaskSheet(context);
      case WidgetDestination.schedule:
        _openDay(route.day!);
      case WidgetDestination.week:
        _openDay(route.day!, week: true);
      case WidgetDestination.changes:
        _openDay(route.day!);
        unawaited(_openWidgetChanges(route.day!, _widgetSerial));
      case WidgetDestination.now ||
          WidgetDestination.actions ||
          WidgetDestination.addGrade ||
          WidgetDestination.addAbsence ||
          WidgetDestination.addMark:
        unawaited(_openCurrentWidget(target, serial));
      case WidgetDestination.checkToday || WidgetDestination.checkTomorrow:
        final d = route.day!;
        if (current) {
          _openDay(d);
        } else {
          _alerts?.open(ymd(d));
        }
        final repo = StoreScope.repoOf(context);
        final messenger = ScaffoldMessenger.of(context);
        showNote(messenger, 'Проверяем расписание…');
        try {
          final result = await repo.load(d, force: true);
          final records = await _alerts?.checks.records();
          if (mounted)
            showNote(
              messenger,
              records?.where((r) => sameDay(r.day, d)).firstOrNull?.status ??
                  result.note ??
                  'Проверено',
            );
        } catch (_) {
          if (mounted)
            showProblem(messenger, 'Не удалось проверить расписание');
        }
      case WidgetDestination.home:
        _select(0);
    }
  }

  bool _widgetStillHere(int serial, int tab, String group) =>
      mounted &&
      _widgetSerial == serial &&
      _tab == tab &&
      ModalRoute.of(context)?.isCurrent == true &&
      StoreScope.of(context).settings.group == group;

  Future<void> _openWidgetChanges(DateTime day, int serial) async {
    final store = StoreScope.of(context);
    final group = store.settings.group;
    final repo = StoreScope.repoOf(context);
    final initialDate = _sched.selected;
    bool stillSelected() =>
        sameDay(_sched.selected, day) || sameDay(_sched.selected, initialDate);
    // App cold start: recover the saved comparison before testing for a diff.
    try {
      await _alerts?.checks.restore();
    } catch (_) {}
    if (!_widgetStillHere(serial, 1, group) || !stillSelected()) return;
    var schedule = store.cachedSchedule(group, day);
    if (schedule == null && group.isNotEmpty) {
      try {
        schedule = (await repo.load(day)).schedule;
      } catch (_) {}
    }
    if (!_widgetStillHere(serial, 1, group) || !stillSelected()) return;
    if (schedule != null &&
        schedule.group == group &&
        sameDay(schedule.date, day) &&
        schedule.previousSlots != null &&
        compareScheduleSlots(
          schedule.previousSlots!,
          schedule.slots,
        ).isNotEmpty) {
      showScheduleChanges(context, schedule, store);
    } else {
      showNote(
        ScaffoldMessenger.of(context),
        'Нет сохранённых изменений на эту дату',
      );
    }
  }

  Future<void> _openCurrentWidget(
    WidgetDestination target,
    int serial, {
    ({String group, DateTime day, int number})? expected,
    String? subject,
  }) async {
    if (!mounted || serial != _widgetSerial) return;
    final store = StoreScope.of(context);
    final group = store.settings.group;
    final repo = StoreScope.repoOf(context);
    final d = studyDay(repo.clock());
    final tab = _tab;
    if (group.isEmpty || !store.onboarded || store.recoveryRequired) {
      showNote(
        ScaffoldMessenger.of(context),
        'Сначала выберите учебную группу',
      );
      return;
    }
    DayState? state;
    try {
      state = await repo.load(d);
    } catch (_) {}
    if (!_widgetStillHere(serial, tab, group)) return;
    final now = repo.clock();
    final day = studyDay(now);
    final slot = state?.status != DayStatus.ok || state!.note != null
        ? null
        : widgetActiveLesson(
            instant: now,
            group: group,
            schedule: state.schedule,
            bells: store.bellProfileFor(day),
          );
    // A group change, midnight, internal break or the next pair must never
    // attach a record to a lesson other than the one the user clicked.
    if (slot == null ||
        !sameDay(d, day) ||
        (expected != null &&
            (expected.group != group ||
                !sameDay(expected.day, day) ||
                expected.number != slot.number)) ||
        (subject != null && !slot.subjects.contains(subject))) {
      if (target == WidgetDestination.now) _openDay(day);
      showNote(
        ScaffoldMessenger.of(context),
        'Текущая пара не подтверждена. Проверьте расписание.',
      );
      return;
    }
    final anchor = (group: group, day: day, number: slot.number);
    switch (target) {
      case WidgetDestination.now:
        showLessonSheet(context, day, slot);
      case WidgetDestination.actions:
        showSelectSheet<WidgetDestination>(
          context,
          title: 'Действия с парой',
          subtitle: 'Пара № ${slot.number}',
          options: const [
            MenuOption(
              WidgetDestination.addGrade,
              'Отметка',
              icon: Icons.star_outline_rounded,
            ),
            MenuOption(
              WidgetDestination.addAbsence,
              'Пропуск',
              icon: Icons.event_busy_outlined,
            ),
            MenuOption(
              WidgetDestination.addMark,
              'Пометка',
              icon: Icons.edit_outlined,
            ),
          ],
          onSelected: (choice) =>
              _openCurrentWidget(choice, serial, expected: anchor),
        );
      case WidgetDestination.addGrade:
        if (subject == null && slot.subjects.length > 1) {
          showSelectSheet<String>(
            context,
            title: 'Выберите предмет',
            subtitle: 'Пара № ${slot.number}',
            options: [for (final name in slot.subjects) MenuOption(name, name)],
            onSelected: (name) => _openCurrentWidget(
              target,
              serial,
              expected: anchor,
              subject: name,
            ),
          );
        } else {
          showGradeSheet(context, date: day, subject: subject ?? slot.subject);
        }
      case WidgetDestination.addAbsence:
        final existing = store.absenceFor(day, slot.number);
        if (existing == null) {
          showLessonAbsence(context, day, slot);
        } else {
          // A widget tap opens the editor, never toggles or deletes a record.
          showAbsenceForm(context, edit: existing);
        }
      case WidgetDestination.addMark:
        showMarkSheet(
          context,
          day,
          lesson: slot.number,
          edit: store.markFor(day, slot.number),
          customEntry: true,
        );
      default:
        return;
    }
  }
}
