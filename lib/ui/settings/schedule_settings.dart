part of 'settings_pages.dart';

class ScheduleSettingsPage extends StatefulWidget {
  const ScheduleSettingsPage({super.key});
  @override
  State<ScheduleSettingsPage> createState() => _ScheduleSettingsPageState();
}

class _ScheduleSettingsPageState extends State<ScheduleSettingsPage> {
  bool _refreshing = false;

  Future<void> _refresh() async {
    if (_refreshing) return;
    final messenger = ScaffoldMessenger.of(context);
    final repo = StoreScope.repoOf(context);
    setState(() => _refreshing = true);
    final result = await repo.refreshNearby();
    if (!mounted) return;
    setState(() => _refreshing = false);
    final message = switch ((result.refreshed, result.failed)) {
      (0, 0) => 'Нового расписания нет',
      (0, _) => 'Не удалось обновить расписание',
      (final ready, 0) => 'Обновлено: ${daysText(ready)}',
      (final ready, final failed) =>
        'Обновлено: ${daysText(ready)}. Не удалось проверить: $failed',
    };
    final tone = switch ((result.refreshed, result.failed)) {
      (_, > 0) => FeedbackTone.problem,
      (> 0, 0) => FeedbackTone.success,
      _ => FeedbackTone.info,
    };
    showNote(messenger, message, tone: tone);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final s = store.settings;
    final cached = store.schedulesFor(s.group).length;
    return SettingsScaffold(
      title: 'Расписание',
      children: [
        SettingsGroup(
          'Учебная группа',
          children: [
            SegmentCard(
              index: 0,
              count: 1,
              onTap: () => openGroupPicker(context),
              child: SettingsTile(
                icon: Icons.groups_rounded,
                title: 'Группа ${s.group}',
                subtitle: 'Нажмите, чтобы сменить',
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: context.cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
        SettingsGroup(
          'Загрузка',
          children: [
            SegmentCard(
              index: 0,
              count: 2,
              onTap: _refreshing ? null : _refresh,
              child: SettingsTile(
                icon: Icons.refresh_rounded,
                title: _refreshing ? 'Обновляю…' : 'Обновить расписание',
                subtitle: 'Сохранено: ${daysText(cached)} на устройстве',
                trailing: SizedBox.square(
                  dimension: 24,
                  child: Swap(
                    alignment: Alignment.center,
                    child: _refreshing
                        ? ExcludeSemantics(
                            key: const ValueKey('refresh-busy'),
                            child: context.reduceMotion
                                ? Icon(
                                    Icons.hourglass_top_rounded,
                                    semanticLabel: 'Обновление расписания',
                                    color: context.cs.onSurfaceVariant,
                                  )
                                : const CircularProgressIndicator(
                                    semanticsLabel: 'Обновление расписания',
                                    strokeWidth: 3,
                                  ),
                          )
                        : Icon(
                            Icons.chevron_right_rounded,
                            key: const ValueKey('refresh-idle'),
                            color: context.cs.onSurfaceVariant,
                          ),
                  ),
                ),
              ),
            ),
            SegmentCard(
              index: 1,
              count: 2,
              onTap: () {
                Haptics.selection();
                store.setAutoRefresh(!s.autoRefresh);
              },
              child: SettingsTile(
                plain: true,
                icon: Icons.sync_rounded,
                title: 'Автообновление',
                subtitle: 'Подгружать расписание при запуске',
                trailing: SettingsSwitch(
                  value: s.autoRefresh,
                  onChanged: store.setAutoRefresh,
                ),
              ),
            ),
          ],
        ),
        SettingsGroup(
          'Время пар',
          children: [
            SegmentCard(
              index: 0,
              count: 1,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const BellsPage()),
              ),
              child: SettingsTile(
                icon: Icons.notifications_active_rounded,
                title: 'Звонки',
                subtitle: bellsSummary(store.settings),
                trailing: Icon(
                  Icons.chevron_right_rounded,
                  color: context.cs.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Короткое описание заданных звонков для списка настроек.
String bellsSummary(Settings s) {
  final done = [
    for (final k in kBellKeys)
      if (!s.bell(k).isEmpty) k,
  ];
  if (done.isEmpty) return 'Время пар не задано';
  final week = s.bell(kBellWeek);
  final parts = <String>[
    if (!week.isEmpty) 'будни: ${pairsText(week.slots.length)}',
    if (!s.bell(kBellSat).isEmpty) 'суббота',
    'сокращённый день',
  ];
  return parts.join(' · ');
}
