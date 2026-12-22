import 'dart:async';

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
import '../kit/components/feedback.dart';
import '../kit/components/expressive.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/foundation/window_layout.dart';
import '../schedule/marks.dart';
import '../settings/settings_button.dart';
import '../settings/group_picker.dart';
import '../tasks/task_sheet.dart';
import '../tasks/task_tile.dart';
import '../tasks/tasks_page.dart';
import 'day_card.dart';
import 'day_metrics.dart';
import 'hero_surface.dart';
import 'rest_hero.dart';

part 'home_focus.dart';

/// Главная: герой дня от верхней границы, быстрые действия и
/// нейтральные группы, порядок и видимость которых определяет студент.
class HomePage extends StatefulWidget {
  const HomePage({super.key, required this.onTab, required this.onDay});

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
  final _focus = ValueNotifier(_HomeFocus.tasks);
  late final _clock = ValueNotifier(minskClock(journalNow()));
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
  Duration nextClockTick(DateTime now) => Motion.refreshTick;

  @override
  void onVisibleClock(DateTime now, {required bool resumed}) {
    if (resumed) unawaited(_readZone());
    if (_syncClock(minskClock(now)) || resumed) _load();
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
    // Only the hero resamples time. Tasks, week strip and notes are unchanged
    // during a minute tick, so do not rebuild or re-layout that sliver list.
    if (newDay || previous.hour != now.hour || previous.minute != now.minute) {
      _clock.value = now;
    }
    return newDay;
  }

  @override
  void dispose() {
    _clock.dispose();
    _scroll.dispose();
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
      _st ??= const DayState(DayStatus.error, note: 'Данные на сегодня ещё не получены. Обновите расписание.');
      return;
    }
    final st = await repo
        .load(date, force: force)
        .catchError((_) => const DayState(DayStatus.error));
    if (!mounted || gen != _gen) return;
    _st = st;
    if (visibleClockActive) setState(() {});
  }

  Widget _header(
    BuildContext context,
    Color fg,
    DateTime now, {
    bool hasLessonActions = false,
  }) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: LayoutBuilder(
              builder: (context, box) {
                final calendarDate = _showZone
                    ? '${longDate(now)}\nВремя пар — по Минску'
                    : longDate(now);
                final date = _latest(StoreScope.of(context))?.schedule?.previousSlots == null
                    ? calendarDate
                    : '$calendarDate\nРасписание изменилось';
                return FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    box.maxWidth < MediaQuery.textScalerOf(context).scale(140)
                        ? date.replaceFirst(', ', ',\n')
                        : date,
                    style: context.tt.titleMedium?.copyWith(
                      color: fg,
                      fontWeight: JournalType.emphasis,
                    ),
                  ),
                );
              },
            ),
          ),
        ),
        const SizedBox(width: 8),
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: fg,
            backgroundColor: fg.withValues(alpha: .09),
            padding: const JournalInsets.symmetric(horizontal: 8),
            minimumSize: const Size(48, 40),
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
                    child: Text(
                      StoreScope.of(context).settings.group,
                      style: context.tt.labelLarge?.copyWith(color: fg),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (!hasLessonActions)
          IconButton(
            tooltip: 'Добавить отметку',
            color: fg,
            icon: const Icon(Icons.add_rounded),
            onPressed: () => showGradeSheet(context),
          ),
        const SizedBox(width: 4),
        DecoratedBox(
          decoration: ShapeDecoration(
            color: fg.withValues(alpha: .09),
            shape: expressiveShape(JournalShape.sunny),
          ),
          child: SettingsButton(color: fg),
        ),
      ],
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
    final slots = _latest(store)?.schedule?.slots ?? const <LessonSlot>[];
    final scheduleSnapshot = <String, DaySchedule>{
      for (final schedule in store.schedulesFor(store.settings.group))
        ymd(schedule.date): schedule,
    };

    // Блоки идут в порядке, который выбрал пользователь, скрытые пропускаются.
    final shown = [
      for (final b in store.settings.homeOrder)
        if (b != kBlockMetrics && !store.settings.homeHidden.contains(b)) b,
    ];
    Widget block(String id) => switch (id) {
      kBlockTasks => _TasksBlock(store: store),
      kBlockTomorrow => _Tomorrow(
        store: store,
        schedules: scheduleSnapshot,
        date: addDays(day, 1),
        onDay: widget.onDay,
      ),
      kBlockWeek => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Эта неделя'),
          _Week(
            store: store,
            schedules: scheduleSnapshot,
            today: day,
            onDay: widget.onDay,
          ),
          const SizedBox(height: 8),
        ],
      ),
      _ => _Recent(store: store, onTab: widget.onTab),
    };
    Widget animatedBlock(String id) => MotionChange(
      key: ValueKey(id),
      role: MotionRole.row,
      value: switch (id) {
        kBlockTasks => Object.hashAll(store.openTasks),
        kBlockTomorrow => lessonRevision(
          scheduleSnapshot[ymd(addDays(day, 1))]?.slots ?? const [],
        ),
        kBlockWeek => Object.hashAll(
          List.generate(7, (i) {
            final date = addDays(day, 1 - day.weekday + i);
            return scheduleSnapshot[ymd(date)]?.slots.length;
          }),
        ),
        _ => Object.hashAll(store.grades.take(5)),
      },
      child: block(id),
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
                      for (final (index, id) in blocks.indexed) ...[
                        if (index > 0)
                          const SizedBox(height: JournalLayout.sectionGap),
                        animatedBlock(id),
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
                  24 + (landscape ? MediaQuery.paddingOf(context).bottom : 0),
                ),
                sliver: split || available.isEmpty
                    ? SliverList(delegate: SliverChildListDelegate(blocks))
                    : SliverToBoxAdapter(
                        // Короткий режим не поднимает уже проскролленную
                        // карточку дня и не сдвигает видимый переключатель.
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: viewport.maxHeight,
                          ),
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

          final primary = RefreshIndicator(
            edgeOffset: MediaQuery.paddingOf(context).top,
            onRefresh: () => _load(force: true),
            child: CustomScrollView(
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
                      builder: (context, now, _) =>
                          _hero(context, store, day, now, viewport.maxHeight),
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
          );
          return AnimatedBuilder(
            animation: _scroll,
            builder: (context, child) {
              final pulling = _scroll.hasClients && _scroll.offset < 0;
              final background = pulling ? heroColor : bodyColor;
              return AnnotatedRegion<SystemUiOverlayStyle>(
                value: overlayForSurface(background),
                child: ColoredBox(
                  color: background,
                  child: Stack(fit: StackFit.expand, children: [
                    if (child != null) child,
                    if (_scroll.hasClients && _scroll.offset > 0 && MediaQuery.paddingOf(context).top > 0)
                      Positioned(
                        top: 0, left: 0, right: 0,
                        height: MediaQuery.paddingOf(context).top,
                        child: IgnorePointer(child: ColoredBox(color: background)),
                      ),
                  ]),
                ),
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
                      child: ColoredBox(
                        color: bodyColor,
                        child: CustomScrollView(
                          key: const PageStorageKey('home-secondary-scroll'),
                          primary: false,
                          physics: physics,
                          slivers: [sectionsSliver()],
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
    final tt = context.tt;
    Widget hdr(Color fg) => _header(context, fg, now);
    final calm = Tone(cs.primaryContainer, cs.onPrimaryContainer);
    final showMetrics = !store.settings.homeHidden.contains(kBlockMetrics);
    Widget metrics(Tone tone, bool compact) => DayMetrics(
      store: store,
      onTab: widget.onTab,
      tone: tone,
      compact: compact,
    );
    final st = _latest(store);
    if (st == null) {
      final reduced = context.reduceMotion;
      return HeroSurface(
        tone: calm,
        header: hdr,
        footer: showMetrics ? metrics(calm, true) : null,
        child: SizedBox(
          height: 140,
          child: Center(
            child: Semantics(
              label: 'Загружаем расписание',
              liveRegion: true,
              excludeSemantics: true,
              child: CircularProgressIndicator(
                color: calm.fg,
                value: reduced ? .25 : null,
              ),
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
        header: (fg, active) =>
            _header(context, fg, now, hasLessonActions: active),
      );
      if (!st.fromCache || st.note == null) return card;
      final checked = st.schedule!.fetchedAt.toLocal();
      return Column(children: [
        card,
        Text('${st.note} · Сохранённое расписание · ${shortDate(checked)} ${hhmm(checked)} по времени устройства'),
      ]);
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
        metrics: showMetrics ? metrics : null,
      );
    }
    final (
      IconData icon,
      String title,
      String message,
      bool retry,
    ) = switch (st.status) {
      DayStatus.noGroup => (
        Icons.search_off_rounded,
        'Расписание не найдено',
        'Группа ${store.settings.group} не найдена в расписании на сегодня.',
        false,
      ),
      DayStatus.notPublished => (
        Icons.hourglass_empty_rounded,
        'Расписание пока отсутствует',
        st.note ?? 'Колледж публикует расписание только на ближайшие дни. Потяните вниз, чтобы проверить ещё раз.',
        false,
      ),
      DayStatus.archiveUnavailable => (
        Icons.history_toggle_off_rounded,
        'Архив недоступен',
        'Старое расписание не сохранено на устройстве, а сайт его больше не публикует.',
        false,
      ),
      DayStatus.offline => (
        Icons.wifi_off_rounded,
        'Нет интернета',
        st.note ?? 'Проверьте подключение и попробуйте ещё раз.',
        true,
      ),
      _ => (
        Icons.error_outline_rounded,
        'Не удалось загрузить',
        st.note ?? 'Что-то пошло не так. Попробуйте ещё раз.',
        true,
      ),
    };
    final canMark =
        st.status == DayStatus.dayOff || st.status == DayStatus.noGroup;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HeroSurface(
          revision: (day, st.status, st.note, st.reason),
          tone: calm,
          header: hdr,
          footer: showMetrics ? metrics(calm, true) : null,
          child: Row(
            children: [
              IconBox(icon: icon, size: 48),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  title,
                  style: tt.titleLarge?.copyWith(
                    color: calm.fg,
                    fontWeight: JournalType.heading,
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const JournalInsets.fromLTRB(16, 16, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message,
                style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (canMark)
                Padding(
                  padding: const JournalInsets.only(top: 12),
                  child: FilledButton.tonalIcon(
                    onPressed: () => showRestDayMarkMenu(context, day),
                    icon: const Icon(Icons.bookmark_add_outlined),
                    label: Text(
                      store.markFor(day, 0) == null
                          ? 'Добавить пометку'
                          : 'Изменить пометку',
                    ),
                  ),
                ),
              if (retry)
                Padding(
                  padding: const JournalInsets.only(top: 8),
                  child: FilledButton.tonal(
                    onPressed: () => _load(force: true),
                    child: const Text('Повторить'),
                  ),
                ),
            ],
          ),
        ),
      ],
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
              child: Column(
                children: [
                  for (var i = 0; i < marks.length; i++)
                    SegmentCard(
                      index: i,
                      count: marks.length,
                      color: context.cs.surfaceContainer,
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
                            : '${marks[i].lesson} пара',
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

/// Завтра: сколько пар и когда начало. Берётся из сохранённых расписаний, без ожидания сети.
class _Tomorrow extends StatelessWidget {
  const _Tomorrow({
    required this.store,
    required this.schedules,
    required this.date,
    required this.onDay,
  });
  final AppStore store;
  final Map<String, DaySchedule> schedules;
  final DateTime date;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final sched = schedules[ymd(date)];
    String title;
    String sub;
    final missing = store.missingPublication(store.settings.group, date);
    final reason = defaultRestReason(
      date,
      now: missing,
      unpublished: missing != null,
      hasSlots: sched?.slots.isNotEmpty == true,
    );
    if (reason != null && sched == null) {
      title = 'Возможно, выходной';
      sub = reason == RestReason.possible
          ? 'Проверить после 16:00 по Минску'
          : 'Нет подтверждённого расписания';
    } else if (sched != null && sched.slots.isEmpty) {
      title = 'Выходной';
      sub = 'Пар нет, можно отдохнуть';
    } else if (sched == null) {
      title = 'Расписания пока нет';
      sub = 'Расписание ещё не загружено';
    } else {
      final profile = store.bellProfileFor(date);
      final first = [...sched.slots]
        ..sort((a, b) => a.number.compareTo(b.number));
      final bell = profile[first.first.number];
      title = pairsText(sched.slots.length);
      final name = first.first.subjects.join(' / ');
      sub = [if (bell != null) 'с ${fmtMin(bell.start)}', name].join(' · ');
    }
    final cs = context.cs;
    final tt = context.tt;
    return Material(
      color: cs.surfaceContainer,
      borderRadius: const BorderRadius.only(
        topLeft: Radius.circular(28),
        topRight: Radius.circular(28),
        bottomRight: Radius.circular(28),
        bottomLeft: Radius.circular(16),
      ),
      clipBehavior: Clip.antiAlias,
      child: Stack(
        children: [
          Positioned(
            right: -40,
            bottom: -40,
            child: IgnorePointer(
              child: Container(
                height: 156,
                width: 156,
                decoration: ShapeDecoration(
                  color: cs.primary.withValues(alpha: .08),
                  shape: expressiveShape(JournalShape.softCookie),
                ),
              ),
            ),
          ),
          InkWell(
            onTap: () => onDay(date),
            child: Padding(
              padding: const JournalInsets.all(JournalLayout.cardPad),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Завтра · ${weekdayName(date).toLowerCase()}',
                          style: tt.labelMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 8),
                        LayoutBuilder(
                          builder: (context, box) {
                            final narrowPane =
                                usesLandscapeLayout(context) &&
                                box.maxWidth < 260;
                            return Text(
                              title,
                              style:
                                  (narrowPane
                                          ? tt.headlineSmall
                                          : tt.headlineLarge)
                                      ?.copyWith(color: cs.onSurface),
                            );
                          },
                        ),
                        Text(
                          sub,
                          style: tt.bodyMedium?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  CookieIcon(
                    icon: Icons.chevron_right_rounded,
                    size: 52,
                    bg: cs.surfaceContainerHigh,
                    fg: cs.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Неделя одним взглядом: шесть учебных дней, у каждого число пар. Сегодняшний день выделен.
class _Week extends StatelessWidget {
  const _Week({
    required this.store,
    required this.schedules,
    required this.today,
    required this.onDay,
  });
  final AppStore store;
  final Map<String, DaySchedule> schedules;
  final DateTime today;
  final ValueChanged<DateTime> onDay;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final tt = context.tt;
    final monday = addDays(today, -(today.weekday - 1));
    final absentDays = <String>{for (final a in store.absences) ymd(a.date)};
    return Row(
      children: [
        for (var i = 0; i < 6; i++) ...[
          if (i > 0) const SizedBox(width: 4),
          Expanded(
            child: Builder(
              builder: (context) {
                final d = addDays(monday, i);
                final sel = sameDay(d, today);
                final sched = schedules[ymd(d)];
                final n = sched?.slots.length;
                final bg = sel ? cs.primary : cs.surfaceContainerLow;
                final fg = sel ? cs.onPrimary : cs.onSurface;
                final muted = sel ? cs.onPrimary : cs.onSurfaceVariant;
                return Semantics(
                  button: true,
                  label:
                      '${weekdayName(d)}, ${n == null ? 'расписание не загружено' : pairsText(n)}',
                  excludeSemantics: true,
                  child: Material(
                    color: bg,
                    borderRadius: BorderRadius.circular(100),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () {
                        Haptics.selection();
                        onDay(d);
                      },
                      child: Padding(
                        padding: const JournalInsets.symmetric(vertical: 10),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                weekdayShort(d),
                                style: tt.labelMedium?.copyWith(
                                  color: isWeekend(d) && !sel
                                      ? cs.error
                                      : muted,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${d.day}',
                                style: tt.titleMedium?.copyWith(
                                  color: fg,
                                  fontWeight: JournalType.heading,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                n == null ? '–' : '$n',
                                style: tt.labelLarge?.copyWith(
                                  color: sel ? cs.onPrimary : cs.primary,
                                  fontWeight: JournalType.heading,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: absentDays.contains(ymd(d))
                                      ? (sel
                                            ? cs.onPrimary
                                            : absenceAccent(
                                                context,
                                                excused: false,
                                              ))
                                      : const Color(0x00000000),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ],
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
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const SectionHeader('Отметки'),
          JournalRow(
            padding: const JournalInsets.symmetric(vertical: 10),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Последние отметки',
          trailing: 'Все отметки',
          onTap: () => onTab(2),
        ),
        for (var i = 0; i < shown.length; i++)
          SegmentCard(
            index: i,
            count: shown.length,
            onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
              builder: (_) => SubjectPage(subject: shown[i].subject),
            )),
            child: JournalRow(
              padding: const JournalInsets.symmetric(
                horizontal: 12,
                vertical: 6,
              ),
              leading: NumberBadge(
                '${shown[i].value}',
                tone: gradeTone(context, shown[i].value),
                size: 42,
                round: false,
              ),
              title: shown[i].subject,
              subtitle: shown[i].kind.isEmpty
                  ? longDate(shown[i].date)
                  : shown[i].kind,
              trailing: shown[i].kind.isEmpty
                  ? null
                  : Text(
                      shortDate(shown[i].date),
                      style: context.tt.labelMedium?.copyWith(
                        color: context.cs.onSurfaceVariant,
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
        'До лимита месяца осталось ${hoursText(kMonthLimit - month)}',
      if (semLevel == LimitLevel.reached)
        'Лимит семестра достигнут: $sem из $kSemesterLimit ч',
      if (semLevel == LimitLevel.near)
        'До лимита семестра осталось ${hoursText(kSemesterLimit - sem)}',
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
                borderRadius: BorderRadius.circular(100),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Haptics.selection();
                    onTab(3);
                  },
                  child: Padding(
                    padding: const JournalInsets.fromLTRB(14, 12, 12, 12),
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

    final Widget body;
    if (open.isEmpty) {
      body = JournalRow(
        padding: const JournalInsets.symmetric(vertical: 10),
        leading: IconBox(
          icon: store.tasks.isEmpty
              ? Icons.add_task_rounded
              : Icons.task_alt_rounded,
        ),
        title: store.tasks.isEmpty ? 'Добавьте первое задание' : 'Всё сделано',
        subtitle: store.tasks.isEmpty
            ? 'Домашнее задание и заметки со сроком'
            : 'Невыполненных заданий нет',
        onTap: () =>
            store.tasks.isEmpty ? showTaskSheet(context) : _openAll(context),
      );
    } else {
      final shown = open.take(3).toList();
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < shown.length; i++)
            SegmentCard(
              key: ValueKey('home-task-${shown[i].id}'),
              index: i,
              count: shown.length,
              onTap: () {
                showTaskSheet(context, edit: shown[i]);
              },
              child: TaskSummary(task: shown[i], store: store),
            ),
          if (open.length > 3)
            Padding(
              padding: const JournalInsets.only(top: 2, left: 4),
              child: Text(
                'и ещё ${open.length - 3}',
                style: tt.bodySmall?.copyWith(color: cs.onSurfaceVariant),
              ),
            ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          'Ближайшие задания',
          trailing: store.tasks.isEmpty ? null : trailing,
          trailingColor: trailingColor,
          onTap: store.tasks.isEmpty ? null : () => _openAll(context),
        ),
        body,
      ],
    );
  }
}
