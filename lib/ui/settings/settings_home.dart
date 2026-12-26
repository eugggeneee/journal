import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../logic/limits.dart';
import '../app/scope.dart';
import '../app/release_link.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/settings_tiles.dart';
import 'bells_page.dart';
import 'group_picker.dart';
import 'home_layout_page.dart';
import 'settings_pages.dart';
import '../theme/app_theme.dart';
import 'theme_page.dart';
import 'widget_settings.dart';
import 'settings_group.dart';

/// Настройки: сверху группа, ниже разделы в том же стиле, что и пары в расписании. Цветом выделяется только карточка группы или доступное действие.
/// Открываются кнопкой с шестерёнкой в шапке любой вкладки.
class SettingsHomePage extends StatelessWidget {
  const SettingsHomePage({super.key});

  void _open(BuildContext context, Widget page) {
    if (ModalRoute.of(context)?.isCurrent == false) return;
    Haptics.selection();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  /// Группированный список на нейтральной поверхности.
  List<Widget> _group(
    BuildContext context,
    List<_Section> rows, {
    int extra = 0,
  }) => [
    for (var i = 0; i < rows.length; i++)
      SegmentCard(
        index: i,
        count: rows.length + extra,
        onTap: () => _open(context, rows[i].page),
        child: BadgeRow(
          icon: rows[i].icon,
          title: rows[i].title,
          subtitle: rows[i].subtitle,
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final store = StoreScope.of(context);
    final s = store.settings;
    const modeNames = ['как в системе', 'светлая', 'тёмная'];
    final sem = store.semesterOn();
    // В настройках «На завтра» заменяет два старых идентификатора.
    final hiddenBlocks =
        s.homeHidden.where((id) => !kHomeScheduleBlocks.contains(id)).length +
        (kHomeScheduleBlocks.every(s.homeHidden.contains) ? 1 : 0);

    final appearance = <_Section>[
      _Section(
        icon: Icons.palette_rounded,
        title: 'Оформление',
        subtitle:
            '${AppTheme.nameOf(s.themeColor, hasDynamic: AppTheme.dynamicAvailable.value)} · ${modeNames[s.themeMode]}',
        page: const ThemePage(),
      ),
      _Section(
        icon: Icons.dashboard_customize_rounded,
        title: 'Главная',
        subtitle: hiddenBlocks == 0
            ? 'Все блоки показаны'
            : 'Скрыто блоков: $hiddenBlocks',
        page: const HomeLayoutPage(),
      ),
      const _Section(
        icon: Icons.widgets_rounded,
        title: 'Виджеты',
        subtitle: 'Каталог, добавление и приватность',
        page: WidgetSettingsPage(),
      ),
    ];
    final study = <_Section>[
      _Section(
        icon: Icons.calendar_month_rounded,
        title: 'Расписание',
        subtitle: s.autoRefresh
            ? 'Группа и автообновление'
            : 'Автообновление выключено',
        page: const ScheduleSettingsPage(),
      ),
      const _Section(
        icon: Icons.notifications_outlined,
        title: 'Уведомления',
        subtitle: 'Расписание, пары и личные напоминания',
        page: AlertSettingsPage(),
      ),
      _Section(
        icon: Icons.notifications_active_rounded,
        title: 'Звонки',
        subtitle: bellsSummary(s),
        page: const BellsPage(),
      ),
      _Section(
        icon: Icons.event_busy_rounded,
        title: 'Пропуски',
        subtitle: sem.upcoming
            ? 'Каникулы · лимит $kMonthLimit ч в месяц'
            : '${sem.title} · лимиты $kMonthLimit ч и $kSemesterLimit ч',
        page: const AbsenceSettingsPage(),
      ),
    ];
    final app = <_Section>[
      _Section(
        icon: Icons.tune_rounded,
        title: 'Поведение',
        subtitle:
            '${s.haptics ? 'Вибро включено' : 'Вибро выключено'} · ${const ['анимации полные', 'анимации спокойные', 'без анимаций'][s.motion]}',
        page: const BehaviorSettingsPage(),
      ),
      _Section(
        icon: Icons.cloud_sync_rounded,
        title: 'Данные',
        subtitle: 'Резервная копия .journal и восстановление из файла',
        page: const DataSettingsPage(),
      ),
    ];

    return Scaffold(
      backgroundColor: cs.surface,
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            SubHeader('Настройки', subtitle: 'Группа ${s.group} · МГТЭК'),
            Inset(
              children: [
                Appear(
                  child: PressScale(
                    scale: 0.99,
                    child: Material(
                      color: cs.primaryContainer,
                      borderRadius: SettingsHeroArtwork.radius,
                      clipBehavior: Clip.antiAlias,
                      child: SettingsHeroArtwork(
                        color: cs.primary,
                        child: InkWell(
                          onTap: () {
                            Haptics.selection();
                            openGroupPicker(context);
                          },
                          child: Padding(
                            padding: const JournalInsets.all(20),
                            child: _ProfileHeading(group: s.group),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                SettingsGroup(
                  'Внешний вид',
                  children: _group(context, appearance),
                ),
                SettingsGroup('Учёба', children: _group(context, study)),
                SettingsGroup(
                  'Приложение',
                  children: [
                    ..._group(context, app, extra: 1),
                    ListenableBuilder(
                      listenable: store.releases,
                      builder: (context, _) {
                        final releases = store.releases;
                        final next = releases.available;
                        return SegmentCard(
                          index: app.length,
                          count: app.length + 1,
                          // Доступное обновление — значимое действие, а не декоративный акцент.
                          color: next == null ? null : cs.primaryContainer,
                          onTap: next == null
                              ? null
                              : () => openRelease(context, releases.page(next)),
                          child: BadgeRow(
                            plain: true,
                            icon: next == null
                                ? Icons.info_outline_rounded
                                : Icons.system_update_rounded,
                            title: 'Версия ${releases.installed}',
                            titleBadge: releases.isBeta
                                ? Pill(
                                    'Бета',
                                    tone: Tone(
                                      cs.secondaryContainer,
                                      cs.onSecondaryContainer,
                                    ),
                                  )
                                : null,
                            subtitle: next == null
                                ? null
                                : 'Доступно обновление до $next. Файлы обновления доступны в GitHub Releases.',
                            showChevron: next != null,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ],
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 24 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ProfileHeading extends StatelessWidget {
  const _ProfileHeading({required this.group});

  final String group;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Группа $group',
          style: context.tt.headlineMedium?.copyWith(
            color: cs.onPrimaryContainer,
            fontWeight: JournalType.heading,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'МГТЭК · нажмите, чтобы сменить',
          style: context.tt.bodyMedium?.copyWith(color: cs.onPrimaryContainer),
        ),
      ],
    );
    final next = Icon(
      Icons.chevron_right_rounded,
      color: cs.onPrimaryContainer,
    );
    return LayoutBuilder(
      builder: (context, box) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final stacked = box.maxWidth / scale < 205;
        final badge = SettingsBadge(
          icon: Icons.school_outlined,
          size: stacked ? 44 : 64,
          tone: Tone(cs.primary, cs.onPrimary),
        );
        if (stacked) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [badge, next],
              ),
              const SizedBox(height: 8),
              text,
            ],
          );
        }
        return Row(
          children: [
            badge,
            const SizedBox(width: 16),
            Expanded(child: text),
            next,
          ],
        );
      },
    );
  }
}

class _Section {
  const _Section({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.page,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget page;
}
