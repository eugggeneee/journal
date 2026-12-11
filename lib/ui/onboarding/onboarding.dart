import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/selectors.dart';
import '../kit/inputs/settings_tiles.dart';
import '../kit/sheets/sheet.dart';
import '../settings/bells_page.dart';
import '../settings/group_picker.dart';
import '../settings/theme_widgets.dart';
import 'start_art.dart';
import 'start_progress.dart';

/// Знакомство, возможности, группа, оформление и предложение тура.
class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  static const _count = 5;
  static const _groupPage = 2;
  static const _lookPage = 3;
  static const _offerPage = 4;

  PageController _controller = PageController();
  int _page = 0;
  bool _initialized = false;
  bool _finishing = false;
  int? _destination;
  int _trip = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final immediate =
        context.reduceMotion || !TickerMode.valuesOf(context).enabled;
    if (_initialized) {
      final destination = _destination;
      if (immediate && destination != null && _controller.hasClients) {
        final trip = _trip;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted &&
              trip == _trip &&
              _destination == destination &&
              _controller.hasClients) {
            _controller.jumpToPage(destination);
            _destination = null;
          }
        });
      }
      return;
    }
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
    if (!_controller.hasClients || _destination == index) return;
    final trip = ++_trip;
    FocusManager.instance.primaryFocus?.unfocus();
    final duration = context.motion(Motion.page);
    if (duration == Duration.zero || !TickerMode.valuesOf(context).enabled) {
      _destination = null;
      _controller.jumpToPage(index);
    } else {
      _destination = index;
      final transition = _controller.animateToPage(
        index,
        duration: duration,
        curve: Motion.emphasized,
      );
      unawaited(
        transition.whenComplete(() {
          if (mounted && trip == _trip && _destination == index) {
            _destination = null;
          }
        }),
      );
    }
  }

  void _next() {
    if (_page >= _offerPage || _destination != null) return;
    Haptics.selection();
    _go(_page + 1);
  }

  void _finish({required bool startTour}) {
    if (_finishing) return;
    _finishing = true;
    Haptics.selection();
    final store = StoreScope.of(context);
    unawaited(StoreScope.repoOf(context).prefetch(respectSetting: false));
    if (startTour) {
      store.requestTour();
    } else {
      store.setTourDone(true);
    }
    store.finishOnboarding();
  }

  void _prev() {
    // До середины перелистывания кнопка «назад» возвращает к ещё видимому
    // экрану; после середины — к предыдущему. Цель берётся от нового шага.
    final previous = (_destination ?? _page) - 1;
    if (previous >= 0) _go(previous);
  }

  Widget _back(BuildContext context, {double size = 56}) =>
      IconButton.filledTonal(
        tooltip: 'Назад',
        onPressed: _prev,
        style: IconButton.styleFrom(
          minimumSize: Size.square(size),
          backgroundColor: context.cs.surfaceContainerHigh,
          foregroundColor: context.cs.onSurface,
        ),
        icon: const Icon(Icons.arrow_back_rounded),
      );

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final canNext =
        _page < _groupPage ||
        (store.hasGroup && (store.onboarded || store.bellsReady));
    final offer = _page == _offerPage;
    final footerButton = FilledButton.styleFrom(minimumSize: const Size(0, 56));
    return PopScope(
      canPop: _page == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _prev();
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        // В самом онбординге нет полей ввода. Клавиатуру учитывает
        // шторка поиска, а экран под ней не сжимает закреплённые действия.
        resizeToAvoidBottomInset: false,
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
                        _group(context, store),
                        _look(context, store),
                        _offer(context),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const JournalInsets.fromLTRB(16, 8, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (_page == 0) ...[
                          _privacyNotice(context),
                          const SizedBox(height: 12),
                        ],
                        StartProgress(index: _page, count: _count),
                        SizedBox(height: offer ? 20 : 16),
                        if (offer) ...[
                          FilledButton.tonal(
                            style: footerButton,
                            onPressed: () => _finish(startTour: false),
                            child: const Text(
                              'Сразу в приложение',
                              textAlign: TextAlign.center,
                            ),
                          ),
                          const SizedBox(height: 16),
                          FilledButton.icon(
                            style: footerButton,
                            onPressed: () => _finish(startTour: true),
                            icon: const Icon(Icons.explore_outlined),
                            label: const Text(
                              'Показать приложение',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ] else
                          Row(
                            children: [
                              if (_page > 0) ...[
                                _back(context),
                                const SizedBox(width: 12),
                              ],
                              Expanded(
                                child: FilledButton(
                                  style: footerButton,
                                  onPressed: canNext ? _next : null,
                                  child: const Text('Продолжить'),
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
    bool offer = false,
    bool interactiveArtwork = false,
    String? eyebrow,
    List<Widget> children = const [],
  }) => LayoutBuilder(
    builder: (context, box) {
      final cs = context.cs;
      // Preserve room for controls on smaller screens and at large text scales.
      final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
      final available = box.maxHeight * (largeText ? .36 : .58);
      final maxArt = intro ? 390.0 : (offer ? 320.0 : 344.0);
      final minArt = interactiveArtwork ? 148.0 : (offer ? 64.0 : 0.0);
      final height = math.max(minArt, math.min(available, maxArt));
      final titleWidget = Text(
        title,
        style: (intro ? context.tt.displayLarge : context.tt.displaySmall)
            ?.copyWith(
              color: cs.onSurface,
              fontSize: intro
                  ? math.min(84.0, box.maxWidth * .21)
                  : (offer
                        ? ((box.maxWidth - 48) / 8).clamp(24.0, 44.0)
                        : null),
              fontWeight: intro ? FontWeight.w900 : FontWeight.w800,
              height: 1.02,
            ),
      );
      return ListView(
        padding: const JournalInsets.only(bottom: 12),
        children: [
          SizedBox(
            height: height,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Padding(
                  padding: const JournalInsets.symmetric(horizontal: 16),
                  child: Center(child: artwork),
                ),
                if (offer)
                  PositionedDirectional(
                    top: 8,
                    start: 16,
                    child: _back(context, size: 48),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const JournalInsets.fromLTRB(24, 16, 24, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (eyebrow != null) ...[
                  Text(
                    eyebrow,
                    style: context.tt.labelLarge?.copyWith(color: cs.primary),
                  ),
                  const SizedBox(height: 8),
                ],
                Semantics(
                  header: true,
                  child: intro
                      ? FittedBox(
                          alignment: AlignmentDirectional.centerStart,
                          fit: BoxFit.scaleDown,
                          child: titleWidget,
                        )
                      : titleWidget,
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
    artwork: StartArt(scene: StartScene.welcome, active: _page == 0),
    eyebrow: 'Дневник студента МГТЭК',
    intro: true,
    interactiveArtwork: true,
    title: 'Journal',
    description: 'Расписание, отметки и пропуски — в одном месте.',
  );

  Widget _privacyNotice(BuildContext context) => Padding(
    padding: const JournalInsets.symmetric(horizontal: 8),
    child: Row(
      children: [
        Icon(
          Icons.verified_user_outlined,
          size: 16,
          color: context.cs.onSurfaceVariant,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Данные остаются на вашем устройстве',
            style: context.tt.bodySmall?.copyWith(
              color: context.cs.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );

  Widget _features(BuildContext context) => _screen(
    title: 'Всё для\nучёбы',
    description:
        'Расписание на любой день, отметки со средним баллом и учёт пропусков.',
    artwork: StartArt(scene: StartScene.features, active: _page == 1),
    children: [
      Align(
        alignment: AlignmentDirectional.centerStart,
        child: DecoratedBox(
          decoration: ShapeDecoration(
            color: context.cs.secondaryContainer,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(JournalLayout.shapeL),
            ),
          ),
          child: Padding(
            padding: const JournalInsets.fromLTRB(12, 8, 12, 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.offline_bolt_outlined,
                  size: 18,
                  color: context.cs.onSecondaryContainer,
                ),
                const SizedBox(width: 8),
                Flexible(
                  child: Text(
                    'Открывайте загруженные дни без интернета',
                    style: context.tt.labelMedium?.copyWith(
                      color: context.cs.onSecondaryContainer,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  Widget _group(BuildContext context, AppStore store) {
    final cs = context.cs;
    final group = store.settings.group;
    final hasGroup = store.hasGroup;
    return LayoutBuilder(
      builder: (context, limits) {
        final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
        final compact =
            limits.maxHeight < 180 + 90 * scale ||
            limits.maxWidth / scale < 210;
        // Низкий экран в альбомной ориентации: два обычных ряда
        // не помещаются из-за крупных подписей и системных полей.
        final shortLandscape =
            limits.maxHeight < 170 &&
            limits.maxWidth >= 400 &&
            limits.maxWidth < 440;
        final sideBySide =
            compact && (limits.maxWidth >= 440 || shortLandscape);
        final actions = [
          _SetupTile(
            key: const ValueKey('start-group-picker'),
            icon: Icons.groups_outlined,
            title: hasGroup ? 'Группа $group' : 'Выбрать группу',
            subtitle: hasGroup ? 'Изменить' : 'Откроется список',
            compact: compact,
            shortSideBySide: shortLandscape,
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
          _SetupTile(
            key: const ValueKey('start-bell-times'),
            icon: Icons.notifications_none_rounded,
            title: 'Время пар',
            subtitle: hasGroup
                ? 'Подтверждено ${store.settings.confirmedBells.length} из 3'
                : 'Сначала выберите группу',
            compact: compact,
            shortSideBySide: shortLandscape,
            trailing: !hasGroup
                ? Icon(Icons.lock_outline_rounded, color: cs.onSurfaceVariant)
                : store.bellsReady
                ? Icon(Icons.check_circle_rounded, color: cs.primary)
                : null,
            onTap: !hasGroup
                ? null
                : () {
                    Haptics.selection();
                    final next = kBellKeys.firstWhere(
                      (key) => !store.settings.confirmedBells.contains(key),
                      orElse: () => kBellWeek,
                    );
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => BellsPage(
                          setup: !store.onboarded,
                          initialKey: next,
                        ),
                      ),
                    );
                  },
          ),
        ];
        return Padding(
          padding: const JournalInsets.fromLTRB(24, 0, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _GroupIntroduction(active: _page == _groupPage)),
              if (sideBySide)
                Row(
                  children: [
                    Expanded(child: actions[0]),
                    const SizedBox(width: 8),
                    Expanded(child: actions[1]),
                  ],
                )
              else ...[
                for (final (i, action) in actions.indexed) ...[
                  if (i > 0) const SizedBox(height: 8),
                  action,
                ],
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _look(BuildContext context, AppStore store) {
    return _screen(
      title: 'Оформление',
      interactiveArtwork: true,
      description:
          'Выберите тему и цвет. Всё можно изменить позже в настройках.',
      artwork: StartArt(
        scene: StartScene.appearance,
        active: _page == _lookPage,
        onOpenPalette: () => showThemeColorSheet(context),
      ),
      children: [
        const ThemeSelector(showIcons: false, minimumHeight: 52),
        const SizedBox(height: 8),
        _SetupTile(
          icon: Icons.tune_rounded,
          title: 'Цвет и поведение',
          subtitle: 'Палитра, вибрация, автообновление',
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

  Widget _offer(BuildContext context) => _screen(
    title: 'Короткий тур\nпо приложению',
    description:
        'Покажем главное прямо на экранах: ход дня и расписание. Около минуты.',
    eyebrow: 'Всё готово',
    artwork: StartArt(scene: StartScene.offer, active: _page == _offerPage),
    offer: true,
  );
}

/// Действия получают место первыми. Только заголовок и иллюстрация
/// приспосабливаются к остатку, поэтому кнопки не уходят под прокрутку.
class _GroupIntroduction extends StatelessWidget {
  const _GroupIntroduction({required this.active});

  final bool active;

  static const _description =
      'Выберите группу из списка колледжа, затем подтвердите время пар.';

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, limits) {
      final scaler = MediaQuery.textScalerOf(context);
      final direction = Directionality.of(context);
      double height(String text, TextStyle? style) {
        final painter = TextPainter(
          text: TextSpan(text: text, style: style),
          textScaler: scaler,
          textDirection: direction,
        )..layout(maxWidth: limits.maxWidth);
        final result = painter.height;
        painter.dispose();
        return result;
      }

      final cs = context.cs;
      final descriptionStyle = context.tt.bodyLarge?.copyWith(
        color: cs.onSurfaceVariant,
      );
      final displayStyle = context.tt.displaySmall?.copyWith(
        color: cs.onSurface,
        fontWeight: FontWeight.w800,
        height: 1.02,
      );
      final compactStyle = context.tt.titleLarge?.copyWith(
        color: cs.onSurface,
        fontWeight: FontWeight.w800,
      );
      final descHeight = height(_description, descriptionStyle);
      const displayTitle = 'Ваша\nгруппа';
      const shortTitle = 'Ваша группа';
      final showDisplay =
          limits.maxHeight >=
          height(displayTitle, displayStyle) + descHeight + 58;
      final title = showDisplay ? displayTitle : shortTitle;
      final style = showDisplay ? displayStyle : compactStyle;
      final headerHeight = height(title, style);
      if (limits.maxHeight < headerHeight + 8) {
        return const SizedBox.shrink();
      }
      final showDescription =
          limits.maxHeight >= headerHeight + descHeight + 28;
      final showArtwork =
          limits.maxHeight >=
          headerHeight + (showDescription ? descHeight : 0) + 104;

      final text = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(header: true, child: Text(title, style: style)),
          if (showDescription) ...[
            const SizedBox(height: 12),
            Text(_description, style: descriptionStyle),
          ],
          const SizedBox(height: 8),
        ],
      );
      // Даже если у платформенного шрифта больше метрики, чем при оценке,
      // текст не отнимает место у действий и не создаёт новую прокрутку.
      final boundedText = FittedBox(
        alignment: AlignmentDirectional.bottomStart,
        fit: BoxFit.scaleDown,
        child: SizedBox(width: limits.maxWidth, child: text),
      );
      if (!showArtwork) return boundedText;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 344),
                child: StartArt(scene: StartScene.group, active: active),
              ),
            ),
          ),
          SizedBox(
            height: math.min(
              limits.maxHeight,
              headerHeight + (showDescription ? descHeight + 12 : 0) + 8,
            ),
            child: boundedText,
          ),
        ],
      );
    },
  );
}

class _SetupTile extends StatelessWidget {
  const _SetupTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.trailing,
    this.compact = false,
    this.shortSideBySide = false,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool compact;
  final bool shortSideBySide;

  Widget _shortLabel(BuildContext context) {
    final separator = title.indexOf(' ');
    final lines = separator == -1
        ? title
        : '${title.substring(0, separator)}\n${title.substring(separator + 1)}';
    final style = context.tt.titleSmall?.copyWith(
      fontWeight: JournalType.emphasis,
      height: 1.15,
      color: onTap == null ? context.cs.onSurfaceVariant : context.cs.onSurface,
    );
    return SizedBox(
      height: 88,
      child: Padding(
        padding: const JournalInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(lines, style: style, textAlign: TextAlign.center),
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 6), trailing!],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SegmentCard(
    index: 0,
    count: 1,
    onTap: onTap,
    appear: false,
    child: Semantics(
      enabled: onTap != null,
      hint: compact ? subtitle : null,
      label: shortSideBySide ? title : null,
      excludeSemantics: shortSideBySide,
      child: shortSideBySide
          ? _shortLabel(context)
          : JournalRow(
              compact: compact,
              padding: compact
                  ? const JournalInsets.symmetric(horizontal: 12, vertical: 8)
                  : JournalLayout.rowPadding,
              leading: IconBox(icon: icon, tone: neutralTone(context)),
              title: title,
              subtitle: compact ? null : subtitle,
              trailing: trailing ?? const Icon(Icons.chevron_right_rounded),
            ),
    ),
  );
}
