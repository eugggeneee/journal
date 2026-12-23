import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/widget_catalog_v2.dart';
import '../app/scope.dart';
import '../app/widget_sync.dart';
import '../app/widget_tracking.dart' show WidgetTrackingStatus;
import '../kit/components/widgets.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/sheet.dart';
import 'settings_group.dart';
import 'settings_pages.dart';

/// The launcher owns the appearance of each installed widget. Journal only
/// controls which private fields can leave the app on this device.
class WidgetSettingsPage extends StatelessWidget {
  const WidgetSettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final platform = Theme.of(context).platform;
    final kinds = JournalWidgetKind.values;
    final retry = StoreScope.retryWidgetsOf(context);
    return SettingsScaffold(
      title: 'Виджеты',
      children: [
        SettingsGroup(
          'На экране телефона',
          children: [
            SegmentCard(
              index: 0,
              count: 1,
              onTap: () => _showInstall(context, platform),
              child: const SettingsTile(
                icon: Icons.add_to_home_screen_rounded,
                title: 'Как добавить и настроить',
                subtitle: 'Цвет и содержимое выбираются для каждого виджета отдельно.',
                showChevron: true,
              ),
            ),
          ],
        ),
        SettingsGroup(
          'Каталог',
          children: [
            for (final (index, kind) in kinds.indexed)
              SegmentCard(
                key: ValueKey('widget-kind-${kind.name}'),
                index: index,
                count: kinds.length,
                onTap: () => _showKind(context, kind, platform),
                child: SettingsTile(
                  icon: kind.info.icon,
                  title: kind.title,
                  subtitle: kind.info.summary,
                  showChevron: true,
                ),
              ),
          ],
        ),
        const WidgetTrackingStatus(),
        SettingsGroup(
          'Приватность на этом устройстве',
          children: [
            _disclosure(
              key: 'widget-personal-gate',
              index: 0,
              title: 'Личные данные на главном экране',
              subtitle: 'Разрешить виджетам показывать задания, отметки и пропуски. В отдельном виджете их можно скрыть.',
              icon: Icons.visibility_outlined,
              value: store.widgetV2Personal,
              onChanged: store.widgetV2Ready
                  ? (value) => store.setWidgetDisclosure(personal: value)
                  : null,
            ),
            _disclosure(
              key: 'widget-room-gate',
              index: 1,
              title: 'Номера кабинетов',
              subtitle:
                  'Разрешить показ кабинетов в домашних виджетах расписания.',
              icon: Icons.meeting_room_outlined,
              value: store.widgetV2Rooms,
              onChanged: store.widgetV2Ready
                  ? (value) => store.setWidgetDisclosure(rooms: value)
                  : null,
            ),
            const SegmentCard(
              index: 2,
              count: 3,
              child: SettingsTile(
                icon: Icons.lock_outline_rounded,
                title: 'Экран блокировки',
                subtitle: 'Предметы, кабинеты, задания, отметки и пропуски здесь всегда скрыты.',
              ),
            ),
          ],
        ),
        ValueListenableBuilder<bool?>(
          valueListenable: WidgetSync.available,
          builder: (_, ok, _) {
            if (ok != false) return const SizedBox.shrink();
            return SettingsGroup(
              'Синхронизация',
              children: [
                SegmentCard(
                  index: 0,
                  count: 1,
                  child: SettingsTile(
                    icon: Icons.sync_problem_rounded,
                    title: 'Нет связи с виджетами',
                    subtitle: switch (WidgetSync.failure) {
                      'extension' => 'При установке через AltStore сохраните расширение JournalWidgets.',
                      'group' => 'Приложению и расширению нужен доступ к одной группе данных. Проверьте права при установке через AltStore.',
                      _ =>
                        'Не удалось передать свежие данные на экран телефона.',
                    },
                  ),
                ),
                if (retry != null)
                  TextButton.icon(
                    onPressed: retry,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Повторить синхронизацию'),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

Widget _disclosure({
  required String key,
  required int index,
  required String title,
  required String subtitle,
  required IconData icon,
  required bool value,
  required ValueChanged<bool>? onChanged,
}) => SegmentCard(
  key: ValueKey(key),
  index: index,
  count: 3,
  onTap: onChanged == null
      ? null
      : () {
          Haptics.selection();
          onChanged(!value);
        },
  child: MergeSemantics(
    child: SettingsTile(
      icon: icon,
      title: title,
      subtitle: subtitle,
      trailing: SettingsSwitch(value: value, onChanged: onChanged),
    ),
  ),
);

typedef _KindInfo = ({
  IconData icon,
  String summary,
  String action,
  String tip,
});

extension on JournalWidgetKind {
  _KindInfo get info => switch (this) {
    JournalWidgetKind.now => (
      icon: Icons.timelapse_rounded,
      summary: 'Текущая пара, кабинет и отсчёт',
      action: 'Переход к текущей паре.',
      tip: 'Если звонки не настроены, время окончания не вычисляется.',
    ),
    JournalWidgetKind.schedule => (
      icon: Icons.calendar_today_rounded,
      summary: 'Пары и замены на выбранный день',
      action: 'Расписание на выбранную дату.',
      tip: 'Можно выбрать время или номера пар. Если расписание ещё не опубликовано, виджет не объявляет выходной.',
    ),
    JournalWidgetKind.tasks => (
      icon: Icons.checklist_rounded,
      summary: 'Ближайшие задания и сроки сдачи',
      action: 'Список заданий.',
      tip: 'Чтобы видеть задания на главном экране, разрешите показ личных данных в Journal и не скрывайте их в самом виджете.',
    ),
    JournalWidgetKind.grades => (
      icon: Icons.star_outline_rounded,
      summary: 'Средний балл и последние отметки',
      action: 'Раздел «Отметки».',
      tip: 'Знак ≈ перед средним баллом обозначает оценку по записям в журнале, а не итоговую отметку.',
    ),
    JournalWidgetKind.absences => (
      icon: Icons.event_busy_rounded,
      summary: 'Часы пропусков и остаток лимита',
      action: 'Раздел «Пропуски».',
      tip: 'Лимиты задаются в настройках пропусков Journal, а не отдельно в каждом виджете.',
    ),
    JournalWidgetKind.week => (
      icon: Icons.date_range_rounded,
      summary: 'Расписание по дням недели',
      action: 'Недельное расписание.',
      tip: 'Неопубликованный день и день без пар обозначаются по-разному.',
    ),
    JournalWidgetKind.actions => (
      icon: Icons.bolt_rounded,
      summary: 'Добавление отметки, пропуска и пометки',
      action: 'Форма выбранной записи для текущей пары.',
      tip: 'Нажатие открывает форму в Journal. Сама по себе кнопка не сохраняет запись.',
    ),
  };
}

String _editHint(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS => 'Удерживайте виджет и выберите «Изменить виджет».',
  TargetPlatform.android => 'Удерживайте виджет. В меню лаунчера выберите настройку или измените размер рамкой, если она доступна.',
  _ => 'Удерживайте виджет на телефоне. Доступные настройки и размеры зависят от системы.',
};

Future<void> _showKind(
  BuildContext context,
  JournalWidgetKind kind,
  TargetPlatform platform,
) => showAdaptiveSheet<void>(
  context,
  (ctx) => SheetScaffold(
    title: kind.title,
    subtitle: kind.info.summary,
    leading: SettingsBadge(icon: kind.info.icon),
    trailing: _close(ctx),
    scrollHeader: true,
    children: [
      _helpRow(0, 3, Icons.open_in_new_rounded, 'По нажатию', kind.info.action),
      _helpRow(1, 3, Icons.info_outline_rounded, 'Что важно', kind.info.tip),
      _helpRow(
        2,
        3,
        Icons.tune_rounded,
        'Настройка этого виджета',
        _editHint(platform),
      ),
    ],
  ),
);

Future<void> _showInstall(BuildContext context, TargetPlatform platform) {
  final add = switch (platform) {
    TargetPlatform.iOS => 'Удерживайте пустое место на экране «Домой». Нажмите «Изменить» → «Добавить виджет», найдите Journal и выберите вид и размер.',
    TargetPlatform.android => 'Удерживайте пустое место на рабочем столе. Откройте «Виджеты», найдите Journal и перенесите нужный вид на экран.',
    _ => 'Откройте системную галерею виджетов на телефоне и найдите Journal.',
  };
  final lock = switch (platform) {
    TargetPlatform.iOS => 'Удерживайте экран блокировки, нажмите «Настроить» и выберите область виджетов.',
    TargetPlatform.android => 'Виджеты блокировки доступны не на всех устройствах Android. Если устройство их поддерживает, откройте настройки экрана блокировки.',
    _ => 'Доступность зависит от версии системы и устройства.',
  };
  return showAdaptiveSheet<void>(
    context,
    (ctx) => SheetScaffold(
      title: 'Добавление и настройка',
      leading: const SettingsBadge(icon: Icons.widgets_rounded),
      trailing: _close(ctx),
      scrollHeader: true,
      children: [
        _helpRow(0, 4, Icons.home_outlined, 'Главный экран', add),
        _helpRow(
          1,
          4,
          Icons.tune_rounded,
          'Изменить один виджет',
          _editHint(platform),
        ),
        _helpRow(2, 4, Icons.lock_outline_rounded, 'Экран блокировки', lock),
        _helpRow(
          3,
          4,
          Icons.refresh_rounded,
          'Замена старого виджета',
          'Если прежний виджет больше не открывается, уберите его с экрана и добавьте новый из галереи. Записи в Journal останутся.',
        ),
      ],
    ),
  );
}

Widget _helpRow(
  int index,
  int count,
  IconData icon,
  String title,
  String subtitle,
) => SegmentCard(
  index: index,
  count: count,
  child: SettingsTile(
    icon: icon,
    title: title,
    subtitle: subtitle,
    plain: true,
  ),
);

Widget _close(BuildContext context) => IconButton(
  tooltip: 'Закрыть',
  onPressed: () => Navigator.pop(context),
  icon: const Icon(Icons.close_rounded),
);
