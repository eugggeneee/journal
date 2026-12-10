import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/components/expressive.dart';
import '../kit/components/gesture_guide.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/selectors.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/sheet.dart';
import '../settings/bells_page.dart';
import '../settings/group_picker.dart';
import '../settings/theme_widgets.dart';

/// Пять шагов: знакомство, возможности, жесты, группа и стартовые настройки.
class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  static const _count = 5;
  static const _groupPage = 3;

  PageController _controller = PageController();
  int _page = 0;
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final store = StoreScope.of(context);
    // Восстановление копии может оставить пользователя без группы.
    if (store.onboarded || store.hasGroup) {
      _page = _groupPage;
      _controller.dispose();
      _controller = PageController(initialPage: _page);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _go(int index) {
    FocusManager.instance.primaryFocus?.unfocus();
    if (context.reduceMotion) {
      _controller.jumpToPage(index);
    } else {
      _controller.animateToPage(
        index,
        duration: Motion.page,
        curve: Motion.emphasized,
      );
    }
  }

  void _next() {
    Haptics.selection();
    if (_page == _count - 1) {
      unawaited(StoreScope.repoOf(context).prefetch(respectSetting: false));
      StoreScope.of(context).finishOnboarding();
    } else {
      _go(_page + 1);
    }
  }

  void _prev() {
    if (_page > 0) _go(_page - 1);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final canNext =
        _page < _groupPage ||
        (store.hasGroup && (store.onboarded || store.bellsReady));
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _prev();
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                children: [
                  Expanded(
                    child: PageView(
                      controller: _controller,
                      physics: const NeverScrollableScrollPhysics(),
                      onPageChanged: (i) => setState(() => _page = i),
                      children: [
                        _welcome(context),
                        _features(context),
                        _gestures(context),
                        _group(context, store),
                        _settings(context, store),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const JournalInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _StepWave(index: _page, count: _count),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            if (_page > 0) ...[
                              IconButton.filledTonal(
                                tooltip: 'Назад',
                                onPressed: _prev,
                                style: IconButton.styleFrom(
                                  minimumSize: const Size.square(56),
                                  backgroundColor: cs.surfaceContainerHigh,
                                  foregroundColor: cs.onSurface,
                                ),
                                icon: const Icon(Icons.arrow_back_rounded),
                              ),
                              const SizedBox(width: 12),
                            ],
                            Expanded(
                              child: FilledButton(
                                style: FilledButton.styleFrom(
                                  minimumSize: const Size(0, 56),
                                ),
                                onPressed: canNext ? _next : null,
                                child: Text(
                                  _page == _count - 1 ? 'Начать' : 'Продолжить',
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _screen({
    required Widget artwork,
    required String title,
    required String description,
    bool intro = false,
    List<Widget> children = const [],
  }) => LayoutBuilder(
    builder: (context, box) {
      final cs = context.cs;
      // Preserve room for controls on smaller screens and at large text scales.
      final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
      final height = (box.maxHeight * (largeText ? .36 : .58))
          .clamp(0, math.min(390.0, box.maxWidth))
          .toDouble();
      return ListView(
        padding: const JournalInsets.only(bottom: 12),
        children: [
          SizedBox(
            height: height,
            child: LayoutBuilder(
              builder: (context, artBox) => ClipRect(
                child: Center(
                  child: SizedBox(
                    width: math.min(artBox.maxWidth, artBox.maxHeight),
                    height: artBox.maxHeight,
                    child: artwork,
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: const JournalInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (intro) ...[
                  Text(
                    'Дневник студента МГТЭК',
                    style: context.tt.labelLarge?.copyWith(color: cs.primary),
                  ),
                  const SizedBox(height: 8),
                ],
                Semantics(
                  header: true,
                  child: Text(
                    title,
                    style:
                        (intro
                                ? context.tt.displayMedium
                                : context.tt.displaySmall)
                            ?.copyWith(color: cs.onSurface),
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  description,
                  style: context.tt.bodyLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                if (children.isNotEmpty) ...[
                  const SizedBox(height: 16),
                  ...children,
                ],
              ],
            ),
          ),
        ],
      );
    },
  );

  Widget _welcome(BuildContext context) => _screen(
    artwork: _EchoArtwork(
      form: JournalShape.softCookie,
      child: _BrandBell(active: _page == 0),
    ),
    intro: true,
    title: 'Journal',
    description: 'Расписание группы, отметки и пропуски — просто и красиво.',
    children: [
      const SizedBox(height: 32),
      Row(
        children: [
          Icon(
            Icons.verified_user_outlined,
            size: 16,
            color: context.cs.onSurfaceVariant,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Данные хранятся только на вашем устройстве',
              style: context.tt.bodySmall?.copyWith(
                color: context.cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    ],
  );

  static const _featureItems = [
    (
      Icons.calendar_today_rounded,
      'Расписание',
      'Расписание группы на любую дату. Загруженные дни доступны без интернета.',
    ),
    (
      Icons.star_outline_rounded,
      'Отметки',
      'Отметки по 10-балльной шкале и средний балл по каждому предмету.',
    ),
    (
      Icons.event_busy_outlined,
      'Пропуски',
      'Пропуск одним нажатием на пару или сразу на весь день.',
    ),
  ];

  Widget _features(BuildContext context) {
    final cs = context.cs;
    void showFeatures() => showAdaptiveSheet<void>(
      context,
      (_) => const SheetScaffold(
        title: 'Всё под рукой',
        children: [GuideRows(_featureItems, plain: true)],
      ),
    );
    return _screen(
      title: 'Всё под\nрукой',
      description: 'Расписание, отметки и пропуски — в одном месте, загруженные дни доступны без интернета.',
      artwork: _ArtworkAction(
        label: 'Подробнее: расписание, отметки и пропуски',
        onTap: showFeatures,
        child: LayoutBuilder(
          builder: (context, box) {
            final size = box.maxWidth;
            return Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  left: size * .02,
                  top: size * .18,
                  child: _ArtShape(
                    size: size * .62,
                    color: cs.primaryContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(size * .15),
                    ),
                    child: Icon(
                      _featureItems[0].$1,
                      color: cs.onPrimaryContainer,
                      size: size * .12,
                    ),
                  ),
                ),
                Positioned(
                  right: size * .02,
                  top: size * .07,
                  child: _ArtShape(
                    size: size * .51,
                    color: cs.primary,
                    shape: MaterialShapeBorder(
                      shape: MaterialShapes.cookie4Sided,
                    ),
                    child: Icon(
                      _featureItems[1].$1,
                      color: cs.onPrimary,
                      size: size * .12,
                    ),
                  ),
                ),
                Positioned(
                  right: size * .08,
                  bottom: size * .03,
                  child: _ArtShape(
                    size: size * .50,
                    color: cs.tertiaryContainer,
                    shape: MaterialShapeBorder(
                      shape: MaterialShapes.clover4Leaf,
                    ),
                    child: Icon(
                      _featureItems[2].$1,
                      color: cs.onTertiaryContainer,
                      size: size * .12,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _gestures(BuildContext context) => _screen(
    title: 'Жесты',
    description: 'Нажмите на пару, удержите, смахните влево или потяните вниз — приложение устроено под пальцы.',
    artwork: _ArtworkAction(
      label: 'Все жесты',
      onTap: () => showAdaptiveSheet<void>(
        context,
        (_) => const SheetScaffold(title: 'Жесты', children: [GestureGuide()]),
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final size = box.maxWidth;
          return Stack(
            alignment: Alignment.center,
            children: [
              for (final ratio in [.40, .60, .80, 1.0])
                DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: context.cs.primary, width: 2),
                  ),
                  child: SizedBox.square(dimension: size * ratio),
                ),
              _ArtShape(
                size: size * .33,
                color: context.cs.primary,
                shape: expressiveShape(JournalShape.cookie),
                child: Icon(
                  Icons.pan_tool_alt_outlined,
                  color: context.cs.onPrimary,
                  size: size * .115,
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  Widget _group(BuildContext context, AppStore store) {
    final cs = context.cs;
    final group = store.settings.group;
    final hasGroup = store.hasGroup;
    return _screen(
      title: 'Ваша\nгруппа',
      description:
          'Выберите группу из списка на сайте колледжа или введите её номер.',
      artwork: _EchoArtwork(
        form: JournalShape.softCookie,
        child: FractionallySizedBox(
          widthFactor: .77,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ExcludeSemantics(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    hasGroup ? group : '0000',
                    style: JournalType.countdown.copyWith(color: cs.primary),
                  ),
                ),
              ),
              FractionallySizedBox(
                widthFactor: .80,
                child: ExpressiveProgress(
                  value: 1,
                  color: cs.primary,
                  height: 14,
                ),
              ),
            ],
          ),
        ),
      ),
      children: [
        _SetupTile(
          icon: Icons.groups_outlined,
          title: hasGroup ? 'Группа $group' : 'Выбрать группу',
          subtitle: hasGroup
              ? 'Нажмите, чтобы сменить'
              : 'Нажмите, чтобы открыть список',
          onTap: () {
            Haptics.selection();
            showGroupSheet(
              context,
              selected: group,
              onSelected: (g) {
                Haptics.selection();
                store.setGroup(g);
              },
            );
          },
        ),
        // В макете показан первый выбор группы; настройка звонков по-прежнему
        // обязательна для нового пользователя и появляется, когда известна группа.
        if (hasGroup) ...[
          const SizedBox(height: 8),
          _SetupTile(
            icon: Icons.notifications_none_rounded,
            title: 'Время пар',
            subtitle:
                'Подтверждено ${store.settings.confirmedBells.length} из 3',
            trailing: store.bellsReady
                ? Icon(Icons.check_circle_rounded, color: cs.primary)
                : null,
            onTap: () {
              Haptics.selection();
              final next = kBellKeys.firstWhere(
                (key) => !store.settings.confirmedBells.contains(key),
                orElse: () => kBellWeek,
              );
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      BellsPage(setup: !store.onboarded, initialKey: next),
                ),
              );
            },
          ),
        ],
      ],
    );
  }

  Widget _settings(BuildContext context, AppStore store) {
    final cs = context.cs;
    return _screen(
      title: 'Под себя',
      description: 'Тема, цвет и поведение — потом всё меняется в настройках.',
      artwork: _ArtworkAction(
        label: 'Выбрать цвет темы',
        onTap: () => showThemeColorSheet(context),
        child: LayoutBuilder(
          builder: (context, box) {
            final size = box.maxWidth;
            Widget shape(
              double ratio,
              Color color,
              Alignment alignment, {
              Widget? child,
            }) => Align(
              alignment: alignment,
              child: _ArtShape(
                size: size * ratio,
                color: color,
                shape: expressiveShape(JournalShape.softCookie),
                child: child,
              ),
            );
            return Stack(
              children: [
                shape(.26, cs.secondary, const Alignment(-.98, .36)),
                shape(.31, cs.tertiary, const Alignment(-.53, -.21)),
                shape(
                  .32,
                  context.accents.mint.strong ?? context.accents.mint.fg,
                  const Alignment(.58, -.21),
                ),
                shape(
                  .27,
                  context.accents.sun.strong ?? context.accents.sun.fg,
                  const Alignment(.96, .33),
                ),
                shape(
                  .50,
                  cs.primary,
                  Alignment.center,
                  child: Icon(
                    Icons.check_rounded,
                    color: cs.onPrimary,
                    size: size * .15,
                  ),
                ),
              ],
            );
          },
        ),
      ),
      children: [
        const ThemeSelector(),
        const SizedBox(height: 8),
        _SetupTile(
          icon: Icons.tune_rounded,
          title: 'Цвет и поведение',
          subtitle: 'Палитра, виброотклик и автообновление',
          onTap: () => showAdaptiveSheet<void>(context, (sheetContext) {
            final settings = StoreScope.of(sheetContext).settings;
            return SheetScaffold(
              title: 'Цвет и поведение',
              children: [
                const ThemeColorField(),
                const SizedBox(height: 8),
                SettingsTile(
                  icon: Icons.vibration_rounded,
                  title: 'Виброотклик',
                  subtitle: 'Лёгкая вибрация при нажатиях и отметках',
                  trailing: SettingsSwitch(
                    value: settings.haptics,
                    onChanged: store.setHaptics,
                  ),
                ),
                SettingsTile(
                  icon: Icons.sync_rounded,
                  title: 'Автообновление',
                  subtitle: 'Подгружать расписание при запуске',
                  trailing: SettingsSwitch(
                    value: settings.autoRefresh,
                    onChanged: store.setAutoRefresh,
                  ),
                ),
              ],
            );
          }),
        ),
      ],
    );
  }
}

class _SetupTile extends StatelessWidget {
  const _SetupTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => SegmentCard(
    index: 0,
    count: 1,
    onTap: onTap,
    appear: false,
    child: JournalRow(
      leading: IconBox(icon: icon, tone: neutralTone(context)),
      title: title,
      subtitle: subtitle,
      trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
    ),
  );
}

class _ArtworkAction extends StatelessWidget {
  const _ArtworkAction({
    required this.label,
    required this.onTap,
    required this.child,
  });
  final String label;
  final VoidCallback onTap;
  final Widget child;

  @override
  Widget build(BuildContext context) => Semantics(
    key: ValueKey(label),
    button: true,
    label: label,
    child: Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: InkWell(onTap: onTap, child: child),
    ),
  );
}

class _EchoArtwork extends StatelessWidget {
  const _EchoArtwork({required this.form, required this.child});
  final JournalShape form;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final cs = context.cs;
      final size = box.biggest.shortestSide;
      return Stack(
        alignment: Alignment.center,
        children: [
          _ArtShape(
            size: size * .98,
            color: cs.primaryContainer,
            shape: expressiveShape(form),
          ),
          _ArtShape(
            size: size * .80,
            color: Color.alphaBlend(
              cs.primary.withValues(alpha: .10),
              cs.primaryContainer,
            ),
            shape: expressiveShape(form),
          ),
          _ArtShape(
            size: size * .64,
            color: Color.alphaBlend(
              cs.primary.withValues(alpha: .13),
              cs.primaryContainer,
            ),
            shape: expressiveShape(form),
          ),
          child,
        ],
      );
    },
  );
}

class _ArtShape extends StatelessWidget {
  const _ArtShape({
    required this.size,
    required this.color,
    required this.shape,
    this.child,
  });
  final double size;
  final Color color;
  final ShapeBorder shape;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: ShapeDecoration(color: color, shape: shape),
    child: child,
  );
}

class _StepWave extends StatelessWidget {
  const _StepWave({required this.index, required this.count});
  final int index;
  final int count;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Шаг ${index + 1} из $count',
    excludeSemantics: true,
    child: Padding(
      padding: const JournalInsets.only(left: 8),
      child: Row(
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0) const SizedBox(width: 8),
            if (i == index)
              SizedBox(
                width: 40,
                child: ExpressiveProgress(
                  value: 1,
                  color: context.cs.primary,
                  height: 12,
                ),
              )
            else
              DecoratedBox(
                decoration: BoxDecoration(
                  color: context.cs.outlineVariant,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox.square(dimension: 8),
              ),
          ],
        ],
      ),
    ),
  );
}

/// Сохраняет интерактивный колокольчик, используя оригинальный логотип из Penpot.
class _BrandBell extends StatefulWidget {
  const _BrandBell({required this.active});
  final bool active;

  @override
  State<_BrandBell> createState() => _BrandBellState();
}

class _BrandBellState extends State<_BrandBell>
    with SingleTickerProviderStateMixin {
  late final AnimationController _swing = AnimationController(vsync: this);

  void _play() {
    Haptics.selection();
    if (!widget.active || context.reduceMotion || Motion.level != 0) return;
    _swing.duration = Motion.ms(850);
    _swing.forward(from: 0);
  }

  @override
  void didUpdateWidget(_BrandBell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) _swing.reset();
  }

  @override
  void dispose() {
    _swing.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    widthFactor: .49,
    child: AspectRatio(
      aspectRatio: 1,
      child: Semantics(
        button: true,
        label: 'Позвонить в колокольчик',
        onTap: _play,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          excludeFromSemantics: true,
          onTap: _play,
          child: AnimatedBuilder(
            animation: _swing,
            builder: (_, child) {
              final t = _swing.value;
              return Transform.rotate(
                angle: .14 * math.sin(t * math.pi * 6) * (1 - t),
                child: child,
              );
            },
            child: Image.asset(
              'assets/icons/preview/brand-${context.isDark ? 'dark' : 'light'}.png',
              fit: BoxFit.contain,
              cacheWidth: 512,
              excludeFromSemantics: true,
            ),
          ),
        ),
      ),
    ),
  );
}
