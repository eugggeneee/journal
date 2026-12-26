import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../app/scope.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/settings_tiles.dart';
import 'settings_group.dart';

/// Главная: какие блоки показывать и в каком порядке. Переключатель скрывает блок, стрелки двигают его
/// выше или ниже. Цветной блок дня всегда остаётся сверху.
class HomeLayoutPage extends StatelessWidget {
  const HomeLayoutPage({super.key});

  static const _info = {
    kBlockMetrics: (
      Icons.insights_rounded,
      'Показатели',
      'Балл, пропуски и задания в карточке дня',
    ),
    kBlockTasks: (
      Icons.task_alt_rounded,
      'Задания',
      'Домашнее задание и заметки со сроком',
    ),
    kBlockTomorrow: (
      Icons.event_rounded,
      'На завтра',
      'Пары или статус расписания на завтрашнюю дату',
    ),
    kBlockRecent: (
      Icons.star_rounded,
      'Последние отметки',
      'Три последние записи',
    ),
  };

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final tt = context.tt;
    final order = [
      kBlockMetrics,
      ...store.settings.homeOrder.where((id) => id != kBlockMetrics),
    ];
    final hidden = store.settings.homeHidden;
    final groups = [
      [0],
      [
        for (var i = 1; i < order.length; i++)
          if (kHomeTaskBlocks.contains(order[i])) i,
      ],
      [order.indexOf(kBlockTomorrow)],
    ];

    int? neighborInMode(int i, int delta) {
      final id = order[i];
      if (!kHomeTaskBlocks.contains(id)) return null;
      const peers = kHomeTaskBlocks;
      for (var j = i + delta; j >= 1 && j < order.length; j += delta) {
        if (peers.contains(order[j])) return j;
      }
      return null;
    }

    void move(int i, int j) {
      Haptics.selection();
      final next = [...order];
      // Между блоками одного режима могут стоять блоки другого.
      // Меняем только две выбранные позиции, не сдвигая соседний режим.
      next[i] = order[j];
      next[j] = order[i];
      store.setHomeLayout(next, hidden);
    }

    void toggle(String id, bool visible) {
      Haptics.selection();
      // A single control represents both legacy schedule blocks. Leave
      // their stored visibility untouched until this control is changed.
      final ids = id == kBlockTomorrow ? kHomeScheduleBlocks : {id};
      final next = hidden.where((block) => !ids.contains(block)).toList();
      if (!visible) next.addAll(ids);
      store.setHomeLayout(order, next);
    }

    return Scaffold(
      backgroundColor: cs.surface,
      body: ContentFrame(
        child: CustomScrollView(
          slivers: [
            const SubHeader('Главная', subtitle: 'Блоки и их порядок'),
            Inset(
              children: [
                Padding(
                  padding: const JournalInsets.fromLTRB(8, 0, 8, 12),
                  child: Text(
                    'В «Заданиях» блоки можно скрывать и переставлять. Расписание на завтра можно показать или скрыть. Карточка дня всегда сверху.',
                    style: tt.bodyMedium?.copyWith(
                      color: cs.onSurfaceVariant,
                      height: 1.35,
                    ),
                  ),
                ),
                for (final group in groups)
                  if (group.isNotEmpty)
                    SettingsGroup(
                      group.first == 0
                          ? 'Карточка дня'
                          : group == groups[1]
                          ? 'Задания'
                          : 'Расписание',
                      children: [
                        for (final i in group)
                          SegmentCard(
                            key: ValueKey('layout-${order[i]}'),
                            index: group.indexOf(i),
                            count: group.length,
                            appear: false,
                            child: Builder(
                              builder: (context) {
                                final id = order[i];
                                final info = _info[id]!;
                                final visible = id == kBlockTomorrow
                                    ? kHomeScheduleBlocks.any(
                                        (key) => !hidden.contains(key),
                                      )
                                    : !hidden.contains(id);
                                final area = group == groups[1]
                                    ? 'Заданиях'
                                    : 'Расписании';
                                final previous = neighborInMode(i, -1);
                                final next = neighborInMode(i, 1);
                                Widget controls({required bool vertical}) {
                                  final arrows = [
                                    if (kHomeTaskBlocks.contains(id))
                                      Semantics(
                                        label:
                                            'Переместить ${info.$2} выше в $area',
                                        enabled: previous != null,
                                        child: IconButton(
                                          tooltip: 'Выше',
                                          icon: const Icon(
                                            Icons.arrow_upward_rounded,
                                            size: 20,
                                          ),
                                          onPressed: previous == null
                                              ? null
                                              : () => move(i, previous),
                                        ),
                                      ),
                                    if (kHomeTaskBlocks.contains(id))
                                      Semantics(
                                        label:
                                            'Переместить ${info.$2} ниже в $area',
                                        enabled: next != null,
                                        child: IconButton(
                                          tooltip: 'Ниже',
                                          icon: const Icon(
                                            Icons.arrow_downward_rounded,
                                            size: 20,
                                          ),
                                          onPressed: next == null
                                              ? null
                                              : () => move(i, next),
                                        ),
                                      ),
                                    SettingsSwitch(
                                      value: visible,
                                      onChanged: (v) => toggle(id, v),
                                    ),
                                  ];
                                  return vertical
                                      ? Wrap(
                                          alignment: WrapAlignment.end,
                                          children: arrows,
                                        )
                                      : Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: arrows,
                                        );
                                }

                                final details = Row(
                                  children: [
                                    MotionValue(
                                      target: visible ? 1 : 0,
                                      speed: MotionSpeed.fast,
                                      child: SettingsBadge(icon: info.$1),
                                      builder: (context, amount, badge) {
                                        final ink = amount.clamp(0.0, 1.0);
                                        return Opacity(
                                          opacity: .5 + .5 * ink,
                                          child: Transform.scale(
                                            scale:
                                                .92 +
                                                .08 * amount.clamp(-.08, 1.08),
                                            transformHitTests: false,
                                            child: badge,
                                          ),
                                        );
                                      },
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Semantics(
                                            liveRegion: true,
                                            value:
                                                '${visible ? "Показан" : "Скрыт"} · ${group.indexOf(i) + 1} из ${group.length}',
                                            child: Text(
                                              info.$2,
                                              style: tt.titleMedium?.copyWith(
                                                fontWeight:
                                                    JournalType.emphasis,
                                                height: 1.2,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            info.$3,
                                            style: tt.bodySmall?.copyWith(
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                );
                                return Padding(
                                  padding: const JournalInsets.fromLTRB(
                                    16,
                                    10,
                                    6,
                                    10,
                                  ),
                                  child: LayoutBuilder(
                                    builder: (context, constraints) {
                                      final narrow =
                                          constraints.maxWidth /
                                              MediaQuery.textScalerOf(context)
                                                  .scale(1) <
                                          280;
                                      return narrow
                                          ? Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              children: [
                                                details,
                                                controls(vertical: true),
                                              ],
                                            )
                                          : Row(
                                              children: [
                                                Expanded(child: details),
                                                controls(vertical: false),
                                              ],
                                            );
                                    },
                                  ),
                                );
                              },
                            ),
                          ),
                      ],
                    ),
                SettingsGroup(
                  'Порядок блоков',
                  children: [
                    Builder(
                      builder: (context) {
                        final messenger = ScaffoldMessenger.of(context);
                        return SegmentCard(
                          index: 0,
                          count: 1,
                          onTap: () {
                            Haptics.selection();
                            store.setHomeLayout(kHomeBlocks, const []);
                            showSuccess(messenger, 'Главная в обычном виде');
                          },
                          child: const SettingsTile(
                            showChevron: true,
                            icon: Icons.restart_alt_rounded,
                            title: 'Вернуть обычный вид',
                            subtitle: 'Все блоки в первоначальном порядке',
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
                height: 32 + MediaQuery.paddingOf(context).bottom,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
