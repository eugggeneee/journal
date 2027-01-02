part of 'settings_pages.dart';

class AlertSettingsPage extends StatefulWidget {
  const AlertSettingsPage({super.key});

  @override
  State<AlertSettingsPage> createState() => _AlertSettingsPageState();
}

class _AlertSettingsPageState extends State<AlertSettingsPage> {
  bool _requesting = false;
  bool _checking = false;
  (NotificationSync, String, int, int, String)? _recordsKey;
  Future<List<CheckRecord>>? _records;

  Future<List<CheckRecord>> _recordsFor(
    NotificationSync sync,
    List<DateTime> days,
  ) {
    final key = (
      sync,
      sync.store.settings.group,
      sync.store.watchGeneration,
      sync.checkRevision,
      days.map(ymd).join('/'),
    );
    if (_recordsKey != key) {
      _recordsKey = key;
      _records = sync.checks.records(days: days);
    }
    return _records!;
  }

  Future<void> _manual(NotificationSync sync) async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await sync.checks.run(manual: true);
    } catch (_) {
      if (mounted)
        showProblem(
          ScaffoldMessenger.of(context),
          'Не удалось проверить расписание',
        );
    } finally {
      sync.checked();
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _copyCheckReport(
    BuildContext sheetContext,
    NotificationSync sync,
  ) async {
    try {
      final report = await sync.checks.report();
      if (!sheetContext.mounted) return;
      await Clipboard.setData(ClipboardData(text: report));
      if (sheetContext.mounted) {
        showNote(
          ScaffoldMessenger.of(sheetContext),
          'Скопировано без содержимого дневника',
        );
      }
    } catch (_) {
      if (sheetContext.mounted) {
        showProblem(
          ScaffoldMessenger.of(sheetContext),
          'Не удалось скопировать статистику',
        );
      }
    }
  }

  Future<void> _clearCheckHistory(
    BuildContext sheetContext,
    NotificationSync sync,
  ) async {
    final confirmed = await _confirmSettingsAction(
      sheetContext,
      icon: Icons.delete_outline_rounded,
      title: 'Очистить историю?',
      message:
          'Записи о проверках и изменениях будут удалены с этого устройства. '
          'Сохранённое расписание останется.',
      confirmLabel: 'Очистить',
    );
    if (!confirmed || !sheetContext.mounted) return;
    try {
      await sync.checks.clearHistory();
      if (sheetContext.mounted) Navigator.pop(sheetContext);
    } catch (_) {
      if (sheetContext.mounted) {
        showProblem(
          ScaffoldMessenger.of(sheetContext),
          'Не удалось очистить историю',
        );
      }
    }
  }

  Future<void> _log(NotificationSync sync) async {
    try {
      final events = await sync.checks.history();
      if (!mounted) return;
      await showAdaptiveSheet<void>(
        context,
        (ctx) => SheetScaffold(
          title: 'История расписания',
          subtitle: 'Последние 30 дней на этом устройстве',
          children: [
            if (events.isEmpty) const Text('Публикаций и замен пока нет'),
            for (final e in events)
              ListTile(
                title: Text(
                  e.changed
                      ? 'Расписание изменилось'
                      : 'Расписание опубликовано',
                ),
                subtitle: Text(
                  '${fullDate(e.day)} · ${e.changed ? 'Изменено пар: ${e.count}' : pairsText(e.count)}',
                ),
                onTap: () {
                  Navigator.pop(ctx);
                  sync.open('${e.changed ? 'diff/' : ''}${ymd(e.day)}');
                },
              ),
            TextButton(
              onPressed: () => _copyCheckReport(ctx, sync),
              child: const Text('Скопировать статистику проверок'),
            ),
            TextButton(
              onPressed: () => _clearCheckHistory(ctx, sync),
              child: const Text('Очистить историю'),
            ),
          ],
        ),
      );
    } catch (_) {
      if (mounted)
        showProblem(ScaffoldMessenger.of(context), 'История пока недоступна');
    }
  }

  void _upcoming(NotificationSync sync) {
    final store = sync.store;
    showAdaptiveSheet<void>(
      context,
      (ctx) => ListenableBuilder(
        listenable: Listenable.merge([store, sync]),
        builder: (_, _) {
          final items = reminders(
            store,
            journalNow(),
          ).take(Theme.of(ctx).platform == TargetPlatform.iOS ? 48 : 60);
          final delivery = switch (sync.status) {
            AlertStatus.needsExact => 'Точные будильники отключены. План сохранён, но напоминания не поставлены в очередь.',
            AlertStatus.blocked =>
              'Система не разрешила доставку. Настроенное время сохранено.',
            AlertStatus.failed =>
              'Не удалось обновить очередь устройства. Показан план Journal.',
            _ => sync.deliveryNotice,
          };
          return SheetScaffold(
            title: 'Предстоящие напоминания',
            subtitle: 'План Journal · время телефона',
            children: [
              if (delivery != null)
                SettingsTile(
                  plain: true,
                  icon: Icons.info_outline_rounded,
                  title: 'Доставка',
                  subtitle: delivery,
                ),
              if (items.isEmpty) const Text('Нет предстоящих напоминаний'),
              for (final r in items)
                ListTile(
                  title: Text(r.title),
                  subtitle: Text('${shortDate(r.at)} · ${hhmm(r.at)}'),
                  onTap: () {
                    Navigator.pop(ctx);
                    sync.open(r.route);
                  },
                  trailing: IconButton(
                    icon: const Icon(Icons.notifications_off_outlined),
                    tooltip: 'Отменить напоминание',
                    onPressed: () =>
                        store.skipAlert(r.id, r.at, route: r.route),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _toggle(
    NotificationSync? sync,
    bool enable,
    ValueChanged<bool> save,
  ) async {
    if (_requesting) return;
    if (!enable) {
      save(false);
      return;
    }
    if (sync == null) return;
    setState(() => _requesting = true);
    try {
      final granted = await sync.request();
      if (mounted && granted) save(true);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _openSystemSettings() async {
    try {
      await LessonTrackingBridge.channel.invokeMethod<void>('settings');
    } catch (_) {
      if (mounted) {
        showProblem(
          ScaffoldMessenger.of(context),
          'Откройте настройки приложения вручную',
        );
      }
    }
  }

  Future<void> _requestPermission(NotificationSync sync) async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      if (await sync.request()) sync.refresh();
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _testDelivery(NotificationSync sync) async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      final ok = await sync.testDelivery();
      if (!mounted) return;
      final messenger = ScaffoldMessenger.of(context);
      if (ok) {
        showNote(messenger, 'Проверьте центр уведомлений устройства');
      } else {
        showProblem(messenger, 'Проверьте разрешение на уведомления Journal');
      }
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Future<void> _allowExact(NotificationSync sync) async {
    if (_requesting) return;
    setState(() => _requesting = true);
    try {
      await sync.request(exact: true);
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  Widget _watchStatus(NotificationSync sync) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final days = checkTargetDays(sync.checks.clock());
      final targetKey = days.map(ymd).join('/');
      return FutureBuilder<List<CheckRecord>>(
        key: ValueKey((
          sync,
          sync.store.settings.group,
          sync.store.watchGeneration,
          targetKey,
        )),
        future: _recordsFor(sync, days),
        builder: (_, snapshot) {
          if (snapshot.hasError) {
            return const JournalGroup(
              children: [
                SettingsTile(
                  plain: true,
                  icon: Icons.error_outline_rounded,
                  title: 'Не удалось прочитать статус',
                  subtitle:
                      'Нажмите «Проверить расписание» и попробуйте снова.',
                ),
              ],
            );
          }
          if (snapshot.connectionState != ConnectionState.done &&
              !snapshot.hasData) {
            return const JournalGroup(
              children: [
                SettingsTile(
                  plain: true,
                  icon: Icons.hourglass_top_rounded,
                  title: 'Читаем статус проверок…',
                ),
              ],
            );
          }
          final records = {
            for (final record in snapshot.data ?? const <CheckRecord>[])
              ymd(record.day): record,
          };
          return JournalGroup(
            children: [
              for (final (i, day) in days.indexed)
                SegmentCard(
                  key: ValueKey('watch-date-${ymd(day)}'),
                  index: i,
                  count: days.length,
                  child: _WatchDateTile(day: day, record: records[ymd(day)]),
                ),
              if (sync.restricted && sync.store.checkSchedule)
                const SettingsTile(
                  plain: true,
                  icon: Icons.info_outline_rounded,
                  title: 'Фоновая проверка ограничена',
                  subtitle:
                      'Откройте Journal или проверьте расписание вручную.',
                ),
            ],
          );
        },
      );
    },
  );

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final sync = StoreScope.alertsOf(context);
    final scheduleOptions = <_AlertOption>[
      (
        Icons.sync_rounded,
        'Автопроверка расписания',
        'Без уведомлений. 07:00–22:00 по Минску. В приложении каждые 15 минут, '
            'в фоне время запуска выбирает система.',
        store.checkSchedule,
        (v) => store.setAlerts(check: v),
      ),
    ];
    final pairOptions = <_AlertOption>[
      (
        Icons.school_outlined,
        'Начало пары',
        'По последнему подтверждённому расписанию · Минск',
        store.lessonAlerts,
        (v) => _toggle(sync, v, (on) => store.setAlerts(lessons: on)),
      ),
      (
        Icons.flag_outlined,
        'Конец занятий',
        'После последней пары по расписанию',
        store.endAlerts,
        (v) => _toggle(sync, v, (on) => store.setAlerts(end: on)),
      ),
      if (store.lessonAlerts)
        (
          Icons.looks_one_outlined,
          'Только первая пара',
          'Пропускать остальные напоминания о начале пар',
          store.firstOnly,
          (v) => store.setAlerts(first: v),
        ),
      if (store.lessonAlerts)
        (
          Icons.lock_outline_rounded,
          'Предмет и кабинет',
          'Могут быть видны на заблокированном экране',
          store.alertDetails,
          (v) => store.setAlerts(details: v),
        ),
    ];
    final taskOptions = <_AlertOption>[
      (
        Icons.assignment_outlined,
        'Задания на завтра',
        'Одно напоминание обо всех невыполненных заданиях на завтра',
        store.taskAlerts,
        (v) => _toggle(sync, v, (on) => store.setAlerts(tasks: on)),
      ),
      if (store.taskAlerts)
        (
          Icons.wb_sunny_outlined,
          'Повторить утром',
          'Только если к сроку остались невыполненные задания',
          store.morningAlerts,
          (v) => store.setAlerts(morning: v),
        ),
      (
        Icons.nights_stay_outlined,
        'Вечерняя сводка',
        'Первая пара и число заданий на завтра. Заменяет вечерний счётчик для той же даты.',
        store.digestAlerts,
        (v) => _toggle(sync, v, (on) => store.setAlerts(digest: on)),
      ),
      (
        Icons.add_task_rounded,
        'Напоминать о новых заданиях',
        'В день сдачи. Время можно изменить в карточке. Старые задания останутся без изменений.',
        store.newTaskAlerts,
        (v) => _toggle(
          sync,
          v,
          (on) =>
              store.setAlerts(newTasks: on, individualTasks: on ? true : null),
        ),
      ),
      if (store.personal.keys.any((k) => k.startsWith('task/')))
        (
          Icons.assignment_turned_in_outlined,
          'Личные напоминания о заданиях',
          'При отключении сохраняются выбранные даты и время',
          store.personalTasks,
          (v) => _toggle(
            sync,
            v,
            (on) => store.setAlerts(
              individualTasks: on,
              newTasks: on ? null : false,
            ),
          ),
        ),
      if (store.personal.keys.any((k) => k.startsWith('mark/')))
        (
          Icons.bookmark_border_rounded,
          'Личные напоминания о пометках',
          'При отключении сохраняются выбранные даты и время',
          store.personalMarks,
          (v) => _toggle(sync, v, (on) => store.setAlerts(individualMarks: on)),
        ),
    ];
    final quietOptions = <_AlertOption>[
      (
        Icons.bedtime_outlined,
        'Тихие часы',
        '22:00–07:00 по времени телефона',
        store.quietHours,
        (v) => store.setAlerts(quiet: v),
      ),
      if (store.quietHours) ...[
        (
          Icons.notifications_paused_outlined,
          'Пропускать ночью',
          'Иначе актуальное расписание придёт в 07:00',
          store.quietSkip,
          (v) => store.setAlerts(skipNight: v),
        ),
        (
          Icons.alarm_rounded,
          'Переносить личные на утро',
          'Задания и пометки, назначенные на ночь',
          store.quietPersonal,
          (v) => store.setAlerts(respectNight: v),
        ),
      ],
    ];
    return SettingsScaffold(
      title: 'Уведомления',
      children: [
        const LessonTrackingStatus(),
        SettingsGroup(
          'Расписание',
          children: [
            ..._alertRows(options: scheduleOptions, enabled: !_requesting),
            const SettingsTile(
              plain: true,
              icon: Icons.calendar_month_outlined,
              title: 'Какие даты проверяем',
              subtitle:
                  'Сегодня и ближайший учебный день. С четверга следим также '
                  'за пятницей, субботой и понедельником, пока эти даты не прошли.',
            ),
          ],
        ),
        if (sync != null) ...[
          SettingsGroup.controls(
            'Статус по датам · время Минска',
            children: [
              _watchStatus(sync),
              OutlinedButton.icon(
                onPressed: _checking || !store.hasGroup
                    ? null
                    : () => _manual(sync),
                icon: const Icon(Icons.refresh_rounded),
                label: Text(_checking ? 'Проверяем…' : 'Проверить расписание'),
              ),
              TextButton(
                onPressed: () => _log(sync),
                child: const Text('История расписания'),
              ),
            ],
          ),
          SettingsGroup.controls(
            'Разрешение устройства',
            children: [
              _AlertDeliveryTile(
                sync: sync,
                requestExact: _requesting ? null : () => _allowExact(sync),
                openSettings: _openSystemSettings,
                requestPermission: _requesting
                    ? null
                    : () => _requestPermission(sync),
              ),
              TextButton(
                onPressed: _openSystemSettings,
                child: const Text('Открыть настройки телефона'),
              ),
              if (store.hasAlerts)
                TextButton(
                  onPressed: () => _upcoming(sync),
                  child: const Text('Предстоящие напоминания'),
                ),
              OutlinedButton.icon(
                icon: const Icon(Icons.notifications_outlined),
                label: const Text('Пробное уведомление'),
                onPressed: _requesting ? null : () => _testDelivery(sync),
              ),
            ],
          ),
        ],
        SettingsGroup(
          'Пары',
          children: [
            ..._alertRows(options: pairOptions, enabled: !_requesting),
            if (store.lessonAlerts) ...[
              const SectionHeader('До начала пары', top: 4),
              ExpressiveSwitch<int>(
                segments: [
                  for (final m in [5, 10, 15, 30, 60])
                    ButtonSegment(value: m, label: Text('$m мин')),
                ],
                value: store.alertLead,
                onChanged: (v) => store.setAlerts(lead: v),
              ),
            ],
          ],
        ),
        SettingsGroup(
          'Задания и пометки',
          children: [
            ..._alertRows(options: taskOptions, enabled: !_requesting),
            if (store.taskAlerts ||
                store.digestAlerts ||
                store.personal.isNotEmpty) ...[
              const SectionHeader('Вечером', top: 4),
              ExpressiveSwitch<int>(
                segments: [
                  for (final h in [17, 18, 19, 20])
                    ButtonSegment(value: h, label: Text('$h:00')),
                ],
                value: store.alertHour,
                onChanged: (v) => store.setAlerts(hour: v),
              ),
            ],
            if (store.newTaskAlerts ||
                (store.taskAlerts && store.morningAlerts) ||
                store.personal.isNotEmpty) ...[
              const SectionHeader('В день сдачи', top: 4),
              ExpressiveSwitch<int>(
                segments: [
                  for (final h in [6, 7, 8, 9, 10])
                    ButtonSegment(value: h, label: Text('$h:00')),
                ],
                value: store.morningHour,
                onChanged: (v) => store.setAlerts(morningTime: v),
              ),
            ],
          ],
        ),
        SettingsGroup(
          'Тишина ночью',
          children: [
            ..._alertRows(options: quietOptions, enabled: !_requesting),
          ],
        ),
        SettingsGroup(
          'Управление уведомлениями',
          children: [
            if (store.hasAlerts)
              TextButton(
                onPressed: () async {
                  final confirmed = await _confirmSettingsAction(
                    context,
                    icon: Icons.notifications_off_outlined,
                    title: 'Отключить уведомления?',
                    message: 'Все назначенные напоминания будут удалены. Автопроверка расписания продолжит работать по вашим настройкам. Задания и пометки сохранятся.',
                    confirmLabel: 'Отключить',
                  );
                  if (mounted && confirmed) store.disableAlerts();
                },
                child: const Text('Отключить и отменить запланированное'),
              ),
            const SettingsTile(
              plain: true,
              icon: Icons.info_outline_rounded,
              title: 'На этом устройстве',
              subtitle: 'Задание или пометка → Напомнить. Личные сигналы работают без сети по времени телефона. На Android для доставки нужно разрешить точные будильники. После принудительной остановки или восстановления откройте приложение.',
            ),
          ],
        ),
      ],
    );
  }
}

typedef _AlertOption = (
  IconData icon,
  String title,
  String subtitle,
  bool value,
  ValueChanged<bool> change,
);

List<Widget> _alertRows({
  required List<_AlertOption> options,
  required bool enabled,
}) => [
  for (final (i, option) in options.indexed)
    SegmentCard(
      index: i,
      count: options.length,
      onTap: enabled
          ? () {
              Haptics.selection();
              option.$5(!option.$4);
            }
          : null,
      child: SettingsTile(
        plain: true,
        icon: option.$1,
        title: option.$2,
        subtitle: option.$3,
        trailing: SettingsSwitch(
          value: option.$4,
          onChanged: enabled ? option.$5 : null,
        ),
      ),
    ),
];

class _WatchDateTile extends StatelessWidget {
  const _WatchDateTile({required this.day, required this.record});

  final DateTime day;
  final CheckRecord? record;

  String _minskStamp(DateTime time) {
    final local = minskClock(time);
    return '${shortDate(local)} в ${hhmm(local)}';
  }

  @override
  Widget build(BuildContext context) {
    final value = record;
    final success = value?.success;
    return SettingsTile(
      plain: true,
      icon: Icons.event_note_outlined,
      title: longDate(day),
      subtitle: value == null
          ? 'Ещё не проверяли'
          : [
              value.status,
              'Попытка: ${_minskStamp(value.attempt)}',
              if (success == null)
                'Нет подтверждённой проверки'
              else
                'Подтверждено: ${_minskStamp(success)}',
            ].join('\n'),
    );
  }
}

class _AlertDeliveryTile extends StatelessWidget {
  const _AlertDeliveryTile({
    required this.sync,
    required this.requestExact,
    required this.openSettings,
    required this.requestPermission,
  });

  final NotificationSync sync;
  final VoidCallback? requestExact;
  final VoidCallback openSettings;
  final VoidCallback? requestPermission;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (_, _) {
      final first = sync.next;
      final (title, subtitle, action) = switch (sync.status) {
        AlertStatus.failed => (
          'Не удалось обновить уведомления',
          'Нажмите, чтобы повторить',
          sync.refresh,
        ),
        AlertStatus.blocked => (
          'Нет разрешения',
          'Нажмите, чтобы запросить разрешение. Если диалог не откроется, '
              'проверьте системные настройки Journal.',
          requestPermission,
        ),
        AlertStatus.needsExact => (
          'Разрешите точные напоминания',
          'Нажмите, чтобы открыть настройки Android. До выдачи разрешения напоминания на паузе.',
          requestExact,
        ),
        AlertStatus.off => (
          'Нет включённых уведомлений',
          'Разрешение устройства не включает категории автоматически. '
              'Выберите нужные напоминания в Journal.',
          null,
        ),
        AlertStatus.ready => (
          sync.deliveryNotice == null
              ? 'Уведомления разрешены'
              : 'Проверьте системные настройки',
          first == null
              ? 'Пока нет запланированных напоминаний.'
              : 'В очереди: ${sync.scheduled}',
          sync.deliveryNotice == null ? null : openSettings,
        ),
      };
      return SegmentCard(
        index: 0,
        count: 1,
        color: journalGroupRow(context.cs),
        onTap: action,
        child: SettingsTile(
          plain: true,
          showChevron: action != null,
          icon: Icons.info_outline_rounded,
          title: title,
          subtitle: [
            subtitle,
            if (sync.deliveryNotice case final notice?) notice,
            if (first != null)
              '${sync.nextTitle ?? 'Ближайшее напоминание'} — ${shortDate(first)} в ${hhmm(first)}.',
          ].join('\n'),
        ),
      );
    },
  );
}
