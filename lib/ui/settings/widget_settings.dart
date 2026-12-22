import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../app/scope.dart';
import '../app/widget_sync.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/settings_tiles.dart';
import '../theme/app_theme.dart';
import 'settings_pages.dart';
import 'theme_widgets.dart';
import 'settings_group.dart';

class WidgetSettingsPage extends StatelessWidget {
  const WidgetSettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final theme = store.widgetTheme;
    final scheme = AppTheme.schemeFor(
      theme.isEmpty ? store.settings.themeColor : theme,
      context.cs.brightness,
      oled: store.settings.oled,
    );
    final options = <(IconData, String, String, bool, ValueChanged<bool>)>[
      (
        Icons.view_agenda_outlined,
        'Больше контента',
        'Показывать интервалы звонков и больше строк',
        store.widgetMore,
        (v) => store.setWidgets(more: v),
      ),
      if (!store.widgetMore)
        (
          Icons.auto_awesome_rounded,
          'Иллюстрации',
          'Значки рядом с заголовками, если хватает места',
          store.widgetArt,
          (v) => store.setWidgets(art: v),
        ),
      (
        Icons.meeting_room_rounded,
        'Кабинеты',
        'Показывать рядом с предметом',
        store.widgetRooms,
        (v) => store.setWidgets(rooms: v),
      ),
      (
        Icons.lock_outline_rounded,
        'Личные данные',
        'Показывать тексты заданий на главном экране.',
        store.widgetPrivate,
        (v) => store.setWidgets(personal: v),
      ),
      (
        Icons.schedule_rounded,
        'Время в расписании',
        'При отключении показываются номера пар',
        store.widgetTimes,
        (v) => store.setWidgets(times: v),
      ),
      (
        Icons.play_circle_outline_rounded,
        'Текущая пара',
        'Выделять цветом в списке занятий',
        store.widgetHighlight,
        (v) => store.setWidgets(highlight: v),
      ),
      (
        Icons.lock_clock_rounded,
        'Только цифры',
        'Убирать подписи у показателей на экране блокировки',
        store.widgetDigitsOnly,
        (v) => store.setWidgets(digitsOnly: v),
      ),
    ];
    return SettingsScaffold(
      title: 'Виджеты',
      children: [
        _WidgetPreview(
          scheme: scheme,
          illustrated: store.widgetArt && !store.widgetMore,
          more: store.widgetMore,
          rooms: store.widgetRooms,
          times: store.widgetTimes,
        ),
        const SizedBox(height: 12),
        SettingsGroup.controls(
          'Цвет',
          children: [
            const ThemeColorField(forWidgets: true),
            const ThemeQuickColors(forWidgets: true),
          ],
        ),
        SettingsGroup(
          'Содержимое',
          children: [
            for (final (i, option) in options.indexed)
              SegmentCard(
                index: i,
                count: options.length,
                onTap: () {
                  Haptics.selection();
                  option.$5(!option.$4);
                },
                child: SettingsTile(
                  icon: option.$1,
                  title: option.$2,
                  subtitle: option.$3,
                  trailing: SettingsSwitch(
                    value: option.$4,
                    onChanged: option.$5,
                  ),
                ),
              ),
          ],
        ),
        SettingsGroup(
          'Как добавить',
          children: [
            SegmentCard(
              index: 0,
              count: 2,
              child: const SettingsTile(
                icon: Icons.widgets_rounded,
                title: 'Главный экран',
                subtitle: 'В галерее Journal выберите «Сейчас и дальше», «Сегодня», «Завтра» или «Задания». Если старый виджет недоступен, удалите его с экрана и добавьте новый. Записи сохранятся.',
              ),
            ),
            SegmentCard(
              index: 1,
              count: 2,
              child: SettingsTile(
                icon: Icons.lock_clock_rounded,
                title: 'Экран блокировки',
                subtitle: apple
                    ? 'Удерживайте экран, нажмите «Настроить» и добавьте Journal. Тонировкой управляет iOS.'
                    : 'Добавьте виджет в настройках экрана блокировки, если устройство поддерживает эту функцию.',
              ),
            ),
          ],
        ),
        ValueListenableBuilder<bool?>(
          valueListenable: WidgetSync.available,
          builder: (_, ok, child) => ok == false
              ? Padding(
                  padding: const JournalInsets.only(top: 12),
                  child: SegmentCard(
                    index: 0,
                    count: 1,
                    onTap: StoreScope.retryWidgetsOf(context),
                    child: SettingsTile(
                      icon: Icons.sync_problem_rounded,
                      title: 'Нет связи с виджетами',
                      subtitle: switch (WidgetSync.failure) {
                        'extension' => 'Нет расширения JournalWidgets. В AltStore выберите сохранение расширений при установке.',
                        'group' => 'Нет доступа к общей группе Journal. Проверьте права приложения и расширения в AltStore. Нажмите, чтобы повторить.',
                        _ =>
                          'Нажмите, чтобы отправить данные виджетам повторно.',
                      },
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

// Средний виджет на iPhone и Pixel имеет разные пропорции и скругления.
// Масштабируется весь образец, включая радиусы. Основные настройки под ним
// по-прежнему используют системный масштаб текста.
class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview({
    required this.scheme,
    required this.illustrated,
    required this.more,
    required this.rooms,
    required this.times,
  });
  final ColorScheme scheme;
  final bool illustrated, more, rooms, times;

  @override
  Widget build(BuildContext context) {
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final width = apple ? 358.0 : 370.0;
    final height = apple ? 169.0 : 212.0;
    final radius = BorderRadius.circular(apple ? 27 : 42);
    final ink = scheme.onPrimaryContainer;
    final subject = rooms ? 'Математика · 214' : 'Математика';
    final next = times ? (more ? '12:20–13:50' : '12:20') : '№ 3';
    final body = ColoredBox(
      color: scheme.primaryContainer,
      child: Padding(
        padding: const JournalInsets.all(18),
        child: DefaultTextStyle(
          style: TextStyle(
            fontFamily: 'RobotoFlex',
            color: ink,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
          child: Column(
            children: [
              Row(
                children: [
                  if (illustrated) ...[
                    Icon(Icons.schedule_rounded, size: 20, color: ink),
                    const SizedBox(width: 6),
                  ],
                  const Text('до обеда'),
                  const Spacer(),
                  CircleAvatar(
                    radius: apple ? 22 : 24,
                    backgroundColor: scheme.primary,
                    foregroundColor: scheme.onPrimary,
                    child: const Icon(Icons.refresh_rounded),
                  ),
                ],
              ),
              Expanded(
                child: Row(
                  children: [
                    Expanded(
                      child: Container(
                        alignment: Alignment.center,
                        decoration: apple
                            ? null
                            : BoxDecoration(
                                color: scheme.primary,
                                borderRadius: const BorderRadius.vertical(
                                  top: Radius.circular(38),
                                  bottom: Radius.circular(8),
                                ),
                              ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text.rich(
                                const TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '40',
                                      style: TextStyle(
                                        fontFamily: 'JournalTimerDigits',
                                        fontWeight: FontWeight.normal,
                                      ),
                                    ),
                                    TextSpan(text: ' мин'),
                                  ],
                                ),
                                style: TextStyle(
                                  color: apple ? ink : scheme.onPrimary,
                                  fontSize: 34,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (apple) const Text('Пара № 2 · 11:50'),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (!apple) const Text('Пара № 2 · 11:50'),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(subject),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text('$next · Физика'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: width),
            child: AspectRatio(
              key: const ValueKey('widget-native-preview'),
              aspectRatio: width / height,
              child: FittedBox(
                child: SizedBox(
                  width: width,
                  height: height,
                  child: apple
                      ? ClipRSuperellipse(borderRadius: radius, child: body)
                      : ClipRRect(borderRadius: radius, child: body),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
