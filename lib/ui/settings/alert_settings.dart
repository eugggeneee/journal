part of 'settings_pages.dart';

class AlertSettingsPage extends StatefulWidget {
  const AlertSettingsPage({super.key});

  @override
  State<AlertSettingsPage> createState() => _AlertSettingsPageState();
}

class _AlertSettingsPageState extends State<AlertSettingsPage> {
  bool _requesting = false;
  bool _checking = false;

  Future<void> _manual(NotificationSync sync) async {
    if (_checking) return;
    setState(() => _checking = true);
    try {
      await sync.checks.run(manual: true);
      sync.checked();
    } catch (_) {
      if (mounted)
        showProblem(
          ScaffoldMessenger.of(context),
          'Не удалось проверить расписание',
        );
    } finally {
      if (mounted) setState(() => _checking = false);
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
              onPressed: () async {
                final report = await sync.checks.report();
                await Clipboard.setData(ClipboardData(text: report));
                if (ctx.mounted)
                  showNote(
                    ScaffoldMessenger.of(ctx),
                    'Скопировано без содержимого дневника',
                  );
              },
              child: const Text('Скопировать статистику проверок'),
            ),
            TextButton(
              onPressed: () async {
                await sync.checks.clearHistory();
                if (ctx.mounted) Navigator.pop(ctx);
              },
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
        listenable: store,
        builder: (_, _) {
          final items = reminders(
            store,
            journalNow(),
          ).take(Theme.of(ctx).platform == TargetPlatform.iOS ? 48 : 60);
          return SheetScaffold(
            title: 'Предстоящие напоминания',
            subtitle: 'По времени телефона',
            children: [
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
                    onPressed: () => store.skipAlert(r.id, r.at),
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
    final granted = await sync.request();
    if (!mounted) return;
    setState(() => _requesting = false);
    if (granted) save(true);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final sync = StoreScope.alertsOf(context);
    final options = <(IconData, String, String, bool, ValueChanged<bool>)>[
      (
        Icons.school_outlined,
        'Начало пары',
        'По последнему подтверждённому расписанию · Минск',
        store.lessonAlerts,
        (v) => _toggle(sync, v, (on) => store.setAlerts(lessons: on)),
      ),
      (
        Icons.assignment_outlined,
        'Задания на завтра',
        'Одно напоминание обо всех невыполненных заданиях на завтра',
        store.taskAlerts,
        (v) => _toggle(sync, v, (on) => store.setAlerts(tasks: on)),
      ),
      (
        Icons.sync_rounded,
        'Автопроверка расписания',
        'Группа ${store.settings.group} · 10:00–15:00 по Минску. Запрашиваем проверку каждые 15 минут. Время фонового запуска решает система.',
        store.checkSchedule,
        (v) async {
          if (v && sync != null) await sync.request();
          if (mounted) store.setAlerts(check: v);
        },
      ),
      if (store.checkSchedule) ...[
        (
          Icons.event_available_outlined,
          'Публикации',
          'Первая проверка без сигнала',
          store.publishedAlerts,
          (v) => _toggle(sync, v, (on) => store.setAlerts(published: on)),
        ),
        (
          Icons.difference_outlined,
          'Замены',
          'Один сигнал об изменениях за день при каждой новой версии',
          store.changeAlerts,
          (v) => _toggle(sync, v, (on) => store.setAlerts(changes: on)),
        ),
      ],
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
        for (final (i, option) in options.indexed)
          SegmentCard(
            index: i,
            count: options.length,
            onTap: () => option.$5(!option.$4),
            child: SettingsTile(
              plain: true,
              icon: option.$1,
              title: option.$2,
              subtitle: option.$3,
              trailing: SettingsSwitch(value: option.$4, onChanged: option.$5),
            ),
          ),
        if (store.lessonAlerts) ...[
          const SectionHeader('До начала пары'),
          ExpressiveSwitch<int>(
            segments: [
              for (final m in [5, 10, 15, 30, 60])
                ButtonSegment(value: m, label: Text('$m мин')),
            ],
            value: store.alertLead,
            onChanged: (v) => store.setAlerts(lead: v),
          ),
        ],
        if (store.taskAlerts ||
            store.digestAlerts ||
            store.personal.isNotEmpty) ...[
          const SectionHeader('Вечером'),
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
          const SectionHeader('В день сдачи'),
          ExpressiveSwitch<int>(
            segments: [
              for (final h in [6, 7, 8, 9, 10])
                ButtonSegment(value: h, label: Text('$h:00')),
            ],
            value: store.morningHour,
            onChanged: (v) => store.setAlerts(morningTime: v),
          ),
        ],
        const SizedBox(height: 16),
        if (sync != null) ...[
          OutlinedButton.icon(
            onPressed: _checking ? null : () => _manual(sync),
            icon: const Icon(Icons.refresh_rounded),
            label: Text(_checking ? 'Проверяем…' : 'Проверить расписание'),
          ),
          ListenableBuilder(
            listenable: sync,
            builder: (_, _) => FutureBuilder<List<CheckRecord>>(
              future: sync.checks.records(),
              builder: (_, snap) => Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final r in snap.data ?? <CheckRecord>[])
                    SettingsTile(
                      icon: Icons.event_note_outlined,
                      title: '${shortDate(r.day)} · ${r.status}',
                      subtitle:
                          'Попытка ${shortDate(r.attempt)} в ${hhmm(r.attempt)}\n${r.success == null ? 'Нет успешной проверки' : 'Проверено ${shortDate(r.success!)} в ${hhmm(r.success!)}'}',
                    ),
                  if (sync.restricted)
                    const Text(
                      'Фоновая проверка ограничена. Откройте приложение для обновления.',
                    ),
                  if (sync.deliveryNotice != null) Text(sync.deliveryNotice!),
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: () => _log(sync),
            child: const Text('История расписания'),
          ),
          if (store.hasAlerts)
            TextButton(
              onPressed: () => _upcoming(sync),
              child: const Text('Предстоящие напоминания'),
            ),
        ],
        if (sync != null)
          ListenableBuilder(
            listenable: sync,
            builder: (context, _) {
              final first = sync.next;
              final (title, subtitle, action) = switch (sync.status) {
                AlertStatus.failed => (
                  'Не удалось обновить уведомления',
                  'Нажмите, чтобы повторить',
                  sync.refresh,
                ),
                AlertStatus.blocked => (
                  'Нет разрешения',
                  'Разрешите уведомления в системных настройках Journal и вернитесь в приложение.',
                  null,
                ),
                AlertStatus.approximate => (
                  'Возможна задержка',
                  'Нажмите, чтобы разрешить точные напоминания в Android.',
                  () {
                    sync.request(exact: true);
                  },
                ),
                AlertStatus.off => (
                  'На этом устройстве',
                  'Напоминания работают без интернета. Тексты заданий остаются в Journal.',
                  null,
                ),
                AlertStatus.ready => (
                  sync.deliveryNotice == null
                      ? 'Уведомления разрешены'
                      : 'Проверьте системные настройки',
                  first == null
                      ? 'Пока нет запланированных напоминаний.'
                      : 'В очереди: ${sync.scheduled}',
                  null,
                ),
              };
              return SegmentCard(
                index: 0,
                count: 1,
                onTap: action,
                child: SettingsTile(
                  plain: true,
                  icon: Icons.info_outline_rounded,
                  title: title,
                  subtitle: first == null
                      ? subtitle
                      : '$subtitle\n${sync.nextTitle ?? 'Ближайшее напоминание'} — ${shortDate(first)} в ${hhmm(first)}.',
                ),
              );
            },
          ),
        if (sync != null)
          TextButton(
            onPressed: () async {
              try {
                await WidgetSync.channel.invokeMethod<void>('settings');
              } catch (_) {
                if (context.mounted)
                  showProblem(
                    ScaffoldMessenger.of(context),
                    'Откройте настройки приложения вручную',
                  );
              }
            },
            child: const Text('Открыть настройки телефона'),
          ),
        if (sync != null)
          Padding(
            padding: const JournalInsets.only(top: 12),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.notifications_outlined),
              label: const Text('Пробное уведомление'),
              onPressed: _requesting
                  ? null
                  : () async {
                      setState(() => _requesting = true);
                      final ok = await sync.testDelivery();
                      if (!mounted) return;
                      setState(() => _requesting = false);
                      final messenger = ScaffoldMessenger.of(this.context);
                      if (ok) {
                        showNote(
                          messenger,
                          'Проверьте центр уведомлений устройства',
                        );
                      } else {
                        showProblem(
                          messenger,
                          'Проверьте разрешение на уведомления Journal',
                        );
                      }
                    },
            ),
          ),
        if (store.hasAlerts || store.checkSchedule)
          TextButton(
            onPressed: () async {
              final confirmed = await _confirmSettingsAction(
                context,
                icon: Icons.notifications_off_outlined,
                title: 'Отключить уведомления?',
                message: 'Автопроверка остановится. Все назначенные напоминания будут удалены. Задания и пометки сохранятся.',
                confirmLabel: 'Отключить',
              );
              if (mounted && confirmed) store.disableAlerts();
            },
            child: const Text('Отключить и отменить запланированное'),
          ),
        const SettingsTile(
          icon: Icons.info_outline_rounded,
          title: 'На этом устройстве',
          subtitle: 'Задание или пометка → Напомнить. Личные сигналы работают без сети по времени телефона. Для новых публикаций нужна сеть. После принудительной остановки или восстановления откройте приложение.',
        ),
      ],
    );
  }
}
