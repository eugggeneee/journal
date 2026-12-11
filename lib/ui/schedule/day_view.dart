import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../../logic/schedule/schedule_service.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/components/expressive.dart';
import '../kit/components/shapes.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../settings/group_picker.dart';
import '../tour/tour_anchor.dart';
import '../tour/tour_steps.dart';
import 'lesson_sheet.dart';
import 'day_actions.dart';
import 'day_timeline.dart';
import 'marks.dart';
import 'rest_day.dart';

/// Один день расписания: панель дня, лента пар и состояния без пар.
class DayView extends StatefulWidget {
  const DayView({
    super.key,
    required this.date,
    this.refresh = 0,
    required this.onJump,
    this.tourAnchorsEnabled = true,
  });
  final DateTime date;
  final int refresh;
  final bool tourAnchorsEnabled;

  /// Открыть другой день (например, ближайший учебный из карточки выходного).
  final ValueChanged<DateTime> onJump;

  @override
  State<DayView> createState() => _DayViewState();
}

class _DayViewState extends State<DayView> {
  DayState? _st;
  bool _started = false;
  int _gen = 0;
  Timer? _tick;
  late int _sampledMinute;
  int? _selectedLesson;

  int _minuteOf(DateTime now) => now.hour * 60 + now.minute;

  @override
  void initState() {
    super.initState();
    _sampledMinute = _minuteOf(journalNow());
    // Сегодня: раз в полминуты обновляем карточку «Сейчас» и шкалу дня.
    if (sameDay(widget.date, today())) {
      _tick = Timer.periodic(Motion.refreshTick, (_) {
        if (!mounted ||
            WidgetsBinding.instance.lifecycleState !=
                AppLifecycleState.resumed) {
          return;
        }
        final minute = _minuteOf(journalNow());
        if (minute != _sampledMinute) {
          setState(() => _sampledMinute = minute);
        }
      });
    }
  }

  @override
  void didUpdateWidget(DayView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refresh != oldWidget.refresh) _load(force: true);
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<void> _load({bool force = false}) async {
    final store = StoreScope.of(context);
    final repo = StoreScope.repoOf(context);
    final gen = ++_gen;
    final cached = store.cachedSchedule(store.settings.group, widget.date);
    if (force && cached == null && _st != null && _st?.status != DayStatus.ok) {
      setState(() => _st = null);
    }
    if (cached != null && _st == null)
      _st = DayState(DayStatus.ok, schedule: cached, fromCache: true);
    final st = await repo
        .load(widget.date, force: force)
        .catchError((_) => const DayState(DayStatus.error));
    if (!mounted || gen != _gen) return;
    setState(() => _st = st);
  }

  Future<void> _refreshFromPull() {
    TourScope.report(context, TourTarget.pullRefresh);
    return _load(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final st = _st;
    final schedule = st?.schedule;
    if (st?.status == DayStatus.ok && schedule != null) {
      final slots = schedule.slots;
      return LayoutBuilder(
        builder: (context, box) {
          // Размер колонки определяется после вычета боковой навигации и
          // безопасных областей, а не только по ширине окна.
          if (box.maxWidth < 720 || slots.isEmpty)
            return _dayList(store, st!, schedule);
          final now = journalNow();
          final mins = now.hour * 60 + now.minute;
          final active = sameDay(widget.date, now)
              ? slots.where((slot) {
                  final bell = store.bellFor(widget.date, slot.number);
                  return bell != null && mins >= bell.start && mins < bell.end;
                }).firstOrNull
              : null;
          final selected =
              slots
                  .where((slot) => slot.number == _selectedLesson)
                  .firstOrNull ??
              active ??
              slots.first;
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                flex: 11,
                child: _dayList(
                  store,
                  st!,
                  schedule,
                  selectedLesson: selected.number,
                  onOpenLesson: (slot) {
                    setState(() => _selectedLesson = slot.number);
                  },
                ),
              ),
              Expanded(
                flex: 9,
                child: Padding(
                  padding: const JournalInsets.fromLTRB(0, 12, 16, 16),
                  child: Material(
                    color: context.cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(28),
                    clipBehavior: Clip.antiAlias,
                    child: LessonDetails(
                      key: ValueKey('detail-${selected.number}'),
                      date: widget.date,
                      slot: selected,
                      inline: true,
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      );
    }

    return RefreshIndicator(
      onRefresh: _refreshFromPull,
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: [
          SliverToBoxAdapter(
            child: Padding(
              padding: const JournalInsets.fromLTRB(16, 8, 16, 0),
              child: TourAnchor(
                target: TourTarget.pullRefresh,
                enabled: widget.tourAnchorsEnabled,
                child: _Heading(
                  widget.date,
                  detail: st?.status == DayStatus.dayOff
                      ? 'Занятий нет'
                      : 'Данные расписания дня',
                ),
              ),
            ),
          ),
          if (st?.status != DayStatus.dayOff && st?.status != DayStatus.noGroup)
            SliverToBoxAdapter(
              child: Padding(
                padding: const JournalInsets.symmetric(horizontal: 16),
                child: MarksSection(
                  date: widget.date,
                  store: store,
                  slots: const [],
                ),
              ),
            ),
          if (st == null)
            const SliverToBoxAdapter(
              child: _DayLoading(key: ValueKey('day-loading')),
            )
          else
            SliverFillRemaining(
              hasScrollBody: false,
              child: KeyedSubtree(
                key: ValueKey('day-${st.status.name}'),
                child: _DayArrival(child: _statusPanel(context, store, st)),
              ),
            ),
        ],
      ),
    );
  }

  Widget _dayList(
    AppStore store,
    DayState st,
    DaySchedule schedule, {
    int? selectedLesson,
    ValueChanged<LessonSlot>? onOpenLesson,
  }) {
    final date = widget.date;
    final slots = schedule.slots;
    final cachedWarning = st.fromCache && st.note != null;
    final status = st.fromCache
        ? 'Сохранено на устройстве'
        : 'Обновлено в ${hhmm(schedule.fetchedAt)}';

    return RefreshIndicator(
      onRefresh: _refreshFromPull,
      child: ListView(
        scrollCacheExtent: TourScope.maybeOf(context)?.active == true
            ? const ScrollCacheExtent.pixels(5000)
            : null,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const JournalInsets.fromLTRB(16, 8, 16, 24),
        children: [
          TourAnchor(
            target: TourTarget.pullRefresh,
            enabled: widget.tourAnchorsEnabled,
            child: _DayArrival(
              child: DayToolbar(date: date, slots: slots, store: store),
            ),
          ),
          if (cachedWarning)
            _CacheBanner(offline: st.note!.startsWith('Нет сети')),
          MarksSection(date: date, store: store, slots: slots),
          DayTimeline(
            date: date,
            slots: slots,
            store: store,
            now: journalNow(),
            selectedLesson: selectedLesson,
            onOpenLesson: onOpenLesson,
            cachedWarning: cachedWarning,
            tourAnchorsEnabled: widget.tourAnchorsEnabled,
          ),
          Padding(
            padding: const JournalInsets.only(top: 12),
            child: Text(
              status,
              textAlign: TextAlign.center,
              style: context.tt.bodySmall?.copyWith(
                color: context.cs.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _statusPanel(BuildContext context, AppStore store, DayState st) {
    switch (st.status) {
      case DayStatus.ok:
        return const SizedBox.shrink();
      case DayStatus.dayOff:
        final inferred = st.reason == RestReason.deadline;
        return RestDay(
          date: widget.date,
          store: store,
          onJump: widget.onJump,
          icon: Icons.light_mode_outlined,
          title: 'Выходной',
          eyebrow: inferred
              ? 'Расписание не опубликовано'
              : '${weekdayName(widget.date)} · пар нет',
          message: st.showNote && st.note != null
              ? st.note!
              : inferred
              ? 'Расписание на день не опубликовано. День показан как выходной до следующей проверки.'
              : store.markFor(widget.date, 0) != null
              ? 'К дню сохранена пометка. Она видна только на этом устройстве.'
              : 'Занятий нет. Можно отдохнуть или подготовиться к неделе.',
          recap: true,
        );
      case DayStatus.noGroup:
        return RestDay(
          date: widget.date,
          store: store,
          onJump: widget.onJump,
          icon: Icons.groups_outlined,
          title: 'Выберите свою группу',
          eyebrow: 'Расписание не найдено',
          message:
              'Для группы ${store.settings.group} на эту дату занятий нет. Проверьте номер группы или выберите другую.',
          onChooseGroup: () => openGroupPicker(context),
        );
      case DayStatus.notPublished:
        return ExpressiveState(
          icon: Icons.hourglass_empty_rounded,
          shape: JournalShape.softCookie,
          startAligned: true,
          highlighted: true,
          eyebrow: 'Расписание не опубликовано',
          title: 'Ещё не готово',
          message: st.note ?? 'Колледж пока не выложил пары на этот день. Загляните позже или обновите расписание.',
          action: FilledButton.tonalIcon(
            onPressed: () => _load(force: true),
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Проверить снова'),
          ),
        );
      case DayStatus.archiveUnavailable:
        return const ExpressiveState(
          icon: Icons.history_toggle_off_rounded,
          startAligned: true,
          title: 'Архив недоступен',
          message: 'Старое расписание не сохранено на устройстве, а сайт его больше не публикует.',
        );
      case DayStatus.offline:
      case DayStatus.error:
        return ExpressiveState(
          startAligned: true,
          icon: st.status == DayStatus.offline
              ? Icons.wifi_off_rounded
              : Icons.error_outline_rounded,
          eyebrow: st.status == DayStatus.offline
              ? 'Нет сети'
              : 'Ошибка загрузки',
          title: 'Не удалось загрузить',
          message: st.note ?? 'Проверьте подключение и попробуйте ещё раз.',
          action: FilledButton.tonal(
            onPressed: () => _load(force: true),
            child: const Text('Повторить'),
          ),
        );
    }
  }
}

/// Только короткий отклик статуса или заголовка; сам список не смещается
/// и не ждёт анимацию для прокрутки, фокуса или нажатия.
class _DayArrival extends StatelessWidget {
  const _DayArrival({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final duration = context.motion(Motion.short);
    if (duration == Duration.zero) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: .86, end: 1),
      duration: duration,
      curve: Motion.effects,
      builder: (_, alpha, child) => Opacity(opacity: alpha, child: child),
      child: child,
    );
  }
}

class _Heading extends StatelessWidget {
  const _Heading(this.date, {required this.detail});
  final DateTime date;
  final String detail;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.only(bottom: 20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Semantics(
          header: true,
          child: Text(longDate(date), style: context.tt.headlineMedium),
        ),
        const SizedBox(height: 4),
        Text(
          detail,
          style: context.tt.bodySmall?.copyWith(
            color: context.cs.onSurfaceVariant,
          ),
        ),
      ],
    ),
  );
}

class _CacheBanner extends StatelessWidget {
  const _CacheBanner({required this.offline});
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    final bg = offline ? cs.errorContainer : cs.surfaceContainerHigh;
    final fg = offline ? cs.onErrorContainer : cs.onSurface;
    return Padding(
      padding: const JournalInsets.only(bottom: 16),
      child: Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(28),
          ),
          child: Padding(
            padding: const JournalInsets.all(16),
            child: Row(
              children: [
                CookieIcon(
                  icon: offline
                      ? Icons.wifi_off_rounded
                      : Icons.cloud_off_outlined,
                  size: 48,
                  bg: offline ? cs.error : cs.surfaceContainer,
                  fg: offline ? cs.onError : fg,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        offline ? 'Нет сети' : 'Сайт недоступен',
                        style: context.tt.titleMedium?.copyWith(color: fg),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Показано сохранённое расписание. Потяните вниз, чтобы обновить его.',
                        style: context.tt.bodySmall?.copyWith(color: fg),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _DayLoading extends StatelessWidget {
  const _DayLoading({super.key});

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.fromLTRB(16, 0, 16, 24),
    child: Column(
      children: [
        for (var i = 0; i < 3; i++) ...[
          ExcludeSemantics(
            child: Container(
              width: double.infinity,
              decoration: BoxDecoration(
                color: context.cs.surfaceContainer,
                borderRadius: BorderRadius.circular(28),
              ),
              padding: const JournalInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (width, height) in [
                    (0.23, 8.0),
                    (0.62, 12.0),
                    (0.42, 8.0),
                  ]) ...[
                    if (width != .23) const SizedBox(height: 8),
                    FractionallySizedBox(
                      widthFactor: width,
                      child: Container(
                        height: height,
                        decoration: BoxDecoration(
                          color: context.cs.surfaceContainerHighest,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
        ],
        const SizedBox(height: 16),
        const _LoadingMotif(),
        const SizedBox(height: 12),
        Semantics(
          liveRegion: true,
          child: const Text('Загружаем расписание дня…'),
        ),
      ],
    ),
  );
}

class _LoadingMotif extends StatefulWidget {
  const _LoadingMotif();

  @override
  State<_LoadingMotif> createState() => _LoadingMotifState();
}

class _LoadingMotifState extends State<_LoadingMotif>
    with SingleTickerProviderStateMixin {
  late final _phase = AnimationController(vsync: this);
  late final _rotation = _phase.drive(
    Tween(begin: -.065, end: 0.0).chain(CurveTween(curve: Motion.standard)),
  );
  bool _appeared = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (context.reduceMotion || !TickerMode.valuesOf(context).enabled) {
      _phase.value = 1;
      _appeared = true;
    } else if (!_appeared) {
      // Небольшой поворот при появлении, затем статичная форма. Медленная
      // сеть не должна удерживать кадры и не мешает переключать дату.
      _appeared = true;
      _phase.duration = Motion.shapeMorph;
      _phase.forward();
    }
  }

  @override
  void dispose() {
    _phase.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: 72,
        child: Stack(
          alignment: Alignment.center,
          children: [
            RotationTransition(
              turns: _rotation,
              child: AnimatedBuilder(
                animation: _phase,
                builder: (context, child) {
                  final phase = _phase.value;
                  final from = expressiveShape(JournalShape.softCookie);
                  final to = expressiveShape(JournalShape.cookie);
                  final progress = (phase <= .5 ? phase : 1 - phase) * 2;
                  return DecoratedBox(
                    decoration: ShapeDecoration(
                      color: cs.primaryContainer,
                      shape: ShapeBorder.lerp(
                        from,
                        to,
                        Curves.easeInOut.transform(progress),
                      )!,
                    ),
                    child: child,
                  );
                },
                child: const SizedBox.square(dimension: 72),
              ),
            ),
            DecoratedBox(
              decoration: ShapeDecoration(
                color: cs.primary,
                shape: expressiveShape(JournalShape.cookie),
              ),
              child: const SizedBox.square(dimension: 40),
            ),
          ],
        ),
      ),
    );
  }
}
