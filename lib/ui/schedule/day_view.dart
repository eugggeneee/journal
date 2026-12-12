import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../../logic/schedule/schedule_service.dart';
import '../app/scope.dart';
import '../kit/animation/motion.dart';
import '../kit/animation/visible_clock.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../settings/group_picker.dart';
import 'lesson_sheet.dart';
import 'day_actions.dart';
import 'day_timeline.dart';
import 'marks.dart';
import 'rest_day.dart';
import 'schedule_changes_sheet.dart';
import 'schedule_date_heading.dart';
import 'schedule_state_panel.dart';

/// Один день расписания: панель дня, лента пар и состояния без пар.
class DayView extends StatefulWidget {
  const DayView({
    super.key,
    required this.date,
    this.refresh = 0,
    required this.onJump,
    this.visible = true,
  });
  final DateTime date;
  final int refresh;
  final bool visible;

  /// Открыть другой день (например, ближайший учебный из карточки выходного).
  final ValueChanged<DateTime> onJump;

  @override
  State<DayView> createState() => _DayViewState();
}

class _DayViewState extends State<DayView> with VisibleClock<DayView> {
  DayState? _st;
  bool _started = false;
  int _gen = 0;
  late DateTime _sampled = journalNow();
  int? _selectedLesson;

  @override
  bool get clockContentVisible => widget.visible;

  @override
  Duration? nextClockTick(DateTime now) =>
      sameDay(widget.date, now) ? Motion.refreshTick : null;

  @override
  void onVisibleClock(DateTime now, {required bool resumed}) {
    if (!sameDay(_sampled, now) ||
        _sampled.hour != now.hour ||
        _sampled.minute != now.minute) {
      setState(() => _sampled = now);
    }
  }

  @override
  void didUpdateWidget(DayView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.refresh != oldWidget.refresh) _load(force: true);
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
    _st = st;
    if (visibleClockActive) setState(() {});
  }

  Future<void> _refreshFromPull() {
    return _load(force: true);
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final observed = _st;
    final cached = store.cachedSchedule(store.settings.group, widget.date);
    // Warm refreshes can finish while this page stays mounted. Follow the
    // latest verified cache, even when the previous visible state was empty.
    final previous = observed?.schedule;
    final st =
        cached != null &&
            (previous == null || !identical(cached, previous)) &&
            (previous == null || !cached.fetchedAt.isBefore(previous.fetchedAt))
        ? DayState(DayStatus.ok, schedule: cached)
        : observed;
    final schedule = st?.schedule;
    if (st?.status == DayStatus.ok &&
        schedule != null &&
        schedule.slots.isNotEmpty) {
      final slots = schedule.slots;
      return LayoutBuilder(
        builder: (context, box) {
          // Размер колонки определяется после вычета боковой навигации и
          // безопасных областей, а не только по ширине окна.
          if (box.maxWidth < 720 ||
              ScheduleDateHeading.shortLandscapeOf(context)) {
            return _dayList(store, st!, schedule);
          }
          final now = _sampled;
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
        key: const ValueKey('fixed-schedule-viewport'),
        primary: false,
        // The one sliver is always exactly one viewport tall. Allow a pull
        // signal to trigger RefreshIndicator, but never move the day card.
        physics: const ClampingScrollPhysics(
          parent: AlwaysScrollableScrollPhysics(),
        ),
        slivers: [
          SliverFillViewport(
            delegate: SliverChildListDelegate.fixed([
              KeyedSubtree(
                key: ValueKey('day-${st?.status.name ?? 'loading'}'),
                child: _DayArrival(child: _statusPanel(context, store, st)),
              ),
            ]),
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
        : st.note ?? 'Обновлено в ${hhmm(schedule.fetchedAt)}';

    return RefreshIndicator(
      onRefresh: _refreshFromPull,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const JournalInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _DayArrival(
            child: DayToolbar(date: date, slots: slots, store: store),
          ),
          if (cachedWarning)
            _CacheBanner(offline: st.note!.startsWith('Нет сети')),
          if (schedule.previousSlots != null)
            Padding(
              padding: const JournalInsets.only(bottom: 8),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: ScheduleChangesButton(schedule: schedule, store: store),
              ),
            ),
          MarksSection(date: date, store: store, slots: slots),
          DayTimeline(
            date: date,
            slots: slots,
            store: store,
            now: _sampled,
            selectedLesson: selectedLesson,
            onOpenLesson: onOpenLesson,
            cachedWarning: cachedWarning,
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

  Widget _statusPanel(BuildContext context, AppStore store, DayState? st) {
    final date = widget.date;
    final marks = [
      if (store.marksOn(date).isNotEmpty)
        MarksSection(date: date, store: store, slots: const []),
    ];
    if (st == null) {
      return ScheduleStatePanel(
        date: date,
        icon: Icons.schedule_rounded,
        title: 'Загружаем расписание дня…',
        message: 'На это может уйти несколько секунд.',
        loading: true,
        details: marks,
      );
    }
    switch (st.status) {
      case DayStatus.ok:
        return RestDay(
          date: date,
          store: store,
          onJump: widget.onJump,
          icon: Icons.event_available_outlined,
          title: 'Занятий нет',
          message: 'В расписании на этот день нет пар.',
          topAction: st.schedule?.previousSlots == null
              ? null
              : ScheduleChangesButton(
                  schedule: st.schedule!,
                  store: store,
                  compact: ScheduleDateHeading.compactOf(context),
                ),
        );
      case DayStatus.dayOff:
        final inferred = st.reason == RestReason.deadline;
        return RestDay(
          date: date,
          store: store,
          onJump: widget.onJump,
          icon: Icons.light_mode_outlined,
          title: 'Выходной',
          eyebrow: inferred ? 'Расписание не опубликовано' : null,
          message: st.showNote && st.note != null
              ? st.note!
              : inferred
              ? 'День показан как выходной до следующей проверки.'
              : 'Занятий нет. Можно отдохнуть или подготовиться к неделе.',
          recap: true,
        );
      case DayStatus.noGroup:
        return RestDay(
          date: date,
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
        return ScheduleStatePanel(
          date: date,
          icon: Icons.hourglass_empty_rounded,
          eyebrow: 'Расписание не опубликовано',
          title: 'Ещё не готово',
          message: st.note ?? 'Колледж пока не выложил пары на этот день. Загляните позже или обновите расписание.',
          action: (
            icon: Icons.refresh_rounded,
            label: 'Проверить снова',
            run: () => _load(force: true),
          ),
          details: marks,
        );
      case DayStatus.archiveUnavailable:
        return ScheduleStatePanel(
          date: date,
          icon: Icons.history_toggle_off_rounded,
          title: 'Архив недоступен',
          message: 'Старое расписание не сохранено на устройстве, а сайт его больше не публикует.',
          details: marks,
        );
      case DayStatus.offline:
      case DayStatus.error:
        return ScheduleStatePanel(
          date: date,
          icon: st.status == DayStatus.offline
              ? Icons.wifi_off_rounded
              : Icons.error_outline_rounded,
          eyebrow: st.status == DayStatus.offline
              ? 'Нет сети'
              : 'Ошибка загрузки',
          title: 'Не удалось загрузить',
          message: st.note ?? 'Проверьте подключение и попробуйте ещё раз.',
          action: (
            icon: Icons.refresh_rounded,
            label: 'Повторить',
            run: () => _load(force: true),
          ),
          details: marks,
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
