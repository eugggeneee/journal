part of 'settings_pages.dart';

class AlertSettingsPage extends StatefulWidget {
  const AlertSettingsPage({super.key});

  @override
  State<AlertSettingsPage> createState() => _AlertSettingsPageState();
}

class _AlertSettingsPageState extends State<AlertSettingsPage> {
  bool _requesting = false;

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
        'По сохранённому расписанию группы ${store.settings.group}',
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
      if (store.lessonAlerts)
        (
          Icons.lock_outline_rounded,
          'Предмет и кабинет',
          'Могут быть видны на заблокированном экране',
          store.alertDetails,
          (v) => store.setAlerts(details: v),
        ),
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
              for (final m in [5, 10, 15, 30])
                ButtonSegment(value: m, label: Text('$m мин')),
            ],
            value: store.alertLead,
            onChanged: (v) => store.setAlerts(lead: v),
          ),
        ],
        if (store.taskAlerts) ...[
          const SectionHeader('Накануне сдачи'),
          ExpressiveSwitch<int>(
            segments: [
              for (final h in [17, 18, 19, 20])
                ButtonSegment(value: h, label: Text('$h:00')),
            ],
            value: store.alertHour,
            onChanged: (v) => store.setAlerts(hour: v),
          ),
        ],
        const SizedBox(height: 16),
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
                  'Напоминания включены',
                  'Открывайте Journal для загрузки новых дней расписания.',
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
                      : '$subtitle\nБлижайшее напоминание — ${shortDate(first)} в ${hhmm(first)}.',
                ),
              );
            },
          ),
      ],
    );
  }
}
