import 'package:material_ui/material_ui.dart';

import '../../core/app_icons.dart';
import '../../core/haptics.dart';
import '../../core/palette.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/physical_motion.dart';
import '../kit/components/feedback.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/sheet.dart';
import '../theme/app_theme.dart';
import 'settings_group.dart';

/// Образец выбора: контур и галочка дополняют цвет.
class PaletteSwatch extends StatelessWidget {
  const PaletteSwatch({
    super.key,
    required this.scheme,
    required this.selected,
  });
  final ColorScheme scheme;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    return _ChoiceFlight(
      selected: selected,
      child: Icon(Icons.check_rounded, color: scheme.onPrimary, size: 22),
      builder: (context, amount, velocity, check) {
        final ink = amount.clamp(0.0, 1.0);
        final side = ink == 0
            ? BorderSide.none
            : BorderSide(
                color: scheme.onSurface.withValues(alpha: ink),
                width: 2 * ink,
              );
        final rest = MaterialShapeBorder(
          shape: MaterialShapes.cookie9Sided,
          side: side,
        );
        // Soften the nine shoulders as the selection crosses, then restore
        // the Journal silhouette. No rotation or resizing of the check.
        final pulse = ink * (1 - ink);
        final form = pulse == 0 || MotionPolicy.levelOf(context) != 0
            ? rest
            : ShapeBorder.lerp(
                rest,
                MaterialShapeBorder(shape: MaterialShapes.circle, side: side),
                16 * pulse * pulse,
              )!;
        return DecoratedBox(
          decoration: ShapeDecoration(color: scheme.primary, shape: form),
          child: Center(child: _choiceMark(amount, velocity, check!)),
        );
      },
    );
  }
}

/// Одна физическая координата у ободка и галочки; надпись и область
/// нажатия не меняют места. Объявление выбранного состояния не ждёт анимацию.
class _ChoiceFlight extends StatelessWidget {
  const _ChoiceFlight({
    required this.selected,
    required this.builder,
    this.child,
  });
  final bool selected;
  final MotionSampleBuilder builder;
  final Widget? child;

  @override
  Widget build(BuildContext context) => MotionValue.sampled(
    target: selected ? 1 : 0,
    speed: MotionSpeed.fast,
    builder: builder,
    child: child,
  );
}

Widget _choiceMark(double value, double velocity, Widget mark) {
  final ink = value.clamp(0.0, 1.0);
  if (ink == 0) return const SizedBox.shrink();
  if (value == 1 && velocity == 0) return mark;
  final strain = (velocity * .004).clamp(-.035, .035);
  final scale = .72 + .28 * value.clamp(0.0, 1.10);
  return Opacity(
    opacity: ink,
    child: Transform.scale(
      scaleX: scale * (1 - strain),
      scaleY: scale * (1 + strain),
      transformHitTests: false,
      child: mark,
    ),
  );
}

class _ChoiceItem {
  const _ChoiceItem({
    required this.label,
    required this.visual,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Widget visual;
  final bool selected;
  final VoidCallback onTap;
}

/// Сетка вариантов с подписями; выбранный обводится и помечается галочкой.
class _ChoiceGrid extends StatelessWidget {
  const _ChoiceGrid({required this.items, required this.round});
  final List<_ChoiceItem> items;
  final bool round;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
      // Ширина ячейки зависит от кегля подписи, а не только от устройства.
      final cols = (box.maxWidth / (72 * scale)).floor().clamp(1, 6);
      final w = box.maxWidth / cols;
      return Wrap(
        runSpacing: JournalLayout.itemGap,
        children: [
          for (final it in items)
            SizedBox(
              key: ValueKey(it.label),
              width: w.floorToDouble(),
              child: _ChoiceTile(item: it, round: round),
            ),
        ],
      );
    },
  );
}

class _ChoiceTile extends StatelessWidget {
  const _ChoiceTile({required this.item, required this.round});
  final _ChoiceItem item;
  final bool round;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final sel = item.selected;
    return Semantics(
      button: true,
      selected: sel,
      label: item.label,
      excludeSemantics: true,
      onTap: item.onTap,
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Haptics.selection();
          item.onTap();
        },
        child: Padding(
          padding: const JournalInsets.symmetric(vertical: 8, horizontal: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 56),
                child: AspectRatio(
                  aspectRatio: 1,
                  child: round
                      ? item.visual
                      : _ChoiceFlight(
                          selected: sel,
                          child: item.visual,
                          builder: (context, amount, velocity, visual) {
                            final ink = amount.clamp(0.0, 1.0);
                            return Stack(
                              alignment: Alignment.center,
                              clipBehavior: Clip.none,
                              fit: StackFit.expand,
                              children: [
                                visual!,
                                if (ink > 0) ...[
                                  DecoratedBox(
                                    decoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(16),
                                      border: Border.all(
                                        color: cs.primary.withValues(
                                          alpha: ink,
                                        ),
                                        width: 2 * ink,
                                      ),
                                    ),
                                  ),
                                  PositionedDirectional(
                                    end: -2,
                                    bottom: -2,
                                    child: _choiceMark(
                                      amount,
                                      velocity,
                                      DecoratedBox(
                                        decoration: BoxDecoration(
                                          color: cs.primary,
                                          shape: BoxShape.circle,
                                          border: Border.all(
                                            color: cs.surface,
                                            width: 2,
                                          ),
                                        ),
                                        child: Icon(
                                          Icons.check_rounded,
                                          color: cs.onPrimary,
                                          size: 16,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            );
                          },
                        ),
                ),
              ),
              const SizedBox(height: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 32),
                child: Text(
                  item.label,
                  textAlign: TextAlign.center,
                  style: (sel ? context.tt.labelMedium : context.tt.bodySmall)
                      ?.copyWith(
                        color: sel ? cs.onSurface : cs.onSurfaceVariant,
                      ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Яркость, которую выбрал пользователь: «светлая» и «тёмная» заданы жёстко, «как в системе» следует за телефоном.
/// Образцы цветов рисуются именно в ней, поэтому при выборе тёмной темы кружки тёмные, при светлой светлые,
/// и не ждут, пока тема доанимируется.
Brightness chosenBrightness(BuildContext context, int themeMode) =>
    switch (themeMode) {
      1 => Brightness.light,
      2 => Brightness.dark,
      _ => MediaQuery.platformBrightnessOf(context),
    };

/// Выбор цветовой темы. Тема меняется сразу, а цвета всего интерфейса плавно перетекают.
class ThemeColorGrid extends StatelessWidget {
  const ThemeColorGrid({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final brightness = chosenBrightness(context, store.settings.themeMode);
    final current = store.settings.themeColor;
    final select = store.setThemeColor;

    return ValueListenableBuilder<bool>(
      valueListenable: AppTheme.dynamicAvailable,
      builder: (context, hasDynamic, _) {
        // Без динамических цветов (iPhone, старый Android) «по обоям» совпадает со стандартной темой.
        final effective = (current == AppPalette.auto && !hasDynamic)
            ? AppPalette.standardId
            : current;
        final dyn = AppTheme.dynamicFor(brightness);
        return _ChoiceGrid(
          round: true,
          items: [
            if (hasDynamic && dyn != null)
              _ChoiceItem(
                label: 'По обоям',
                visual: PaletteSwatch(
                  scheme: dyn,
                  selected: effective == AppPalette.auto,
                ),
                selected: effective == AppPalette.auto,
                onTap: () => select(AppPalette.auto),
              ),
            for (final c in AppPalette.choices)
              _ChoiceItem(
                label: c.name,
                visual: PaletteSwatch(
                  scheme: AppPalette.scheme(c, brightness),
                  selected: effective == c.id,
                ),
                selected: effective == c.id,
                onTap: () => select(c.id),
              ),
          ],
        );
      },
    );
  }
}

/// Строка «Цвет темы»: образец текущей схемы и название. По нажатию открывается шторка с цветами.
class ThemeColorField extends StatelessWidget {
  const ThemeColorField({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return ValueListenableBuilder<bool>(
      valueListenable: AppTheme.dynamicAvailable,
      builder: (context, hasDynamic, _) => SegmentCard(
        index: 0,
        count: 1,
        onTap: () => showThemeColorSheet(context),
        child: BadgeRow(
          icon: Icons.palette_outlined,
          title: 'Цвет темы',
          subtitle: AppTheme.nameOf(
            store.settings.themeColor,
            hasDynamic: hasDynamic,
          ),
          trailing: Icon(
            Icons.expand_more_rounded,
            color: context.cs.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

/// Быстрые образцы. Полный каталог и «По обоям» доступны в шторке выше.
class ThemeQuickColors extends StatelessWidget {
  const ThemeQuickColors({super.key});

  static const _ids = ['default', 'mono', 'red', 'pink', 'purple', 'teal'];

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final brightness = chosenBrightness(context, store.settings.themeMode);
    return ValueListenableBuilder<bool>(
      valueListenable: AppTheme.dynamicAvailable,
      builder: (context, hasDynamic, _) {
        final current = store.settings.themeColor;
        final selected = current == AppPalette.auto && !hasDynamic
            ? AppPalette.standardId
            : current;
        return LayoutBuilder(
          builder: (context, box) {
            final canDistribute =
                box.maxWidth >= _ids.length * JournalLayout.touchTarget;
            final width = canDistribute
                ? box.maxWidth / _ids.length
                : JournalLayout.touchTarget;
            return SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final id in _ids)
                    Semantics(
                      button: true,
                      selected: id == selected,
                      child: SizedBox(
                        width: width,
                        height: 56,
                        child: Tooltip(
                          message: AppPalette.byId(id).name,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(16),
                            onTap: () {
                              Haptics.selection();
                              store.setThemeColor(id);
                            },
                            child: Center(
                              child: SizedBox.square(
                                dimension: 48,
                                child: PaletteSwatch(
                                  scheme: AppPalette.scheme(
                                    AppPalette.byId(id),
                                    brightness,
                                  ),
                                  selected: id == selected,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

/// Шторка выбора цвета: тема применяется сразу, шторка остаётся открытой, чтобы видеть результат.
Future<void> showThemeColorSheet(BuildContext context) =>
    showAdaptiveSheet<void>(
      context,
      (ctx) => SettingsDetailSheet(
        child: SheetScaffold(
          title: 'Цвет темы',
          subtitle: 'Применяется сразу ко всему приложению',
          leading: SettingsBadge(
            icon: Icons.palette_outlined,
            tone: Tone(ctx.cs.primaryContainer, ctx.cs.onPrimaryContainer),
          ),
          fill: true,
          footer: FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Готово'),
          ),
          children: const [ThemeColorGrid()],
        ),
      ),
    );

/// Живой макет приложения: рисуется цветами текущей темы, поэтому на глазах перекрашивается при выборе.
class ThemePreview extends StatelessWidget {
  const ThemePreview({super.key});

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return ExcludeSemantics(
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: cs.primaryContainer,
          borderRadius: SettingsHeroArtwork.radius,
        ),
        child: SettingsHeroArtwork(
          color: cs.primary,
          child: Padding(
            padding: const JournalInsets.all(20),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Container(
                constraints: const BoxConstraints(maxWidth: 188),
                padding: const JournalInsets.fromLTRB(12, 12, 12, 20),
                decoration: BoxDecoration(
                  color: cs.surface,
                  borderRadius: BorderRadius.circular(28),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Material(
                      shape: const StadiumBorder(),
                      color: cs.primary,
                      child: Padding(
                        padding: const JournalInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'Математика',
                            maxLines: 1,
                            style: context.tt.labelMedium?.copyWith(
                              color: cs.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _PreviewLine(color: cs.surfaceContainerHigh),
                    const SizedBox(height: 8),
                    FractionallySizedBox(
                      alignment: AlignmentDirectional.centerStart,
                      widthFactor: .74,
                      child: _PreviewLine(color: cs.surfaceContainerHigh),
                    ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewLine extends StatelessWidget {
  const _PreviewLine({required this.color});
  final Color color;
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    height: 8,
    child: DecoratedBox(
      decoration: ShapeDecoration(color: color, shape: const StadiumBorder()),
    ),
  );
}

/// Выбор значка приложения: у каждой темы свой значок. Строка открывает шторку со значками.
class AppIconSection extends StatefulWidget {
  const AppIconSection({super.key});
  @override
  State<AppIconSection> createState() => _AppIconSectionState();
}

class _AppIconSectionState extends State<AppIconSection> {
  ValueNotifier<String?> get _current => AppIcons.actual;
  final ValueNotifier<bool> _busy = ValueNotifier<bool>(false);
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _busy.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    await AppIcons.refresh();
    if (!mounted) return;
    setState(() => _loaded = true);
  }

  Future<void> _pick(String id) async {
    if (_busy.value || id == _current.value) return;
    final messenger = ScaffoldMessenger.of(context);
    final android = Theme.of(context).platform == TargetPlatform.android;

    _busy.value = true;
    final ok = await AppIcons.select(id);
    if (!mounted) return;
    _busy.value = false;
    if (!ok) {
      showProblem(messenger, 'Система не сменила значок. Попробуйте ещё раз.');
    } else if (android) {
      showNote(messenger, 'Значок обновится через пару секунд');
    }
  }

  void _open() {
    showAdaptiveSheet<void>(
      context,
      (ctx) => _AppIconSheet(current: _current, busy: _busy, onPick: _pick),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (!AppIcons.platformOk) return const SizedBox.shrink();
    final store = StoreScope.of(context);
    return SettingsGroup(
      'Значок приложения',
      children: [
        SegmentCard(
          index: 0,
          count: 2,
          onTap: () {
            Haptics.selection();
            store.setFollowThemeIcon(!store.settings.followThemeIcon);
          },
          child: SettingsTile(
            icon: Icons.palette_outlined,
            title: 'Значок в цвет темы',
            subtitle: 'Значок приложения меняется вместе с цветом',
            trailing: SettingsSwitch(
              value: store.settings.followThemeIcon,
              onChanged: store.setFollowThemeIcon,
            ),
          ),
        ),
        ValueListenableBuilder<String?>(
          valueListenable: _current,
          builder: (context, current, _) {
            final known = current != null && AppPalette.has(current);
            final String value;
            if (!_loaded) {
              value = '';
            } else if (current == null) {
              value = 'Недоступно в этой сборке';
            } else {
              value = known ? AppPalette.byId(current).name : 'Стандартный';
            }
            final enabled =
                !store.settings.followThemeIcon && _loaded && current != null;
            return SegmentCard(
              index: 1,
              count: 2,
              onTap: enabled ? _open : null,
              child: BadgeRow(
                title: 'Значок приложения',
                subtitle: value.isEmpty ? 'Загрузка…' : value,
                icon: Icons.apps_rounded,
                showChevron: enabled,
                trailing: enabled
                    ? Icon(
                        Icons.expand_more_rounded,
                        color: context.cs.onSurfaceVariant,
                      )
                    : null,
              ),
            );
          },
        ),
      ],
    );
  }
}

class _AppIconSheet extends StatelessWidget {
  const _AppIconSheet({
    required this.current,
    required this.busy,
    required this.onPick,
  });
  final ValueNotifier<String?> current;
  final ValueNotifier<bool> busy;
  final Future<void> Function(String id) onPick;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<String?>(
      valueListenable: current,
      builder: (context, cur, _) => ValueListenableBuilder<bool>(
        valueListenable: busy,
        builder: (context, isBusy, _) => SettingsDetailSheet(
          child: SheetScaffold(
            title: 'Значок приложения',
            subtitle: 'У каждой темы свой значок',
            leading: SettingsBadge(
              icon: Icons.palette_outlined,
              tone: Tone(
                context.cs.primaryContainer,
                context.cs.onPrimaryContainer,
              ),
            ),
            fill: true,
            footer: FilledButton.icon(
              onPressed: () => Navigator.of(context).pop(),
              icon: const Icon(Icons.check_rounded),
              label: const Text('Готово'),
            ),
            children: [
              IgnorePointer(
                ignoring: isBusy,
                child: _ChoiceGrid(
                  round: false,
                  items: [
                    for (final c in AppPalette.choices)
                      _ChoiceItem(
                        label: c.name,
                        selected: cur == c.id,
                        onTap: () => onPick(c.id),
                        visual: ClipRRect(
                          borderRadius: BorderRadius.circular(16),
                          child: Image.asset(
                            'assets/icons/preview/${c.id}.png',
                            fit: BoxFit.cover,
                            filterQuality: FilterQuality.medium,
                          ),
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
  }
}
