import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/reveal.dart';
import '../kit/components/feedback.dart';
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

/// Знакомство, работа с расписанием и записями, группа и оформление.
class OnboardingFlow extends StatefulWidget {
  const OnboardingFlow({super.key});

  @override
  State<OnboardingFlow> createState() => _OnboardingFlowState();
}

class _OnboardingFlowState extends State<OnboardingFlow> {
  static const _groupPage = 4;
  static const _lookPage = 5;
  static const _count = _lookPage + 1;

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
        context.reduceMotion ||
        MediaQuery.accessibleNavigationOf(context) ||
        !TickerMode.valuesOf(context).enabled;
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
            setState(() => _destination = null);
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
    if (duration == Duration.zero ||
        MediaQuery.accessibleNavigationOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _destination = null;
      _controller.jumpToPage(index);
    } else {
      setState(() => _destination = index);
      final transition = _controller.animateToPage(
        index,
        duration: duration,
        curve: MotionPolicy.levelOf(context) == 0
            ? Motion.onboardingCurve
            : Motion.standard,
      );
      unawaited(
        transition.whenComplete(() {
          if (mounted && trip == _trip && _destination == index) {
            setState(() => _destination = null);
          }
        }),
      );
    }
  }

  // Запускаем рисунок при входе в кадр. onPageChanged приходит лишь
  // в середине пути, когда часть иллюстрации уже видна.
  bool _inFlight(int index) => _page == index || _destination == index;

  void _selectGroup(AppStore store) {
    Haptics.selection();
    showGroupSheet(
      context,
      selected: store.settings.group,
      onSelected: store.setGroup,
    );
  }

  void _selectBells(AppStore store) {
    Haptics.selection();
    final next = kBellKeys.firstWhere(
      (key) => !store.settings.confirmedBells.contains(key),
      orElse: () => kBellWeek,
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BellsPage(setup: !store.onboarded, initialKey: next),
      ),
    );
  }

  void _next() {
    if (_destination != null) return;
    if (_page == _lookPage) {
      _finish();
      return;
    }
    if (_page == _groupPage) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
    }
    Haptics.selection();
    _go(_page + 1);
  }

  void _finish() {
    if (_finishing) return;
    _finishing = true;
    Haptics.selection();
    final store = StoreScope.of(context);
    unawaited(StoreScope.repoOf(context).prefetch(respectSetting: false));
    store.finishOnboarding();
  }

  void _prev() {
    // До середины перелистывания кнопка «назад» возвращает к ещё видимому
    // экрану; после середины — к предыдущему. Цель берётся от нового шага.
    final previous = (_destination ?? _page) - 1;
    if (previous >= 0) _go(previous);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final cs = context.cs;
    final canNext =
        _page < _groupPage ||
        (store.hasGroup && (store.onboarded || store.bellsReady));

    return PopScope(
      canPop: _page == 0 && _destination == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _prev();
      },
      child: Scaffold(
        backgroundColor: cs.surface,
        // В самом онбординге нет полей ввода. Клавиатуру учитывает
        // шторка поиска, а экран под ней не сжимает закреплённые действия.
        resizeToAvoidBottomInset: false,
        body: SafeArea(
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: PageView(
                controller: _controller,
                physics: const NeverScrollableScrollPhysics(),
                onPageChanged: (i) => setState(() => _page = i),
                children: [
                  _welcome(context),
                  _features(context),
                  _scheduleIntro(),
                  _recordsIntro(),
                  _aboveMessage(_group(context, store)),
                  _look(context, store),
                ],
              ),
            ),
          ),
        ),
        // Scaffold reserves this height before positioning floating messages.
        bottomNavigationBar: SafeArea(
          top: false,
          maintainBottomViewPadding: true,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Padding(
                padding: const JournalInsets.fromLTRB(16, 8, 16, 16),
                child: StartStep(
                  index: _page,
                  count: _count,
                  child: _StartFooter(
                    controller: _controller,
                    page: _page,
                    notice: _privacyNotice(context),
                    onBack: _prev,
                    onPressed: canNext
                        ? _next
                        : !store.hasGroup
                        ? () => _selectGroup(store)
                        : () => _selectBells(store),
                    label: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        !canNext
                            ? (store.hasGroup
                                  ? 'Настроить звонки'
                                  : 'Выбрать группу')
                            : _page == _lookPage
                            ? 'Открыть Journal'
                            : 'Продолжить',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ),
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
    bool interactiveArtwork = false,
    bool compactArt = false,
    String? eyebrow,
    List<Widget> children = const [],
  }) => LayoutBuilder(
    builder: (context, box) {
      final cs = context.cs;
      // Preserve room for controls on smaller screens and at large text scales.
      final largeText = MediaQuery.textScalerOf(context).scale(16) > 22;
      final available =
          box.maxHeight *
          (compactArt ? (largeText ? .28 : .40) : (largeText ? .36 : .58));
      final maxArt = intro ? 390.0 : (compactArt ? 294.0 : 344.0);
      final minArt = interactiveArtwork ? 148.0 : 0.0;
      final height = math.max(minArt, math.min(available, maxArt));
      final titleWidget = Text(
        title,
        style: (intro ? context.tt.displayLarge : context.tt.displaySmall)
            ?.copyWith(
              color: cs.onSurface,
              fontSize: intro ? math.min(84.0, box.maxWidth * .21) : null,
              fontWeight: intro ? FontWeight.w900 : FontWeight.w800,
              height: 1.02,
            ),
      );
      return ListView(
        padding: const JournalInsets.only(bottom: 12),
        children: [
          SizedBox(
            height: height,
            child: Padding(
              padding: const JournalInsets.symmetric(horizontal: 16),
              child: Center(child: artwork),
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
    artwork: StartArt(scene: StartScene.welcome, active: _inFlight(0)),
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
    artwork: StartArt(scene: StartScene.features, active: _inFlight(1)),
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

  Widget _scheduleIntro() => _screen(
    eyebrow: 'Расписание',
    title: 'День под рукой',
    description: 'На главной видно текущую пару и время до следующего события.',
    compactArt: true,
    artwork: StartArt(scene: StartScene.schedule, active: _inFlight(2)),
    children: const [
      _StartTip(
        icon: Icons.date_range_rounded,
        title: 'Листайте дни',
        body: 'Выбирайте дату в ленте или свайпайте по расписанию.',
      ),
      SizedBox(height: 4),
      _StartTip(
        icon: Icons.touch_app_outlined,
        title: 'Открывайте пары',
        body: 'Нажмите на пару для деталей. Потяните список вниз, чтобы обновить его.',
        accent: true,
      ),
    ],
  );

  Widget _recordsIntro() => _screen(
    eyebrow: 'Личный журнал',
    title: 'Ведите свои записи',
    description:
        'Добавляйте отметки и пропуски во вкладках или прямо из расписания.',
    compactArt: true,
    artwork: StartArt(scene: StartScene.records, active: _inFlight(3)),
    children: const [
      _StartTip(
        icon: Icons.star_outline_rounded,
        title: 'Отметки и пропуски',
        body: 'Смотрите средний балл по предметам и количество пропущенных часов.',
      ),
      SizedBox(height: 4),
      _StartTip(
        icon: Icons.task_alt_rounded,
        title: 'Задания и пометки',
        body: 'На главной добавляйте задания со сроками, а в расписании — пометки к дню или паре.',
        accent: true,
      ),
    ],
  );

  Widget _aboveMessage(Widget child) => ValueListenableBuilder<double>(
    valueListenable: feedbackHeight(context),
    child: child,
    builder: (context, occupied, child) => LayoutBuilder(
      builder: (context, box) => AnimatedPadding(
        duration: context.motion(Motion.short),
        curve: Motion.standard,
        padding: JournalInsets.only(
          bottom: math.min(occupied, math.max(0.0, box.maxHeight - 84)),
        ),
        child: child,
      ),
    ),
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
            limits.maxHeight < 184 + 68 * (scale - 1).clamp(0.0, 1.5);
        final sideBySide =
            compact && (limits.maxWidth >= 440 || shortLandscape);
        final actions = [
          _SetupTile(
            key: const ValueKey('start-group-picker'),
            count: sideBySide ? 1 : 2,
            icon: Icons.groups_outlined,
            title: hasGroup ? 'Группа $group' : 'Выбрать группу',
            subtitle: hasGroup ? 'Изменить' : 'Откроется список',
            compact: compact,
            shortSideBySide: shortLandscape,
            onTap: () => _selectGroup(store),
          ),
          _SetupTile(
            key: const ValueKey('start-bell-times'),
            index: sideBySide ? 0 : 1,
            count: sideBySide ? 1 : 2,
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
            onTap: hasGroup ? () => _selectBells(store) : null,
          ),
        ];
        return Padding(
          padding: const JournalInsets.fromLTRB(24, 0, 24, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _GroupIntroduction(active: _inFlight(_groupPage)),
              ),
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
                  if (i > 0) const SizedBox(height: 4),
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
        active: _inFlight(_lookPage),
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
}

/// Действия получают место первыми. Только заголовок и иллюстрация
/// приспосабливаются к остатку, поэтому кнопки не уходят под прокрутку.
/// Два самостоятельных пункта без оверлеев, имитации кнопок или касаний.
class _StartTip extends StatelessWidget {
  const _StartTip({
    required this.icon,
    required this.title,
    required this.body,
    this.accent = false,
  });

  final IconData icon;
  final String title;
  final String body;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final fill = accent ? cs.tertiaryContainer : cs.secondaryContainer;
    final ink = accent ? cs.onTertiaryContainer : cs.onSecondaryContainer;
    return SegmentCard(
      index: accent ? 1 : 0,
      count: 2,
      appear: false,
      child: Padding(
        padding: const JournalInsets.all(12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: 40,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: fill,
                    shape: MaterialShapeBorder(
                      shape: accent
                          ? MaterialShapes.clover4Leaf
                          : MaterialShapes.cookie7Sided,
                    ),
                  ),
                  child: Icon(icon, size: 22, color: ink),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: context.tt.titleSmall),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: context.tt.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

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
    this.index = 0,
    this.count = 1,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final bool compact;
  final bool shortSideBySide;
  final int index, count;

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
      height: 68,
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
    index: index,
    count: count,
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

/// Обе кнопки и сообщение о приватности следуют за тем же перелистыванием.
/// Уход с первой страницы обратим в любой точке, без второго таймера.
class _StartFooter extends StatelessWidget {
  const _StartFooter({
    required this.controller,
    required this.page,
    required this.notice,
    required this.onBack,
    required this.onPressed,
    required this.label,
  });

  final PageController controller;
  final int page;
  final Widget notice, label;
  final VoidCallback onBack, onPressed;

  RoundedRectangleBorder _shape(
    double contact,
    double joint, {
    bool back = false,
  }) {
    final outer = Radius.circular((28 - 11 * contact).clamp(12.0, 32.0));
    final inner = Radius.circular(
      outer.x + (8 + 6 * contact - outer.x) * joint,
    );
    return RoundedRectangleBorder(
      borderRadius: BorderRadiusDirectional.horizontal(
        start: back ? outer : inner,
        end: back ? inner : outer,
      ),
    );
  }

  Widget _back(BuildContext context) => PressScale.contour(
    child: const Icon(Icons.arrow_back_rounded),
    builder: (context, pressure, icon) => IconButton.filledTonal(
      tooltip: 'Назад',
      onPressed: onBack,
      style: IconButton.styleFrom(
        fixedSize: const Size.square(56),
        minimumSize: const Size.square(56),
        shape: _shape(pressure, 1, back: true),
        backgroundColor: context.cs.secondaryContainer,
        foregroundColor: context.cs.onSecondaryContainer,
        animationDuration: Duration.zero,
      ),
      icon: icon!,
    ),
  );

  Widget _primary(double joint) => PressScale.contour(
    child: label,
    builder: (context, pressure, label) => FilledButton(
      key: const ValueKey('onboarding-primary'),
      style: FilledButton.styleFrom(
        shape: _shape(pressure, joint),
        minimumSize: const Size(0, 56),
        padding: const JournalInsets.symmetric(horizontal: 16),
        animationDuration: Duration.zero,
      ),
      onPressed: onPressed,
      child: label,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final immediate =
        context.reduceMotion || !TickerMode.valuesOf(context).enabled;
    return AnimatedBuilder(
      // Начиная со второго шага геометрия подвала неизменна.
      animation: page > 1 || immediate ? kAlwaysCompleteAnimation : controller,
      builder: (context, _) {
        final position =
            !immediate &&
                controller.hasClients &&
                controller.position.hasContentDimensions
            ? controller.page ?? page.toDouble()
            : page.toDouble();
        final t = position.clamp(0.0, 1.0);
        // Скрытая кнопка не принимает фокус, пока для неё нет 48 dp.
        final hidden = page == 0 || t * 56 < 48;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (t < 1)
              ExcludeSemantics(
                excluding: page != 0,
                child: ClipRect(
                  child: Align(
                    heightFactor: 1 - t,
                    child: Opacity(
                      opacity: (1 - t) * (1 - t),
                      child: Padding(
                        padding: const JournalInsets.only(bottom: 12),
                        child: notice,
                      ),
                    ),
                  ),
                ),
              ),

            Row(
              children: [
                if (t > 0)
                  ExcludeFocus(
                    excluding: hidden,
                    child: ExcludeSemantics(
                      excluding: hidden,
                      child: IgnorePointer(
                        ignoring: hidden,
                        child: SizedBox(
                          width: 60 * t,
                          height: 56,
                          child: FittedBox(
                            alignment: AlignmentDirectional.centerStart,
                            child: Padding(
                              padding: const EdgeInsetsDirectional.only(end: 4),
                              child: _back(context),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                Expanded(child: _primary(t)),
              ],
            ),
          ],
        );
      },
    );
  }
}
