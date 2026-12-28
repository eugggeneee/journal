import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/store.dart';
import '../../logic/widget_catalog_v2.dart';
import '../app/scope.dart';
import '../app/widget_sync.dart';
import '../app/widget_tracking.dart' show WidgetTrackingStatus;
import '../kit/animation/physical_motion.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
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
    final retry = StoreScope.retryWidgetsOf(context);
    return SettingsScaffold(
      title: 'Виджеты',
      children: [
        _CatalogIntro(platform: platform),
        for (final section in _catalogSections)
          SettingsGroup(
            section.title,
            children: [
              for (final (index, kind) in section.kinds.indexed)
                SegmentCard(
                  key: ValueKey('widget-kind-${kind.name}'),
                  index: index,
                  count: section.kinds.length,
                  onTap: () => _showKind(context, kind, platform),
                  child: SettingsTile(
                    icon: kind.info.icon,
                    title: kind.title,
                    subtitle: kind.info.summary,
                    tone: _catalogTone(context, kind),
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
                plain: true,
                icon: Icons.lock_outline_rounded,
                title: 'Экран блокировки',
                subtitle: 'Предметы, кабинеты, задания, отметки и пропуски здесь всегда скрыты.',
              ),
            ),
          ],
        ),
        ValueListenableBuilder<bool?>(
          valueListenable: WidgetSync.available,
          builder: (_, ok, _) => _WidgetSyncNotice(
            visible: ok == false,
            reason: WidgetSync.failure,
            retry: retry,
          ),
        ),
      ],
    );
  }
}

/// Восстановление связи сразу выключает устаревшие действия, даже
/// пока строка визуально сворачивается. Повторный сбой продолжает её ход.
class _WidgetSyncNotice extends StatefulWidget {
  const _WidgetSyncNotice({
    required this.visible,
    required this.reason,
    this.retry,
  });
  final bool visible;
  final String? reason;
  final VoidCallback? retry;
  @override
  State<_WidgetSyncNotice> createState() => _WidgetSyncNoticeState();
}

class _WidgetSyncNoticeState extends State<_WidgetSyncNotice> {
  late String? _lastReason = widget.reason;

  @override
  void didUpdateWidget(_WidgetSyncNotice oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible) _lastReason = widget.reason;
  }

  @override
  Widget build(BuildContext context) {
    final visible = widget.visible;
    return MotionValue(
      target: visible ? 1 : 0,
      domain: MotionDomain.effects,
      speed: MotionSpeed.fast,
      builder: (context, amount, child) {
        if (amount <= 0 && !visible) return const SizedBox.shrink();
        return IgnorePointer(
          ignoring: !visible,
          child: ExcludeFocus(
            excluding: !visible,
            child: ExcludeSemantics(
              excluding: !visible,
              child: ClipRect(
                child: Align(
                  alignment: Alignment.topCenter,
                  heightFactor: amount,
                  child: Opacity(
                    opacity: amount,
                    alwaysIncludeSemantics: visible,
                    child: child,
                  ),
                ),
              ),
            ),
          ),
        );
      },
      child: SettingsGroup(
        'Синхронизация',
        children: [
          SegmentCard(
            index: 0,
            count: 1,
            child: SettingsTile(
              plain: true,
              icon: Icons.sync_problem_rounded,
              title: 'Нет связи с виджетами',
              subtitle: switch (_lastReason) {
                'extension' => 'При установке через AltStore сохраните расширение JournalWidgets.',
                'group' => 'Приложению и расширению нужен доступ к одной группе данных. Проверьте права при установке через AltStore.',
                _ => 'Не удалось передать свежие данные на экран телефона.',
              },
            ),
          ),
          if (widget.retry != null)
            TextButton.icon(
              onPressed: widget.visible ? widget.retry : null,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Повторить синхронизацию'),
            ),
        ],
      ),
    );
  }
}

const _catalogSections = [
  (
    title: 'Учебный день',
    kinds: [JournalWidgetKind.now, JournalWidgetKind.schedule],
  ),
  (
    title: 'Записи журнала',
    kinds: [
      JournalWidgetKind.tasks,
      JournalWidgetKind.grades,
      JournalWidgetKind.absences,
    ],
  ),
  (
    title: 'Неделя и действия',
    kinds: [JournalWidgetKind.week, JournalWidgetKind.actions],
  ),
];

Tone _catalogTone(BuildContext context, JournalWidgetKind kind) {
  final cs = Theme.of(context).colorScheme;
  return switch (kind) {
    JournalWidgetKind.now || JournalWidgetKind.schedule => Tone(
      cs.primaryContainer,
      cs.onPrimaryContainer,
    ),
    JournalWidgetKind.tasks ||
    JournalWidgetKind.grades ||
    JournalWidgetKind.absences => Tone(
      cs.secondaryContainer,
      cs.onSecondaryContainer,
    ),
    JournalWidgetKind.week || JournalWidgetKind.actions => Tone(
      cs.tertiaryContainer,
      cs.onTertiaryContainer,
    ),
  };
}

class _CatalogIntro extends StatelessWidget {
  const _CatalogIntro({required this.platform});
  final TargetPlatform platform;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final destination = switch (platform) {
      TargetPlatform.iOS => 'Journal на экране «Домой»',
      TargetPlatform.android => 'Journal на рабочем столе',
      _ => 'Journal на экране телефона',
    };
    return Padding(
      padding: const JournalInsets.only(bottom: JournalLayout.groupSeparation),
      child: Material(
        color: cs.primaryContainer,
        borderRadius: SettingsHeroArtwork.radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => _showInstall(context, platform),
          child: SettingsHeroArtwork(
            color: cs.onPrimaryContainer,
            child: Padding(
              padding: const JournalInsets.all(JournalLayout.cardPad),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    destination,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: JournalType.emphasis,
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: JournalLayout.space2),
                  Text(
                    'Семь способов увидеть расписание и записи, не открывая приложение.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: cs.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(height: JournalLayout.space4),
                  Row(
                    children: [
                      Icon(
                        Icons.add_to_home_screen_rounded,
                        size: 20,
                        color: cs.onPrimaryContainer,
                      ),
                      const SizedBox(width: JournalLayout.itemGap),
                      Expanded(
                        child: Text(
                          'Как добавить и настроить',
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: cs.onPrimaryContainer,
                          ),
                        ),
                      ),
                      Icon(
                        Icons.arrow_forward_rounded,
                        size: 18,
                        color: cs.onPrimaryContainer,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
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
      plain: true,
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

typedef _Guide = ({IconData icon, String title, String detail});

List<_Guide> _kindOptions(JournalWidgetKind kind, TargetPlatform platform) {
  final android = platform == TargetPlatform.android;
  return [
    (
      icon: Icons.palette_outlined,
      title: 'Цвет и фон',
      detail: android
          ? 'Семь палитр Journal или Material You. Выберите один из 10 узоров или сплошной фон в настройках экземпляра.'
          : 'Семь палитр Journal. Выберите один из 10 узоров или сплошной фон. Тонированное и прозрачное оформление зависят от режима iOS.',
    ),
    if (kind != JournalWidgetKind.tasks &&
        kind != JournalWidgetKind.grades &&
        kind != JournalWidgetKind.absences)
      (
        icon: Icons.visibility_outlined,
        title: 'Скрывать личные данные',
        detail: 'Можно скрыть подробности в этом экземпляре, не меняя соседние виджеты. На блокировке защита действует всегда.',
      ),
    if (kind == JournalWidgetKind.now ||
        kind == JournalWidgetKind.schedule) ...[
      (
        icon: Icons.meeting_room_outlined,
        title: 'Кабинеты и время',
        detail: 'Можно скрыть кабинеты и выбрать время начала или номера пар. До четырёх пар, когда хватает места. Без звонков точное время не появится.',
      ),
      if (kind == JournalWidgetKind.now)
        (
          icon: Icons.timelapse_rounded,
          title: 'Отсчёт и статистика',
          detail: 'Можно учитывать обед и перемены. В большой карточке нижняя статистика показывается, когда для неё есть разрешённые данные.',
        ),
      if (kind == JournalWidgetKind.schedule && android)
        (
          icon: Icons.event_rounded,
          title: 'День расписания',
          detail: 'Выберите сегодня, завтра или конкретную дату в настройках экземпляра.',
        ),
      (
        icon: Icons.wb_twilight_rounded,
        title: 'Завтра после пар',
        detail: 'Переключение на следующий день можно отключить. Неопубликованный день не считается выходным.',
      ),
    ],
    if (kind == JournalWidgetKind.tasks ||
        kind == JournalWidgetKind.grades ||
        kind == JournalWidgetKind.absences)
      (
        icon: Icons.visibility_outlined,
        title: 'Содержимое и приватность',
        detail: switch (kind) {
          JournalWidgetKind.tasks => 'Сроки и список задач зависят от свободного места. Чтобы скрыть подробности на главном экране, включите скрытие личных данных.',
          JournalWidgetKind.grades => 'Без разрешения личные отметки и средний балл не выводятся. Отображается только то, что есть в журнале.',
          _ => 'Показ часов и лимита зависит от разрешения на личные данные. Здесь не изменяются ни пропуски, ни сам лимит.',
        },
      ),
    if (kind == JournalWidgetKind.week)
      (
        icon: Icons.date_range_rounded,
        title: 'Дни недели',
        detail: 'Дата с парами, подтверждённый выходной и неопубликованный день различаются; лишние сведения не занимают место в компактном формате.',
      ),
    if (kind == JournalWidgetKind.actions)
      (
        icon: Icons.touch_app_outlined,
        title: 'Быстрые действия',
        detail: 'Доступные кнопки зависят от размера. Вы добавляете или отменяете запись уже в самом Journal.',
      ),
  ];
}

String _familyHint(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS => 'На экране «Домой» выберите размер в галерее WidgetKit. У компактных форм на блокировке и в режиме ожидания меньше места, личные данные скрыты.',
  TargetPlatform.android => 'Потяните рамку размещённого виджета, чтобы изменить размер. Количество ячеек и экран блокировки зависят от лаунчера и устройства.',
  _ => 'Размер, размещение и доступные системные поверхности определяет ваш телефон.',
};

String _editHint(TargetPlatform platform) => switch (platform) {
  TargetPlatform.iOS => 'Удерживайте виджет и выберите «Изменить виджет».',
  TargetPlatform.android => 'Удерживайте виджет. В меню лаунчера выберите настройку или измените размер рамкой, если она доступна.',
  _ => 'Удерживайте виджет на телефоне. Доступные настройки и размеры зависят от системы.',
};

Future<void> _showKind(
  BuildContext context,
  JournalWidgetKind kind,
  TargetPlatform platform,
) {
  final options = _kindOptions(kind, platform);
  return showAdaptiveSheet<void>(
    context,
    (ctx) => SheetScaffold(
      title: kind.title,
      subtitle: kind.info.summary,
      leading: SettingsBadge(icon: kind.info.icon),
      trailing: _close(ctx),
      scrollHeader: true,
      children: [
        _helpRow(
          0,
          2,
          Icons.tune_rounded,
          'Настройка этого виджета',
          _editHint(platform),
        ),
        _helpRow(
          1,
          2,
          Icons.open_in_new_rounded,
          'По нажатию',
          kind.info.action,
        ),
        const SizedBox(height: JournalLayout.space4),
        SettingsGroup(
          'Что можно изменить',
          children: [
            for (final (index, option) in options.indexed)
              _helpRow(
                index,
                options.length,
                option.icon,
                option.title,
                option.detail,
              ),
          ],
        ),
        _helpRow(
          0,
          2,
          Icons.aspect_ratio_rounded,
          'Размер и место',
          _familyHint(platform),
        ),
        _helpRow(1, 2, Icons.info_outline_rounded, 'Что важно', kind.info.tip),
      ],
    ),
  );
}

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
