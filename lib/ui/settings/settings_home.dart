import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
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

/// Настройки: сверху группа, ниже разделы в том же стиле, что и пары в расписании. У каждого раздела свой цвет.
/// Открываются кнопкой с шестерёнкой в шапке любой вкладки.
class SettingsHomePage extends StatelessWidget {
  const SettingsHomePage({super.key});

  void _open(BuildContext context, Widget page) {
    Haptics.selection();
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  /// Группа разделов: у каждого раздела свой пастельный цвет подложки значка.
  List<Widget> _group(BuildContext context, List<_Section> rows) => [
        for (var i = 0; i < rows.length; i++)
          SegmentCard(
            index: i,
            count: rows.length,
            onTap: () => _open(context, rows[i].page),
            child: BadgeRow(
              icon: rows[i].icon,
              title: rows[i].title,
              subtitle: rows[i].subtitle,
              tone: hueTone(context, rows[i].hue),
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

    final appearance = <_Section>[
      _Section(
        icon: Icons.palette_rounded,
        title: 'Оформление',
        subtitle: '${AppTheme.nameOf(s.themeColor, hasDynamic: AppTheme.dynamicAvailable.value)} · ${modeNames[s.themeMode]}',

        hue: kHueViolet,
        page: const ThemePage(),
      ),
      _Section(
        icon: Icons.dashboard_customize_rounded,
        title: 'Главная',
        subtitle: s.homeHidden.isEmpty ? 'Все блоки показаны' : 'Скрыто блоков: ${s.homeHidden.length}',

        hue: kHueBlue,
        page: const HomeLayoutPage(),
      ),
    ];
    final study = <_Section>[
      _Section(
        icon: Icons.calendar_month_rounded,
        title: 'Расписание',
        subtitle: s.autoRefresh ? 'Группа и автообновление' : 'Автообновление выключено',

        hue: kHueGreen,
        page: const ScheduleSettingsPage(),
      ),
      _Section(
        icon: Icons.notifications_active_rounded,
        title: 'Звонки',
        subtitle: bellsSummary(s),

        hue: kHueAmber,
        page: const BellsPage(),
      ),
      _Section(
        icon: Icons.event_busy_rounded,
        title: 'Пропуски',
        subtitle: sem.upcoming ? 'Каникулы · лимит $kMonthLimit ч в месяц' : '${sem.title} · лимиты $kMonthLimit ч и $kSemesterLimit ч',

        hue: kHueRose,
        page: const AbsenceSettingsPage(),
      ),
    ];
    final app = <_Section>[
      _Section(
        icon: Icons.tune_rounded,
        title: 'Поведение',
        subtitle: '${s.haptics ? 'Вибро включено' : 'Вибро выключено'} · ${const ['анимации полные', 'анимации спокойные', 'без анимаций'][s.motion]}',

        hue: kHueTeal,
        page: const BehaviorSettingsPage(),
      ),
      _Section(
        icon: Icons.cloud_sync_rounded,
        title: 'Данные',
        subtitle: 'Копия и восстановление',

        hue: kHueBlue,
        page: const DataSettingsPage(),
      ),
    ];

    return Scaffold(
      backgroundColor: cs.surface,
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            SubHeader('Настройки', subtitle: 'Группа ${s.group} · МГТЭК'),
            Inset(children: [
              Appear(
                child: PressScale(
                  scale: 0.99,
                  child: Material(
                    color: cs.primaryContainer,
                    borderRadius: BorderRadius.circular(JournalLayout.heroRadius),
                    clipBehavior: Clip.antiAlias,
                    child: ArtCircles(
                      color: cs.primary,
                      radius: 32,
                      child: InkWell(
                        onTap: () {
                          Haptics.selection();
                          openGroupPicker(context);
                        },
                        child: Padding(
                          padding: const JournalInsets.fromLTRB(24, 22, 20, 22),
                          child: Row(children: [
                            const IconBox(icon: Icons.school_outlined, size: 64, glyphSize: 38),
                            const SizedBox(width: 18),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text('Группа ${s.group}', style: context.tt.headlineSmall?.copyWith(color: cs.onPrimaryContainer, fontWeight: JournalType.heading)),
                                const SizedBox(height: 2),
                                Text('МГТЭК · нажмите, чтобы сменить', style: context.tt.bodyMedium?.copyWith(color: cs.onPrimaryContainer.withValues(alpha: 0.85))),
                              ]),
                            ),
                            Icon(Icons.chevron_right_rounded, color: cs.onPrimaryContainer),
                          ]),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SectionHeader('Внешний вид'),
              ..._group(context, appearance),
              const SectionHeader('Учёба'),
              ..._group(context, study),
              const SectionHeader('Приложение'),
              ..._group(context, app),
              const SizedBox(height: 16),
              ListenableBuilder(
                listenable: store.releases,
                builder: (context, _) {
                  final releases = store.releases;
                  final next = releases.available;
                  return SegmentCard(
                    index: 0,
                    count: 1,
                    // Доступное обновление выделено третичным пастельным цветом: это единственное, что требует внимания.
                    color: next == null ? null : cs.tertiaryContainer,
                    onTap: next == null ? null : () => openRelease(context, releases.page(next)),
                    child: BadgeRow(
                      plain: true,
                      icon: next == null ? Icons.info_outline_rounded : Icons.system_update_rounded,
                      title: 'Версия ${releases.installed}',
                      subtitle: next == null ? null : 'Доступно обновление до $next. Для AltStore Classic и Obtainium откройте обновления в том же приложении.',
                      showChevron: next != null,
                    ),
                  );
                },
              ),
            ]),
            SliverToBoxAdapter(child: SizedBox(height: 24 + MediaQuery.paddingOf(context).bottom)),
          ],
        ),
      ),
    );
  }
}

class _Section {
  const _Section({required this.icon, required this.title, required this.subtitle, required this.page, required this.hue});
  final double hue;
  final IconData icon;
  final String title;
  final String subtitle;
  final Widget page;
}
