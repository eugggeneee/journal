import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'package:material_ui/material_ui.dart';

import '../kit/animation/scene.dart';
import '../../core/dates.dart';
import '../../core/haptics.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/limits.dart';
import '../../logic/schedule/schedule_service.dart';
import '../../logic/schedule/day_rules.dart';
import '../app/scope.dart';
import '../app/widget_sync.dart';
import '../grades/grade_sheet.dart';
import '../grades/subject_page.dart';
import '../kit/animation/reveal.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/visible_clock.dart';
import '../kit/animation/tab_switcher.dart';
import '../kit/components/feedback.dart';
import '../kit/components/matte_chrome.dart';
import '../kit/components/expressive.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import '../schedule/calendar_grid.dart' show darkerLessons;
import '../schedule/lesson_card.dart';
import '../schedule/day_presentation.dart';
import '../schedule/marks.dart';
import '../settings/settings_button.dart';
import '../settings/group_picker.dart';
import '../tasks/task_sheet.dart';
import '../tasks/task_tile.dart';
import '../tasks/tasks_page.dart';
import 'day_card.dart';
import 'day_metrics.dart';
import 'hero_emblem.dart';
import 'hero_surface.dart';
import 'home_actions.dart';
import 'home_fold.dart';
import 'home_metric_track.dart';
import 'recent_grade_card.dart';
import 'rest_hero.dart';
import 'schedule_status.dart';
import 'schedule_facts.dart';

part 'home_focus.dart';
part 'home_schedule.dart';

// Decorative progress has no measurable percentage. Freeze its painter off
// route/off tab as well as for reduced motion; the status announces its title.
bool _animateScheduleProgress(BuildContext context) =>
    !context.reduceMotion &&
    TickerMode.valuesOf(context).enabled &&
    TabWorkMode.activeOf(context) &&
    (ModalRoute.isCurrentOf(context) ?? true);

/// Главная: герой дня от верхней границы, быстрые действия и
/// нейтральные группы, порядок и видимость которых определяет студент.
class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.onTab,
    required this.onDay,
    this.clockNow,
  });

  /// Optional time source for deterministic integration tests. Production
  /// samples the device wall clock, including when a visible timer fires.
  final DateTime Function()? clockNow;

  /// Открыть вкладку по номеру.
  final ValueChanged<int> onTab;

  /// Открыть день в расписании.
  final ValueChanged<DateTime> onDay;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> with VisibleClock<HomePage> {
  DayState? _st;
  String? _loadedGroup;
  int _gen = 0;
  final _scroll = ScrollController();
  final _overviewScroll = ScrollController();
  final _tomorrow = GlobalKey<_HomeScheduleState>();
  final _focus = ValueNotifier(_HomeFocus.tasks);
  late final _clock = ValueNotifier(minskClock(visibleClockNow()));
  late DateTime _day = dateOnly(_clock.value);
  bool _showZone = false;
  int _zoneRequest = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_readZone());
  }

  Future<void> _readZone() async {
    final request = ++_zoneRequest;
    final zone = await WidgetSync.deviceZone();
    if (!mounted || request != _zoneRequest || zone == null) return;
    final show = zone != 'Europe/Minsk';
    if (_showZone != show) setState(() => _showZone = show);
  }

  @override
  DateTime visibleClockNow() =>
      widget.clockNow?.call() ?? super.visibleClockNow();

  @override
  Duration nextClockTick(DateTime now) => nextDeviceMinuteTick(now);

  @override
  void onVisibleClock(DateTime now, {required bool resumed}) {
    if (resumed) unawaited(_readZone());
    final newDay = _syncClock(minskClock(now));
    if (newDay || resumed) _load();
    if (!newDay) _tomorrow.currentState?.clockChanged(now, resumed: resumed);
  }

  bool _syncClock(DateTime now) {
    final previous = _clock.value;
    final newDay = !sameDay(_day, now);
    if (newDay) {
      setState(() {
        _day = dateOnly(now);
        _st = null;
      });
    }
    // The hero observes this clock directly;
    // a minute tick must not rebuild the rest of the home feed.
    if (newDay || previous.hour != now.hour || previous.minute != now.minute) {
      _clock.value = now;
    }
    return newDay;
  }

  @override
  void dispose() {
    _clock.dispose();
    _scroll.dispose();
    _overviewScroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final group = StoreScope.of(context).settings.group;
    if (_loadedGroup == group) return;
    _loadedGroup = group;
    _st = null;
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final store = StoreScope.of(context);
    final repo = StoreScope.repoOf(context);
    final gen = ++_gen;
    final date = _day;
    final cached = store.cachedSchedule(store.settings.group, date);
    if (cached != null && _st == null)
      _st = DayState(DayStatus.ok, schedule: cached, fromCache: true);
    // При включённом мониторинге запуск и возврат уже обрабатывает
    // ScheduleMonitor. Не дублируем его запрос и не обходим окно Минска.
    if (!force && store.checkSchedule && repo.manualCheck != null) {
      _st ??= const DayState(
        DayStatus.error,
        note: 'Данные на сегодня ещё не получены. Обновите расписание.',
      );
      return;
    }
    final st = await repo
        .load(date, force: force)
        .catchError((_) => const DayState(DayStatus.error));
    if (!mounted || gen != _gen) return;
    _st = st;
    if (visibleClockActive) setState(() {});
  }

  Widget _header(BuildContext context, Color fg, DateTime now) {
    final calendarDate = _showZone
        ? '${longDate(now)}\nВремя пар — по Минску'
        : longDate(now);
    final date =
        _latest(StoreScope.of(context))?.schedule?.previousSlots == null
        ? calendarDate
        : '$calendarDate\nРасписание изменилось';
    final dateStyle = context.tt.titleMedium?.copyWith(
      color: fg,
      fontWeight: JournalType.emphasis,
    );
    final groupId = StoreScope.of(context).settings.group;
    final groupLabel = groupId.trim().isEmpty ? '—' : groupId;
    final groupStyle = context.tt.labelLarge?.copyWith(color: fg);
    final dateText = Semantics(
      header: true,
      child: Text(
        date,
        key: const ValueKey('home-header-date'),
        style: dateStyle,
      ),
    );
    final group = TextButton(
      style: TextButton.styleFrom(
        foregroundColor: fg,
        backgroundColor: fg.withValues(alpha: .09),
        padding: const JournalInsets.symmetric(horizontal: 8),
        minimumSize: const Size.square(JournalLayout.touchTarget),
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      onPressed: () => openGroupPicker(context),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 84),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.groups_outlined, size: 16),
            const SizedBox(width: 4),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(groupLabel, style: groupStyle),
              ),
            ),
          ],
        ),
      ),
    );
    final controls = <Widget>[
      group,
      const SizedBox(width: 4),
      // SettingsButton already supplies its own tonal surface.
      SettingsButton(color: fg),
    ];
    return LayoutBuilder(
      builder: (context, box) {
        // Keep the customary single-row header on normal phones. At large
        // text scales the date must remain at the requested size; don't
        // squeeze it behind the group and settings controls.
        double textWidth(String value, TextStyle? style) {
          final painter = TextPainter(
            text: TextSpan(text: value, style: style),
            textDirection: Directionality.of(context),
            textScaler: MediaQuery.textScalerOf(context),
          )..layout();
          final width = painter.width;
          painter.dispose();
          return width;
        }

        final minimumDateWidth = textWidth(longDate(now), dateStyle);
        // Group content is capped at 84dp; its horizontal button padding
        // adds 16dp. Reserve that actual width (not an extra plus button),
        // and the independent settings target and inter-control gap.
        final groupWidth = math.max(
          JournalLayout.touchTarget,
          math.min(84.0, 20 + textWidth(groupLabel, groupStyle)) + 16,
        );
        final controlWidth = groupWidth + JournalLayout.touchTarget + 4;
        if (box.maxWidth <
            minimumDateWidth + JournalLayout.space2 + controlWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              dateText,
              const SizedBox(height: JournalLayout.space2),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: controls),
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: dateText),
            const SizedBox(width: JournalLayout.space2),
            ...controls,
          ],
        );
      },
    );
  }

  DayState? _latest(AppStore store) {
    final cache = store.cachedSchedule(store.settings.group, _day);
    final old = _st?.schedule;
    if (cache != null &&
        (old == null || cache.fetchedAt.isAfter(old.fetchedAt))) {
      return DayState(DayStatus.ok, schedule: cache);
    }
    final missing = store.missingPublication(store.settings.group, _day);
    if (cache == null && missing != null) return unpublishedDay(_day, missing);
    if (cache == null &&
        _day.weekday == DateTime.sunday &&
        _st?.status == DayStatus.notPublished) {
      return const DayState(DayStatus.dayOff, reason: RestReason.sunday);
    }
    return _st;
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final day = _day;
    final dayState = _latest(store);
    final slots = dayState?.schedule?.slots ?? const <LessonSlot>[];

    // Блоки идут в порядке, который выбрал пользователь, скрытые пропускаются.
    final shown = [
      for (final b in store.settings.homeOrder)
        if (b != kBlockMetrics && !store.settings.homeHidden.contains(b)) b,
    ];
    Widget taskBlock(String id) => MotionChange(
      key: ValueKey(id),
      role: MotionRole.row,
      value: id == kBlockTasks
          ? Object.hashAll(store.openTasks)
          : Object.hashAll(store.grades.take(5)),
      child: id == kBlockTasks
          ? _TasksBlock(store: store)
          : _Recent(store: store, onTab: widget.onTab),
    );
    final available = <_HomeFocus, List<String>>{
      for (final focus in _HomeFocus.values)
        if (shown.any(focus.includes))
          focus: shown.where(focus.includes).toList(),
    };
    final sections = <Widget>[
      _HomeMarks(date: day, store: store, slots: slots),
      _LimitNote(store: store, onTab: widget.onTab),
      if (available.isNotEmpty)
        ValueListenableBuilder<_HomeFocus>(
          valueListenable: _focus,
          builder: (context, requested, _) {
            final active = available.containsKey(requested)
                ? requested
                : available.keys.first;
            final blocks = available[active]!;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (available.length > 1) ...[
                  _HomeFocusSelector(
                    value: active,
                    onChanged: (next) => _focus.value = next,
                  ),
                  const SizedBox(height: JournalLayout.space4),
                ],
                // Только выбранный режим находится в дереве: другая
                // вкладка не перехватывает ввод, фокус или чтение экрана.
                MotionChange(
                  value: active,
                  role: MotionRole.detail,
                  child: Column(
                    key: switch (active) {
                      _HomeFocus.tasks => const ValueKey(
                        'home-focus-tasks-content',
                      ),
                      _HomeFocus.schedule => const ValueKey(
                        'home-focus-schedule-content',
                      ),
                    },
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (active == _HomeFocus.schedule)
                        _HomeSchedule(
                          key: _tomorrow,
                          group: store.settings.group,
                          date: addDays(day, 1),
                          onDay: widget.onDay,
                        )
                      else
                        for (final (index, id) in blocks.indexed) ...[
                          if (index > 0)
                            const SizedBox(height: JournalLayout.sectionGap),
                          taskBlock(id),
                        ],
                    ],
                  ),
                ),
              ],
            );
          },
        )
      else if (store.settings.homeHidden.contains(kBlockMetrics))
        Padding(
          padding: const JournalInsets.symmetric(vertical: 24),
          child: Text(
            'Все блоки скрыты. Вернуть их можно в настройках, раздел «Главная».',
            textAlign: TextAlign.center,
            style: context.tt.bodyMedium?.copyWith(
              color: context.cs.onSurfaceVariant,
            ),
          ),
        ),
    ];

    final heroColor = context.cs.primaryContainer;
    final bodyColor = context.cs.surface;
    return ContentFrame(
      child: LayoutBuilder(
        builder: (context, viewport) {
          final scale = MediaQuery.textScalerOf(context).scale(16) / 16;
          final visibleHeight =
              (viewport.maxHeight - CoreChromeScope.bottomInsetOf(context))
                  .clamp(0.0, double.infinity);
          final landscape = usesLandscapeLayout(context);
          final split =
              landscape &&
              viewport.maxWidth >= 660 &&
              scale <= 1.35 &&
              sections.isNotEmpty;
          final physics = const BouncingScrollPhysics(
            parent: AlwaysScrollableScrollPhysics(),
          );
          Widget sectionsSliver() {
            final blocks = [
              for (var i = 0; i < sections.length; i++)
                Appear(index: i + 1, child: sections[i]),
            ];
            return DecoratedSliver(
              decoration: BoxDecoration(color: bodyColor),
              sliver: SliverPadding(
                padding: JournalInsets.fromLTRB(
                  JournalLayout.inset,
                  split ? MediaQuery.paddingOf(context).top + 8 : 12,
                  JournalLayout.inset,
                  24 +
                      (landscape ? MediaQuery.paddingOf(context).bottom : 0) +
                      CoreChromeScope.bottomInsetOf(context),
                ),
                sliver: split || available.isEmpty
                    ? SliverList(delegate: SliverChildListDelegate(blocks))
                    : SliverToBoxAdapter(
                        // Короткий режим не поднимает уже проскролленную
                        // карточку дня и не сдвигает видимый переключатель.
                        child: ConstrainedBox(
                          constraints: BoxConstraints(minHeight: visibleHeight),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: blocks,
                          ),
                        ),
                      ),
              ),
            );
          }

          final topInset = MediaQuery.paddingOf(context).top;
          // Главная действительно полноэкранная: никакой панели, маски,
          // размытия или заливки поверх прокрутки. Цвет системных значков
          // задают аннотации самого героя и фон страницы за ним.
          Widget withStatusBarHitGuard(Widget child) {
            return Stack(
              fit: StackFit.expand,
              children: [
                child,
                // Перехватываем только касания скрытых под системными
                // значками кнопок. Вертикальный жест выигрывает сам список,
                // в том числе обновление от физической верхней границы.
                if (topInset > 0)
                  Positioned(
                    left: 0,
                    right: 0,
                    top: 0,
                    height: topInset,
                    child: GestureDetector(
                      behavior: HitTestBehavior.translucent,
                      excludeFromSemantics: true,
                      onTap: () {},
                      onLongPress: () {},
                      child: const SizedBox.expand(),
                    ),
                  ),
              ],
            );
          }

          final primary = RefreshIndicator(
            // Reveal at the physical top; only the resting position needs to
            // clear the status bar. edgeOffset would clip the entire reveal.
            displacement: topInset + 40,
            onRefresh: () async {
              final preview = _tomorrow.currentState;
              await Future.wait([
                _load(force: true),
                if (preview != null) preview.load(force: true),
              ]);
            },
            child: withStatusBarHitGuard(
              CustomScrollView(
                // A single primary scroll state survives rotation. The
                // secondary pane never adopts this controller.
                controller: _scroll,
                physics: physics,
                slivers: [
                  SliverToBoxAdapter(
                    child: ColoredBox(
                      color: bodyColor,
                      child: ValueListenableBuilder<DateTime>(
                        valueListenable: _clock,
                        builder: (context, now, _) => HomeFoldScope(
                          folded: store.settings.dayCardFolded,
                          child: _hero(context, store, day, now, visibleHeight),
                        ),
                      ),
                    ),
                  ),
                  if (!split) sectionsSliver(),
                  if (split)
                    SliverToBoxAdapter(
                      child: SizedBox(
                        height: MediaQuery.paddingOf(context).bottom + 8,
                      ),
                    ),
                  SliverFillRemaining(
                    hasScrollBody: false,
                    fillOverscroll: true,
                    child: ColoredBox(color: bodyColor),
                  ),
                ],
              ),
            ),
          );
          return AnimatedBuilder(
            animation: _scroll,
            builder: (context, child) {
              final pulling = _scroll.hasClients && _scroll.offset < 0;
              final background = pulling ? heroColor : bodyColor;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayForSurface(background),
                child: ColoredBox(color: background, child: child),
              );
            },
            child: ScrollConfiguration(
              behavior: ScrollConfiguration.of(context)
                  .copyWith(overscroll: false),
              child: Row(
                children: [
                  Expanded(
                    key: const ValueKey('home-primary-pane'),
                    flex: 11,
                    child: primary,
                  ),
                  if (split) ...[
                    VerticalDivider(
                      width: 1,
                      thickness: 1,
                      color: context.cs.outlineVariant,
                    ),
                    Expanded(
                      key: const ValueKey('home-overview-pane'),
                      flex: 9,
                      child: withStatusBarHitGuard(
                        AnnotatedRegion<SystemUiOverlayStyle>(
                          value: overlayForSurface(bodyColor),
                          child: ColoredBox(
                            color: bodyColor,
                            child: CustomScrollView(
                              key: const PageStorageKey(
                                'home-secondary-scroll',
                              ),
                              controller: _overviewScroll,
                              primary: false,
                              physics: physics,
                              slivers: [sectionsSliver()],
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _hero(
    BuildContext context,
    AppStore store,
    DateTime day,
    DateTime now,
    double viewportHeight,
  ) {
    final cs = context.cs;
    Widget hdr(Color fg) => _header(context, fg, now);
    final calm = Tone(cs.primaryContainer, cs.onPrimaryContainer);
    final showMetrics = !store.settings.homeHidden.contains(kBlockMetrics);
    DayMetrics metrics(Tone tone, bool compact) => DayMetrics(
      store: store,
      onTab: widget.onTab,
      tone: tone,
      compact: compact,
    );
    final folded = store.settings.dayCardFolded;
    Widget foldButton() => IconButton(
      key: const ValueKey('home-status-fold'),
      tooltip: folded ? 'Развернуть карточку' : 'Свернуть карточку',
      style: IconButton.styleFrom(
        backgroundColor: calm.fg.withValues(alpha: .09),
        foregroundColor: calm.fg,
        visualDensity: VisualDensity.standard,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      icon: const HomeFoldChevron(),
      onPressed: () => store.setDayCardFolded(!folded),
    );
    final compact = homeCompactMetrics(context, viewportHeight);
    void addGrade() => showGradeSheet(context);
    void addNote() => showRestDayMarkMenu(context, day);
    void pickGroup() => openGroupPicker(context);
    void refresh() => _load(force: true);

    Widget statusSurface({
      required Widget Function(double open) child,
      Object? revision,
      bool dayNote = false,
    }) {
      final inside = showMetrics ? metrics(calm, compact) : null;
      final dateHeader = hdr(calm.fg);
      final outside = showMetrics ? metrics(calm, false) : null;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          HomeFold(
            folded: folded,
            builder: (open) => HomeMetricTrack(
              open: open,
              innerGap: compact ? JournalLayout.space2 : JournalLayout.space3,
              bottomInset: compact ? 8 : 12 + 4 * open,
              inside: inside,
              outside: outside,
              hero: (slot) => HeroSurface(
                revision: revision,
                expansion: open,
                tone: calm,
                header: dateHeader,
                footer: slot,
                lessonLayout: true,
                tight: compact,
                child: child(open),
              ),
            ),
          ),
          if (dayNote)
            Padding(
              padding: const JournalInsets.fromLTRB(
                JournalLayout.inset,
                JournalLayout.space4,
                JournalLayout.inset,
                0,
              ),
              child: HomeQuickActions(
                noteKey: const ValueKey('home-rest-note-action'),
                actions: [
                  (Icons.star_outline_rounded, 'Отметка', addGrade),
                  (Icons.edit_outlined, 'Пометка', addNote),
                ],
              ),
            ),
        ],
      );
    }

    Widget heroAction(IconData icon, String title, VoidCallback onPressed) =>
        HomeHeroReadingAction(
          tone: calm,
          icon: icon,
          label: title,
          onPressed: onPressed,
        );

    final st = homeScheduleFacts(_latest(store), day, store.settings.group);
    if (store.settings.group.trim().isEmpty) {
      return statusSurface(
        revision: ('choose-group', day),
        child: (open) => HomeScheduleStatus(
          expansion: open,
          key: const ValueKey('home-today-status'),
          state: const DayState(DayStatus.noGroup),
          trailing: foldButton(),
          details: const ['Укажите свою группу, чтобы загрузить расписание.'],
          title: 'Выберите группу',
          foldedDetail: 'Группа не выбрана',
          ink: calm.fg,
          secondaryInk: calm.fg,
          markTone: Tone(calm.fg, calm.bg),
          hero: true,
          eyebrow: 'Расписание на сегодня',
          emblemKind: HomeHeroEmblemKind.chooseGroup,
          action: heroAction(
            Icons.groups_outlined,
            'Выбрать группу',
            pickGroup,
          ),
        ),
      );
    }
    if (st == null) {
      final animate = _animateScheduleProgress(context);
      return statusSurface(
        revision: ('loading', day),
        child: (open) => HomeScheduleStatus(
          expansion: open,
          key: const ValueKey('home-today-status'),
          state: null,
          trailing: foldButton(),
          details: const ['Получаем расписание на сегодня.'],
          title: 'Загружаем расписание',
          foldedDetail: 'Получаем данные на сегодня',
          statusLabel: 'Проверяем данные',
          ink: calm.fg,
          secondaryInk: calm.fg,
          markTone: Tone(calm.fg, calm.bg),
          hero: true,
          eyebrow: 'Расписание на сегодня',
          glyph: SizedBox.square(
            dimension: 24,
            child: CircularProgressIndicator(
              strokeWidth: 3,
              color: calm.bg,
              value: animate ? null : .25,
            ),
          ),
        ),
      );
    }
    if (st.status == DayStatus.ok) {
      final card = DayCard(
        viewportHeight: viewportHeight,
        metrics: showMetrics ? metrics : null,
        now: now,
        onOpenDay: () => widget.onDay(day),
        slots: st.schedule!.slots,
        profile: store.bellProfileFor(day),
        store: store,
        header: (fg, _) => _header(context, fg, now),
      );
      if (!st.fromCache || st.note == null) return card;
      final checked = st.schedule!.fetchedAt.toLocal();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          card,
          Padding(
            padding: const JournalInsets.fromLTRB(
              JournalLayout.inset,
              JournalLayout.space3,
              JournalLayout.inset,
              0,
            ),
            child: Text(
              '${st.note} · Сохранённое расписание · ${shortDate(checked)} ${hhmm(checked)} по времени устройства',
              style: context.tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
          ),
        ],
      );
    }
    if (st.status == DayStatus.dayOff) {
      return HomeRestHero(
        date: day,
        store: store,
        openDay: widget.onDay,
        reason: st.reason,
        note: st.note,
        showNote: st.showNote,
        header: hdr,
        viewportHeight: viewportHeight,
        metrics: showMetrics ? metrics : null,
      );
    }
    final (title, message, foldedDetail, action) = switch (st.status) {
      DayStatus.noGroup => (
        'Расписание не найдено',
        'Группа ${store.settings.group} не найдена в расписании на сегодня.',
        'Группа ${store.settings.group} не найдена',
        heroAction(Icons.groups_outlined, 'Сменить группу', pickGroup),
      ),
      DayStatus.notPublished => (
        'Расписание пока отсутствует',
        st.note ?? 'Колледж ещё не опубликовал пары на сегодня.',
        'Колледж ещё не опубликовал пары',
        heroAction(Icons.refresh_rounded, 'Обновить', refresh),
      ),
      DayStatus.archiveUnavailable => (
        'Архив недоступен',
        'Старое расписание не сохранено на устройстве, а сайт его больше не публикует.',
        'На устройстве нет копии',
        null,
      ),
      DayStatus.offline => (
        'Нет интернета',
        st.note ?? 'Проверьте подключение и попробуйте ещё раз.',
        'Проверьте подключение',
        heroAction(Icons.refresh_rounded, 'Повторить', refresh),
      ),
      _ => (
        'Не удалось загрузить',
        st.note ?? 'Не удалось подтвердить расписание. Попробуйте ещё раз.',
        'Расписание не подтверждено',
        heroAction(Icons.refresh_rounded, 'Повторить', refresh),
      ),
    };
    final archive = st.status == DayStatus.archiveUnavailable;
    return statusSurface(
      revision: (day, st.status, st.note, st.reason),
      dayNote: st.status == DayStatus.noGroup,
      child: (open) => HomeScheduleStatus(
        expansion: open,
        key: const ValueKey('home-today-status'),
        state: st,
        trailing: foldButton(),
        hero: true,
        eyebrow: archive ? 'Сохранённое расписание' : 'Расписание на сегодня',
        ink: calm.fg,
        secondaryInk: calm.fg,
        markTone: Tone(calm.fg, calm.bg),
        title: title,
        details: [message],
        foldedDetail: foldedDetail,
        statusLabel: archive ? 'Нет копии' : null,
        action: action,
      ),
    );
  }
}

/// Пометки, которые не относятся к видимой паре; доступны правка и смахивание.
class _HomeMarks extends StatelessWidget {
  const _HomeMarks({
    required this.date,
    required this.store,
    required this.slots,
  });
  final DateTime date;
  final AppStore store;
  final List<LessonSlot> slots;

  @override
  Widget build(BuildContext context) {
    final visible = slots.map((slot) => slot.number).toSet();
    final marks = [
      for (final mark in store.marksOn(date))
        if (mark.wholeDay || !visible.contains(mark.lesson)) mark,
    ];
    return Smooth(
      child: marks.isEmpty
          ? const SizedBox(key: ValueKey('marks-none'), width: double.infinity)
          : Padding(
              key: ValueKey(
                'home-marks-${marks.map((mark) => mark.id).join('-')}',
              ),
              padding: const JournalInsets.only(bottom: 12),
              child: JournalGroup(
                header: const SectionHeader('Пометки дня', top: 0),
                children: [
                  for (var i = 0; i < marks.length; i++)
                    SegmentCard(
                      index: i,
                      count: marks.length,
                      dismissKey: ValueKey('home-note-${marks[i].id}'),
                      onTap: () => showMarkSheet(context, date, edit: marks[i]),
                      onDelete: () {
                        final snapshot = store.snapshotMarks(date);
                        store.deleteMark(marks[i].id);
                        Haptics.medium();
                        showUndo(
                          ScaffoldMessenger.of(context),
                          'Пометка удалена',
                          () => store.restoreMarks(date, snapshot),
                        );
                      },
                      child: JournalRow(
                        padding: const JournalInsets.symmetric(
                          horizontal: 12,
                          vertical: 8,
                        ),
                        leading: Icon(
                          markIcon(marks[i].label),
                          color: context.cs.primary,
                        ),
                        title: marks[i].label,
                        subtitle: marks[i].wholeDay
                            ? null
                            : '${marks[i].lesson}-я пара',
                        trailing: Text(
                          'Изменить',
                          style: context.tt.labelMedium?.copyWith(
                            color: context.cs.primary,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

/// Последние отметки: три записи, нажатие открывает предмет. Без отметок: приглашение добавить первую.
class _Recent extends StatelessWidget {
  const _Recent({required this.store, required this.onTab});
  final AppStore store;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    if (store.grades.isEmpty) {
      return JournalGroup(
        key: const ValueKey('home-grades-group'),
        header: const SectionHeader('Отметки', top: 0),
        children: [
          JournalRow(
            padding: const JournalInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            leading: IconBox(icon: Icons.add_rounded),
            title: 'Добавьте первую отметку',
            subtitle: 'Приложение посчитает средний балл по каждому предмету',
            onTap: () => showGradeSheet(context),
          ),
        ],
      );
    }
    final list = [...store.grades]
      ..sort((a, b) {
        final c = b.date.compareTo(a.date);
        return c != 0 ? c : compareGradeIds(b.id, a.id);
      });
    final shown = list.take(3).toList();
    return JournalGroup(
      key: const ValueKey('home-grades-group'),
      header: SectionHeader(
        'Последние отметки',
        top: 0,
        trailing: 'Все отметки',
        onTap: () => onTab(2),
      ),
      children: [
        for (var i = 0; i < shown.length; i++)
          JournalGroupSurface(
            key: ValueKey('home-recent-grade-${shown[i].id}'),
            child: HomeRecentGradeCard(
              grade: shown[i],
              index: i,
              count: shown.length,
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => SubjectPage(subject: shown[i].subject),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// Предупреждение о лимите заранее: «До лимита месяца осталось 3 часа». Показывается, когда лимит близко
/// или достигнут (месяц и семестр), нажатие открывает «Пропуски».
class _LimitNote extends StatelessWidget {
  const _LimitNote({required this.store, required this.onTab});
  final AppStore store;
  final ValueChanged<int> onTab;

  @override
  Widget build(BuildContext context) {
    final tt = context.tt;
    final now = journalNow();
    final semester = store.semesterOn(now);
    final month = monthUnexcusedHours(store.absences, now);
    final sem = semesterUnexcusedHours(store.absences, semester);
    final monthLevel = limitLevel(
      month,
      warnFrom: kMonthWarnFrom,
      limit: kMonthLimit,
    );
    final semLevel = limitLevel(
      sem,
      warnFrom: kSemesterWarnFrom,
      limit: kSemesterLimit,
    );

    final lines = <String>[
      if (monthLevel == LimitLevel.reached)
        'Лимит месяца достигнут: $month из $kMonthLimit ч',
      if (monthLevel == LimitLevel.near)
        'До лимита месяца ${hoursRemaining(kMonthLimit - month)}',
      if (semLevel == LimitLevel.reached)
        'Лимит семестра достигнут: $sem из $kSemesterLimit ч',
      if (semLevel == LimitLevel.near)
        'До лимита семестра ${hoursRemaining(kSemesterLimit - sem)}',
    ];
    final reached =
        monthLevel == LimitLevel.reached || semLevel == LimitLevel.reached;
    final tone = reached ? hueTone(context, 4) : hueTone(context, kHueAmber);

    return Smooth(
      child: lines.isEmpty
          ? const SizedBox(key: ValueKey('limit-none'), width: double.infinity)
          : Padding(
              key: ValueKey('limit-${lines.length}-$reached'),
              padding: const JournalInsets.only(bottom: 8),
              child: Material(
                color: tone.bg,
                borderRadius: BorderRadius.circular(JournalLayout.tileRadius),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Haptics.selection();
                    onTab(3);
                  },
                  child: Padding(
                    padding: const JournalInsets.all(JournalLayout.space3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        IconBox(
                          icon: reached
                              ? Icons.error_rounded
                              : Icons.warning_amber_rounded,
                          size: 36,
                          glyphSize: 24,
                          plain: true,
                          tone: tone,
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              for (final l in lines)
                                Text(
                                  l,
                                  style: tt.titleSmall?.copyWith(
                                    color: tone.fg,
                                    fontWeight: JournalType.emphasis,
                                    height: 1.3,
                                  ),
                                ),
                              Text(
                                'Нажмите, чтобы открыть пропуски',
                                style: tt.bodySmall?.copyWith(
                                  color: tone.fg.withValues(alpha: 0.85),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(Icons.chevron_right_rounded, color: tone.fg),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

/// Задания на главной: ближайшие три с отметкой «сделано». Заголовок напоминает о просроченном и сегодняшнем.
class _TasksBlock extends StatelessWidget {
  const _TasksBlock({required this.store});
  final AppStore store;

  void _openAll(BuildContext context) {
    Haptics.selection();
    Navigator.of(context)
        .push(MaterialPageRoute<void>(builder: (_) => const TasksPage()));
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final t = today();
    final open = store.openTasks;
    final overdue = open.where((x) => x.due.isBefore(t)).length;
    final dueToday = open.where((x) => sameDay(x.due, t)).length;

    String trailing;
    Color? trailingColor;
    if (overdue > 0) {
      trailing = 'Просрочено: $overdue';
      trailingColor = hueAccent(context, 4);
    } else if (dueToday > 0) {
      trailing = 'Сегодня: $dueToday';
      trailingColor = hueAccent(context, kHueAmber);
    } else {
      trailing = 'Все задания';
    }

    final shown = open.take(3).toList();
    return JournalGroup(
      key: const ValueKey('home-tasks-group'),
      header: SectionHeader(
        'Ближайшие задания',
        top: 0,
        trailing: store.tasks.isEmpty ? null : trailing,
        trailingColor: trailingColor,
        onTap: store.tasks.isEmpty ? null : () => _openAll(context),
      ),
      footer: open.length <= shown.length
          ? null
          : Text(
              'и ещё ${open.length - shown.length}',
              style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
      children: [
        if (shown.isEmpty)
          JournalRow(
            padding: const JournalInsets.symmetric(
              horizontal: 12,
              vertical: 10,
            ),
            leading: IconBox(
              icon: store.tasks.isEmpty
                  ? Icons.add_task_rounded
                  : Icons.task_alt_rounded,
            ),
            title: store.tasks.isEmpty
                ? 'Добавьте первое задание'
                : 'Всё сделано',
            subtitle: store.tasks.isEmpty
                ? 'Домашнее задание и заметки со сроком'
                : 'Невыполненных заданий нет',
            onTap: () => store.tasks.isEmpty
                ? showTaskSheet(context)
                : _openAll(context),
          ),
        for (var i = 0; i < shown.length; i++)
          SegmentCard(
            key: ValueKey('home-task-${shown[i].id}'),
            index: i,
            count: shown.length,
            onTap: () => showTaskSheet(context, edit: shown[i]),
            child: TaskSummary(task: shown[i], store: store),
          ),
      ],
    );
  }
}
