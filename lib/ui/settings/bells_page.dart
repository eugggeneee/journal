import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/bells.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
import '../kit/components/expressive.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/pickers.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart';
import 'settings_group.dart';

/// Выбор времени «чч:мм» (24-часовой формат). Возвращает минуты от полуночи.
Future<int?> pickMinutes(
  BuildContext context,
  int initial, {
  String? help,
}) async {
  final t = await showJournalDialog<TimeOfDay>(
    context,
    (ctx) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(alwaysUse24HourFormat: true),
      child: TimePickerDialog(
        initialTime: TimeOfDay(
          hour: (initial ~/ 60).clamp(0, 23).toInt(),
          minute: initial % 60,
        ),
        helpText: help,
        cancelText: 'Отмена',
        confirmText: 'Готово',
      ),
    ),
  );
  return t == null ? null : t.hour * 60 + t.minute;
}

/// Звонки: три расписания (будни, суббота, сокращённый день). Сверху готовые расписания колледжа в одно нажатие,
/// ниже короткий список пар: нажали на пару и поправили время в понятной шторке. Всё остальное в «Дополнительно».
class BellsPage extends StatefulWidget {
  const BellsPage({super.key, this.initialKey = kBellWeek, this.setup = false});
  final String initialKey;
  final bool setup;
  @override
  State<BellsPage> createState() => _BellsPageState();
}

class _BellsPageState extends State<BellsPage> {
  late String _key = kBellKeys.contains(widget.initialKey)
      ? widget.initialKey
      : kBellWeek;

  BellProfile _profile(AppStore store) => store.settings.bell(_key);

  void _withUndo(AppStore store, String message, BellProfile next) {
    final messenger = ScaffoldMessenger.of(context);
    final key = _key;
    final before = _profile(store);
    Haptics.medium();
    store.setBellProfile(key, next);
    showUndo(messenger, message, () => store.setBellProfile(key, before));
  }

  void _applyPreset(AppStore store, BellPreset preset) {
    if (_profile(store).sameAs(preset.profile)) return;
    _withUndo(store, '${preset.title} применено', preset.profile);
  }

  /// Новая пара: время подставляется через 10 минут после предыдущей, дальше правится в шторке.
  void _addPair(AppStore store) {
    final p = _profile(store);
    var n = 1;
    while (n <= kMaxPairs && p[n] != null) {
      n++;
    }
    if (n > kMaxPairs) return;
    final start = _suggestStart(p, n);
    if (start >= 24 * 60 - 1) {
      showProblem(
        ScaffoldMessenger.of(context),
        'После предыдущей пары не осталось времени в этом дне',
      );
      return;
    }
    final end = (start + 90).clamp(start + 1, 24 * 60 - 1).toInt();
    Haptics.selection();
    store.setBellProfile(_key, p.withSlot(n, BellSlot(start: start, end: end)));
    showPairSheet(context, _key, n);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final tt = context.tt;
    final p = _profile(store);
    final problem = p.problem;
    final week = store.settings.bell(kBellWeek);
    final presets = [
      for (final x in kBellPresets)
        if (x.key == _key) x,
    ];
    final nums = p.slots.keys.toList()..sort();

    final hint = switch (_key) {
      kBellSat => 'Время пар в субботу обычно другое.',
      kBellShort => 'Включается сам в день с пометкой «Сокращённый день».',
      _ => 'Действует с понедельника по пятницу. У вашей группы время может отличаться.',
    };

    final rows = <Widget>[];
    for (var i = 0; i < nums.length; i++) {
      final n = nums[i];
      final slot = p.slots[n]!;
      rows.add(
        _PairRow(
          key: ValueKey('pair-$_key-$n'),
          n: n,
          slot: slot,
          onTap: () {
            Haptics.selection();
            showPairSheet(context, _key, n);
          },
        ),
      );
      final gap = (i + 1 < nums.length && nums[i + 1] == n + 1)
          ? gapLabel(p, n)
          : null;
      rows.add(
        gap == null
            ? SizedBox(key: ValueKey('gap-$_key-$n'), height: 8)
            : Padding(
                key: ValueKey('gap-$_key-$n'),
                padding: const JournalInsets.symmetric(vertical: 6),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: _BellGap(label: gap, lunch: p.isLunchAfter(n)),
                ),
              ),
      );
    }

    final extra = <Widget>[
      SettingsTile(
        icon: Icons.auto_fix_high_rounded,
        title: 'Автозаполнение',
        subtitle: 'Пары подряд: начало, длительность, перерыв и обед',
        trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
      ),
      SettingsTile(
        icon: Icons.restaurant_rounded,
        title: 'Обед',
        subtitle: p.lunchAfter == 0
            ? 'Без обеда между парами'
            : 'После ${p.lunchAfter}-й пары',
        trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
      ),
      if (_key != kBellWeek && !week.isEmpty)
        SettingsTile(
          icon: Icons.content_copy_rounded,
          title: 'Скопировать из будней',
          subtitle: 'Те же пары и перерывы',
          trailing: Icon(
            Icons.chevron_right_rounded,
            color: cs.onSurfaceVariant,
          ),
        ),
      SettingsTile(
        icon: _key == kBellShort
            ? Icons.restore_rounded
            : Icons.delete_sweep_outlined,
        title: _key == kBellShort ? 'Вернуть шаблон колледжа' : 'Очистить всё',
        subtitle: _key == kBellShort
            ? '6 пар по часу, перерывы по 10 минут'
            : 'Удалить все пары этого расписания',
        trailing: Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant),
      ),
    ];
    final extraActions = <VoidCallback>[
      () => showAdaptiveSheet<void>(
        context,
        (ctx) => _AutoFillSheet(
          title: bellTitle(_key),
          onApply: (plan) {
            Navigator.of(ctx).pop();
            _withUndo(store, 'Звонки заполнены', generateBells(plan));
          },
        ),
      ),
      () => showSelectSheet<int>(
        context,
        title: 'Перерыв на обед',
        subtitle: 'Длительность: от конца этой пары до начала следующей',
        value: p.lunchAfter,
        options: [
          const MenuOption(0, 'Без обеда', icon: Icons.block_rounded),
          for (var n = 1; n < kMaxPairs; n++)
            MenuOption(n, 'После $n-й пары', icon: Icons.restaurant_rounded),
        ],
        onSelected: (v) => store.setBellProfile(_key, p.withLunch(v)),
      ),
      if (_key != kBellWeek && !week.isEmpty)
        () => _withUndo(store, 'Скопировано из будней', week),
      () => _withUndo(
        store,
        _key == kBellShort ? 'Шаблон колледжа возвращён' : 'Звонки очищены',
        _key == kBellShort ? kShortDayProfile : const BellProfile(),
      ),
    ];

    return Scaffold(
      backgroundColor: cs.surface,
      bottomNavigationBar: widget.setup
          ? SafeArea(
              child: Padding(
                padding: const JournalInsets.fromLTRB(16, 8, 16, 12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Подтверждено ${store.settings.confirmedBells.length} из 3',
                    ),
                    const SizedBox(height: 6),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: p.isEmpty || problem != null
                            ? null
                            : () {
                                if (!store.confirmBells(_key)) return;
                                if (store.bellsReady) {
                                  Navigator.pop(context);
                                } else {
                                  setState(
                                    () => _key = kBellKeys.firstWhere(
                                      (key) => !store.settings.confirmedBells
                                          .contains(key),
                                    ),
                                  );
                                }
                              },
                        child: Text('Подтвердить · ${bellTitle(_key)}'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
      body: ValueListenableBuilder<double>(
        valueListenable: feedbackHeight(context),
        builder: (context, occupied, child) => AnimatedPadding(
          duration: context.motion(Motion.short),
          curve: Motion.defaultEffects,
          padding: JournalInsets.only(
            bottom: occupied.clamp(
              0.0,
              MediaQuery.sizeOf(context).height * .35,
            ),
          ),
          child: child,
        ),
        child: ContentFrame(
          child: CustomScrollView(
            slivers: [
              const SubHeader('Звонки', subtitle: 'Время пар и перерывы'),
              Inset(
                children: [
                  SettingsGroup.controls(
                    'Профиль звонков',
                    children: [
                      ExpressiveSwitch<String>(
                        segments: [
                          for (final key in kBellKeys)
                            ButtonSegment(
                              value: key,
                              label: Text(
                                key == kBellShort
                                    ? 'Сокращённый'
                                    : bellTitle(key),
                              ),
                              icon:
                                  widget.setup &&
                                      store.settings.confirmedBells.contains(
                                        key,
                                      )
                                  ? const Icon(Icons.check_rounded, size: 16)
                                  : null,
                              tooltip: bellTitle(key),
                            ),
                        ],
                        value: _key,
                        onChanged: (key) => setState(() => _key = key),
                      ),
                      Padding(
                        padding: const JournalInsets.fromLTRB(8, 12, 8, 0),
                        child: Text(
                          hint,
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                            height: 1.35,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (presets.isNotEmpty)
                    SettingsGroup(
                      'Готовые расписания',
                      children: [
                        for (var i = 0; i < presets.length; i++)
                          Builder(
                            builder: (context) {
                              final preset = presets[i];
                              final selected = p.sameAs(preset.profile);
                              return Semantics(
                                selected: selected,
                                child: SegmentCard(
                                  index: i,
                                  count: presets.length,
                                  color: selected
                                      ? cs.primaryContainer
                                      : cs.surfaceContainer,
                                  onTap: () => _applyPreset(store, preset),
                                  child: BadgeRow(
                                    tone: selected
                                        ? Tone(cs.primary, cs.onPrimary)
                                        : null,
                                    icon: Icons.schedule_rounded,
                                    title: preset.title,
                                    subtitle: preset.subtitle,
                                    trailing: Icon(
                                      selected
                                          ? Icons.check_rounded
                                          : Icons.add_rounded,
                                      color: selected
                                          ? cs.onPrimaryContainer
                                          : cs.onSurfaceVariant,
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  Smooth(
                    child: problem == null
                        ? const SizedBox(
                            key: ValueKey('problem-none'),
                            width: double.infinity,
                          )
                        : Padding(
                            key: ValueKey(problem),
                            padding: const JournalInsets.only(top: 12),
                            child: Container(
                              padding: const JournalInsets.all(14),
                              decoration: BoxDecoration(
                                color: cs.errorContainer,
                                borderRadius: BorderRadius.circular(20),
                              ),
                              child: Row(
                                children: [
                                  const IconBox(
                                    icon: Icons.error_outline_rounded,
                                    size: 32,
                                    glyphSize: 20,
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Text(
                                      problem,
                                      style: tt.bodyMedium?.copyWith(
                                        color: cs.onErrorContainer,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  SettingsGroup.controls(
                    'Пары',
                    trailing: nums.isEmpty ? null : pairsText(nums.length),
                    children: [
                      if (nums.isEmpty)
                        Padding(
                          padding: const JournalInsets.fromLTRB(8, 0, 8, 12),
                          child: Text(
                            'Время пар не задано. Выберите готовое расписание выше или добавьте пары вручную.',
                            style: tt.bodyMedium?.copyWith(
                              color: cs.onSurfaceVariant,
                              height: 1.35,
                            ),
                          ),
                        ),
                      ...rows,
                      if (nums.length < kMaxPairs)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton.tonalIcon(
                            icon: const Icon(Icons.add_rounded),
                            label: const Text('Добавить пару'),
                            onPressed: () => _addPair(store),
                          ),
                        ),
                    ],
                  ),
                  SettingsGroup(
                    'Дополнительно',
                    children: [
                      for (var i = 0; i < extra.length; i++)
                        SegmentCard(
                          index: i,
                          count: extra.length,
                          onTap: extraActions[i],
                          child: extra[i],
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
      ),
    );
  }
}

class _BellGap extends StatelessWidget {
  const _BellGap({required this.label, required this.lunch});
  final String label;
  final bool lunch;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: context.cs.surfaceContainerHigh,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Padding(
      padding: const JournalInsets.symmetric(horizontal: 8, vertical: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            lunch ? Icons.restaurant_outlined : Icons.timer_outlined,
            size: 16,
            color: context.cs.onSurfaceVariant,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Swap(
              child: Text(
                label,
                key: ValueKey(label),
                style: context.tt.labelMedium,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

/// Подсказка для времени ещё не заданной пары: через 10 минут после предыдущей.
int _suggestStart(BellProfile p, int n) {
  for (var m = n - 1; m >= 1; m--) {
    final prev = p[m];
    if (prev != null) return (prev.end + 10).clamp(0, 24 * 60 - 1).toInt();
  }
  return 8 * 60 + 30;
}

/// Строка пары в списке: номер, время и коротко о перерыве внутри.
class _PairRow extends StatelessWidget {
  const _PairRow({
    super.key,
    required this.n,
    required this.slot,
    required this.onTap,
  });
  final int n;
  final BellSlot slot;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final detail = slot.hasBreak
        ? '${slot.lunchInside ? 'Обед' : 'Перерыв'} внутри пары: ${shortRange(slot.breakStart!, slot.breakEnd!)}'
        : spanText(slot.minutes);
    return Appear(
      index: n - 1,
      child: SegmentCard(
        index: 0,
        count: 1,
        appear: false,
        onTap: onTap,
        child: Padding(
          padding: const JournalInsets.fromLTRB(16, 12, 14, 12),
          child: Row(
            children: [
              CookieIcon(
                size: 44,
                bg: cs.surfaceContainerHigh,
                fg: cs.onSurface,
                glyph: Padding(
                  padding: const JournalInsets.all(4),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      '$n',
                      style: tt.titleLarge?.copyWith(color: cs.onSurface),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Swap(
                      duration: Motion.short,
                      child: Text(
                        slotRange(slot),
                        key: ValueKey(slotRange(slot)),
                        style: tt.titleMedium?.copyWith(
                          fontWeight: JournalType.heading,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    Text(
                      detail,
                      style: tt.bodyMedium?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              SettingsBadge(icon: Icons.edit_outlined, size: 48),
            ],
          ),
        ),
      ),
    );
  }
}

// ───────────────────────── правка одной пары ─────────────────────────

/// Шторка одной пары: начало, конец, перерыв внутри пары. Изменения применяются сразу.
Future<void> showPairSheet(BuildContext context, String key, int n) =>
    showAdaptiveSheet<void>(
      context,
      (_) => SettingsDetailSheet(
        child: _PairSheet(bellKey: key, n: n),
      ),
    );

class _PairSheet extends StatelessWidget {
  const _PairSheet({required this.bellKey, required this.n});
  final String bellKey;
  final int n;

  static const _defaultBreak = 5;

  void _warn(BuildContext context, String text) =>
      showProblem(ScaffoldMessenger.of(context), text);

  Future<void> _pickStart(
    BuildContext context,
    AppStore store,
    BellProfile p,
    BellSlot slot,
  ) async {
    final m = await pickMinutes(
      context,
      slot.start,
      help: '$n-я пара · начало',
    );
    if (m == null || !context.mounted) return;
    if (m >= 24 * 60 - 1)
      return _warn(context, 'Слишком поздно для начала пары');
    Haptics.selection();
    final end = slot.end > m
        ? slot.end
        : (m + slot.minutes).clamp(m + 1, 24 * 60 - 1).toInt();
    var next = BellSlot(
      start: m,
      end: end,
      breakStart: slot.breakStart,
      breakEnd: slot.breakEnd,
    );
    if (!next.valid) next = next.withoutBreak();
    store.setBellProfile(bellKey, p.withSlot(n, next));
  }

  Future<void> _pickEnd(
    BuildContext context,
    AppStore store,
    BellProfile p,
    BellSlot slot,
  ) async {
    final m = await pickMinutes(context, slot.end, help: '$n-я пара · конец');
    if (m == null || !context.mounted) return;
    if (m <= slot.start)
      return _warn(context, 'Конец пары должен быть позже начала');
    Haptics.selection();
    var next = BellSlot(
      start: slot.start,
      end: m,
      breakStart: slot.breakStart,
      breakEnd: slot.breakEnd,
    );
    if (!next.valid) next = next.withoutBreak();
    store.setBellProfile(bellKey, p.withSlot(n, next));
  }

  Future<void> _pickBreak(
    BuildContext context,
    AppStore store,
    BellProfile p,
    BellSlot slot, {
    required bool start,
  }) async {
    final m = await pickMinutes(
      context,
      start ? slot.breakStart! : slot.breakEnd!,
      help: '$n-я пара · перерыв ${start ? 'с' : 'до'}',
    );
    if (m == null || !context.mounted) return;
    final next = BellSlot(
      start: slot.start,
      end: slot.end,
      breakStart: start ? m : slot.breakStart,
      breakEnd: start ? slot.breakEnd : m,
    );
    if (!next.valid)
      return _warn(
        context,
        'Перерыв должен быть внутри пары: ${slotRange(slot)}',
      );
    Haptics.selection();
    store.setBellProfile(bellKey, p.withSlot(n, next));
  }

  void _toggleBreak(
    BuildContext context,
    AppStore store,
    BellProfile p,
    BellSlot slot,
  ) {
    Haptics.selection();
    if (slot.hasBreak) {
      store.setBellProfile(bellKey, p.withSlot(n, slot.withoutBreak()));
      return;
    }
    if (slot.minutes < _defaultBreak + 4)
      return _warn(context, 'Пара слишком короткая для перерыва');
    final bs = slot.start + (slot.minutes - _defaultBreak) ~/ 2;
    store.setBellProfile(
      bellKey,
      p.withSlot(
        n,
        BellSlot(
          start: slot.start,
          end: slot.end,
          breakStart: bs,
          breakEnd: bs + _defaultBreak,
        ),
      ),
    );
  }

  void _delete(BuildContext context, AppStore store, BellProfile p) {
    final messenger = ScaffoldMessenger.of(context);
    final key = bellKey;
    Haptics.light();
    store.setBellProfile(key, p.withSlot(n, null));
    Navigator.of(context).pop();
    showUndo(
      messenger,
      '$n-я пара удалена',
      () => store.setBellProfile(key, p),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final tt = context.tt;
    final p = store.settings.bell(bellKey);
    final s = p[n];
    if (s == null) {
      return SheetScaffold(
        title: '$n-я пара',
        fill: true,
        subtitle: 'Пара удалена',
        footer: FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(),
          icon: const Icon(Icons.check_rounded),
          label: const Text('Готово'),
        ),
        children: const [SizedBox(height: 8)],
      );
    }
    return SheetScaffold(
      title: '$n-я пара',
      fill: true,
      subtitle: '${bellTitle(bellKey)} · ${spanText(s.minutes)}',
      leading: SettingsBadge(
        icon: Icons.schedule_rounded,
        size: 52,
        tone: Tone(cs.primaryContainer, cs.onPrimaryContainer),
      ),
      trailing: IconButton(
        tooltip: 'Удалить пару',
        icon: Icon(
          Icons.delete_outline_rounded,
          color: iconTone(context.cs).fg,
        ),
        onPressed: () => _delete(context, store, p),
      ),
      footer: FilledButton.icon(
        onPressed: () => Navigator.of(context).pop(),
        icon: const Icon(Icons.check_rounded),
        label: const Text('Готово'),
      ),
      children: [
        const SizedBox(height: 4),
        _PairField(
          label: 'Начало',
          icon: Icons.login_rounded,
          value: fmtMin(s.start),
          onTap: () => _pickStart(context, store, p, s),
        ),
        const SizedBox(height: 8),
        _PairField(
          label: 'Конец',
          icon: Icons.logout_rounded,
          value: fmtMin(s.end),
          onTap: () => _pickEnd(context, store, p, s),
        ),
        const SizedBox(height: 8),
        Material(
          color: cs.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(28),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _toggleBreak(context, store, p, s),
            child: Padding(
              padding: const JournalInsets.fromLTRB(16, 12, 8, 12),
              child: Row(
                children: [
                  Icon(
                    s.lunchInside
                        ? Icons.restaurant_outlined
                        : Icons.coffee_outlined,
                    color: cs.onSurfaceVariant,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Перерыв внутри пары',
                          style: tt.titleSmall?.copyWith(
                            fontWeight: JournalType.emphasis,
                          ),
                        ),
                        Text(
                          s.hasBreak
                              ? (s.lunchInside
                                    ? 'Обед внутри пары: ${halvesText(s)}'
                                    : 'Две половины: ${halvesText(s)}')
                              : 'Например, две половины по 45 минут',
                          style: tt.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  SettingsSwitch(
                    value: s.hasBreak,
                    onChanged: (_) => _toggleBreak(context, store, p, s),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (s.hasBreak) ...[
          const SizedBox(height: 12),
          _HalvesBar(slot: s),
          const SizedBox(height: 12),
          _PairField(
            label: s.lunchInside ? 'Обед с' : 'Перерыв с',
            icon: Icons.pause_circle_outline_rounded,
            value: fmtMin(s.breakStart!),
            onTap: () => _pickBreak(context, store, p, s, start: true),
          ),
          const SizedBox(height: 8),
          _PairField(
            label: s.lunchInside ? 'Обед до' : 'Перерыв до',
            icon: Icons.play_circle_outline_rounded,
            value: fmtMin(s.breakEnd!),
            onTap: () => _pickBreak(context, store, p, s, start: false),
          ),
        ],
        const SizedBox(height: 4),
      ],
    );
  }
}

/// Поле времени: вторичная подпись над крупным значением, выбор остаётся системным.
class _PairField extends StatelessWidget {
  const _PairField({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return Semantics(
      button: true,
      label: '$label: $value',
      onTap: onTap,
      excludeSemantics: true,
      child: Material(
        color: cs.surfaceContainer,
        borderRadius: BorderRadius.circular(28),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const JournalInsets.symmetric(horizontal: 20, vertical: 8),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Row(
                children: [
                  Icon(icon, size: 24, color: cs.onSurfaceVariant),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: context.tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          value,
                          style: context.tt.titleLarge?.copyWith(
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    Icons.edit_outlined,
                    size: 20,
                    color: cs.onSurfaceVariant,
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

/// Width ratios are animated from the live value, never by replacing or
/// scaling the entire row when the user changes a break.
typedef _HalvesRatios = ({double gap, double first});

class _HalvesTween extends Tween<_HalvesRatios> {
  _HalvesTween({required _HalvesRatios end}) : super(end: end);

  @override
  _HalvesRatios lerp(double t) => (
    gap: begin!.gap + (end!.gap - begin!.gap) * t,
    first: begin!.first + (end!.first - begin!.first) * t,
  );
}

/// Схема пары: первая половина, перерыв и вторая половина. Длины пропорциональны минутам,
/// но перерыв никогда не уже [_minGap], иначе значок в нём обрезается (перерыв в 5 минут).
class _HalvesBar extends StatelessWidget {
  const _HalvesBar({required this.slot});
  final BellSlot slot;

  static const double _minGap = 40;
  static const double _space = 3;
  static const double _height = 34;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final a = slot.firstHalf < 1 ? 1 : slot.firstHalf;
    final gap = slot.breakMinutes < 1 ? 1 : slot.breakMinutes;
    final b = slot.secondHalf < 1 ? 1 : slot.secondHalf;

    Widget block(double w, Color bg, Widget child) => Container(
      width: w,
      height: _height,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(20),
      ),
      child: child,
    );
    Widget half(double w, int minutes) => block(
      w,
      cs.surfaceContainerHigh,
      FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '$minutes',
          maxLines: 1,
          style: context.tt.titleMedium?.copyWith(color: cs.onSurface),
        ),
      ),
    );

    return Padding(
      padding: const JournalInsets.only(left: 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final free = (box.maxWidth - _space * 2)
              .clamp(0.0, double.infinity)
              .toDouble();
          return TweenAnimationBuilder<_HalvesRatios>(
            tween: _HalvesTween(
              end: (gap: gap / (a + gap + b), first: a / (a + b)),
            ),
            duration: context.motion(Motion.medium),
            curve: Motion.spatial,
            builder: (context, ratios, _) {
              // Spring overshoot may be expressive, but widths are always
              // nonnegative and their sum remains exactly the available width.
              final gapW = (free * ratios.gap)
                  .clamp(math.min(_minGap, free * .5), free * .5)
                  .toDouble();
              final rest = free - gapW;
              final wa = rest * ratios.first.clamp(0.0, 1.0).toDouble();
              final wb = rest - wa;
              return Row(
                children: [
                  half(wa, slot.firstHalf),
                  const SizedBox(width: _space),
                  SizedBox(
                    width: gapW,
                    child: Center(
                      child: SettingsBadge(
                        icon: slot.lunchInside
                            ? Icons.restaurant_outlined
                            : Icons.coffee_outlined,
                        size: math.min(_height, gapW),
                        tone: Tone(cs.primaryContainer, cs.onPrimaryContainer),
                      ),
                    ),
                  ),
                  const SizedBox(width: _space),
                  half(wb, slot.secondHalf),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

// ───────────────────────── автозаполнение ─────────────────────────

class _AutoFillSheet extends StatefulWidget {
  const _AutoFillSheet({required this.title, required this.onApply});
  final String title;
  final ValueChanged<BellPlan> onApply;
  @override
  State<_AutoFillSheet> createState() => _AutoFillSheetState();
}

class _AutoFillSheetState extends State<_AutoFillSheet> {
  int first = 8 * 60 + 30;
  int pair = 90;
  int brk = 10;
  int count = kMaxPairs;
  int lunchAfter = 0;
  int lunch = 30;
  int inner = 0;

  BellPlan get plan => BellPlan(
    firstStart: first,
    pairMinutes: pair,
    breakMinutes: brk,
    count: count,
    lunchAfter: lunchAfter >= count ? 0 : lunchAfter,
    lunchMinutes: lunch,
    innerBreak: inner,
  );

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final preview = generateBells(plan);
    final last = preview.slots.isEmpty
        ? null
        : preview.slots[(preview.slots.keys.toList()..sort()).last];
    final lunchOptions = [for (var n = 1; n < count; n++) n];
    return SheetScaffold(
      title: 'Автозаполнение',
      subtitle: widget.title,
      leading: IconBox(icon: Icons.auto_fix_high_rounded, size: 52),
      footer: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          icon: const Icon(Icons.check_rounded, size: 22),
          label: const Text('Заполнить'),
          onPressed: preview.slots.isEmpty ? null : () => widget.onApply(plan),
        ),
      ),
      children: [
        const SizedBox(height: 4),
        FieldTile(
          label: 'Начало 1-й пары',
          icon: Icons.wb_twilight_rounded,
          valueLabel: fmtMin(first),
          trailing: Icon(Icons.edit_outlined, color: cs.onSurfaceVariant),
          onTap: () async {
            final m = await pickMinutes(
              context,
              first,
              help: 'Начало 1-й пары',
            );
            if (mounted && m != null) setState(() => first = m);
          },
        ),
        const SizedBox(height: 8),
        _Stepper(
          label: 'Пар в день',
          value: count,
          min: 1,
          max: kMaxPairs,
          step: 1,
          suffix: '',
          onChanged: (v) => setState(() => count = v),
        ),
        _Stepper(
          label: 'Длительность пары',
          value: pair,
          min: 30,
          max: 180,
          step: 5,
          suffix: ' мин',
          onChanged: (v) => setState(() => pair = v),
        ),
        _Stepper(
          label: 'Перерыв между парами',
          value: brk,
          min: 0,
          max: 60,
          step: 5,
          suffix: ' мин',
          onChanged: (v) => setState(() => brk = v),
        ),
        _Stepper(
          label: 'Перерыв внутри пары',
          zeroLabel: 'нет',
          value: inner,
          min: 0,
          max: 20,
          step: 5,
          suffix: ' мин',
          onChanged: (v) => setState(() => inner = v),
        ),
        const SizedBox(height: 8),
        SelectField<int>(
          label: 'Обед',
          icon: Icons.restaurant_rounded,
          value: lunchAfter >= count ? 0 : lunchAfter,
          valueLabel: (lunchAfter == 0 || lunchAfter >= count)
              ? 'Без обеда'
              : 'После $lunchAfter-й пары',
          sheetTitle: 'Перерыв на обед',
          options: [
            const MenuOption(0, 'Без обеда', icon: Icons.block_rounded),
            for (final n in lunchOptions)
              MenuOption(n, 'После $n-й пары', icon: Icons.restaurant_rounded),
          ],
          onSelected: (v) => setState(() => lunchAfter = v),
        ),
        Smooth(
          child: (lunchAfter > 0 && lunchAfter < count)
              ? Padding(
                  key: const ValueKey('lunch'),
                  padding: const JournalInsets.only(top: 8),
                  child: _Stepper(
                    label: 'Длительность обеда',
                    value: lunch,
                    min: 10,
                    max: 120,
                    step: 5,
                    suffix: ' мин',
                    onChanged: (v) => setState(() => lunch = v),
                  ),
                )
              : const SizedBox.shrink(key: ValueKey('lunch-none')),
        ),
        Padding(
          padding: const JournalInsets.fromLTRB(4, 14, 4, 4),
          child: Text(
            last == null
                ? 'Слишком поздно: пары не помещаются в сутки.'
                : 'Получится: 1-я пара в ${fmtMin(preview.slots[1]!.start)}, ${preview.slots.length}-я заканчивается в ${fmtMin(last.end)}.'
                      '${preview.slots[1]!.hasBreak ? ' Пара: ${halvesText(preview.slots[1]!)}.' : ''}',
            style: context.tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
        Padding(
          padding: const JournalInsets.fromLTRB(4, 4, 4, 0),
          child: Text(
            'Дальше любое время можно поправить вручную.',
            style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      ],
    );
  }
}

/// Строка со значением и кнопками «минус / плюс».
class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.step,
    required this.suffix,
    required this.onChanged,
    this.zeroLabel,
  });
  final String label;
  final int value;
  final int min;
  final int max;
  final int step;
  final String suffix;
  final ValueChanged<int> onChanged;

  /// Что показывать вместо нуля (например, «нет»).
  final String? zeroLabel;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final valueText = value == 0 && zeroLabel != null
        ? zeroLabel!
        : '$value$suffix';
    final name = Text(
      label,
      style: context.tt.bodyLarge?.copyWith(fontWeight: JournalType.emphasis),
    );
    Widget button(bool increase) => IconButton(
      tooltip: '${increase ? 'Увеличить' : 'Уменьшить'}: $label',
      icon: Icon(increase ? Icons.add_rounded : Icons.remove_rounded),
      onPressed: (increase ? value >= max : value <= min)
          ? null
          : () {
              Haptics.selection();
              onChanged(
                (value + (increase ? step : -step)).clamp(min, max).toInt(),
              );
            },
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        button(false),
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 64),
            child: Text(
              valueText,
              textAlign: TextAlign.center,
              style: context.tt.titleMedium?.copyWith(
                fontWeight: JournalType.heading,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ),
        button(true),
      ],
    );
    return Padding(
      padding: const JournalInsets.only(bottom: JournalLayout.itemGap),
      child: Material(
        color: cs.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(JournalLayout.shapeL),
        child: Padding(
          padding: const JournalInsets.fromLTRB(16, 8, 8, 8),
          child: LayoutBuilder(
            builder: (context, box) {
              final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
              if (box.maxWidth / scale < 280) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    name,
                    const SizedBox(height: 4),
                    Align(
                      alignment: AlignmentDirectional.centerEnd,
                      child: controls,
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: name),
                  const SizedBox(width: 8),
                  controls,
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
