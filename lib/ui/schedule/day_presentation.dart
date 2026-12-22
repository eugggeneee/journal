import '../../core/dates.dart';
import '../../data/store.dart';
import '../../logic/schedule/day_rules.dart';
import '../../logic/schedule/schedule_service.dart';

/// The full calendar and the Home preview must agree about the same day,
/// including a missing publication and newer changes from background checks.
DayState? displayedScheduleDay(
  AppStore store,
  DateTime date,
  DayState? loaded,
) {
  final group = store.settings.group;
  final missing = store.missingPublication(group, date);
  final cached = store.cachedSchedule(group, date);
  final observed = missing == null ? loaded : unpublishedDay(date, missing);
  final previous = observed?.schedule;
  if (cached != null &&
      (previous == null || !identical(cached, previous)) &&
      (previous == null || !cached.fetchedAt.isBefore(previous.fetchedAt))) {
    return DayState(DayStatus.ok, schedule: cached);
  }
  if (previous != null &&
      (previous.group != group || !sameDay(previous.date, date))) {
    return const DayState(
      DayStatus.error,
      note: 'Не удалось подтвердить расписание на эту дату.',
    );
  }
  return observed;
}

typedef ScheduleDayCopy = ({String title, String? eyebrow, String message});

/// Shared language for all empty states. In particular, a missing group,
/// a failed request and an inferred rest day are not confirmed holidays.
ScheduleDayCopy scheduleDayCopy(DayState? state, String group) {
  if (state == null) {
    return (
      title: 'Загружаем расписание дня…',
      eyebrow: null,
      message: 'На это может уйти несколько секунд.',
    );
  }
  final note = state.note;
  return switch (state.status) {
    DayStatus.ok => (
      title: 'Занятий нет',
      eyebrow: null,
      message: 'В расписании на этот день нет пар.',
    ),
    DayStatus.dayOff => (
      title: state.reason == null ? 'Выходной' : 'Возможно, выходной',
      eyebrow: switch (state.reason) {
        RestReason.sunday => 'Нет подтверждённого расписания',
        null => null,
        _ => 'Расписание не опубликовано',
      },
      message: state.showNote && note != null
          ? note
          : switch (state.reason) {
              RestReason.possible =>
                'После 16:00 по Минску проверьте расписание ещё раз.',
              null =>
                'Занятий нет. Можно отдохнуть или подготовиться к неделе.',
              _ => 'Если колледж опубликует пары позже, они появятся здесь после обновления.',
            },
    ),
    DayStatus.noGroup => (
      title: 'Выберите свою группу',
      eyebrow: 'Расписание не найдено',
      message:
          'Группа $group не найдена на эту дату. Проверьте номер группы или выберите другую.',
    ),
    DayStatus.notPublished => (
      title: 'Ещё не готово',
      eyebrow: 'Расписание не опубликовано',
      message: note ?? 'Колледж пока не выложил пары на этот день. Загляните позже или обновите расписание.',
    ),
    DayStatus.archiveUnavailable => (
      title: 'Архив недоступен',
      eyebrow: null,
      message: 'Старое расписание не сохранено на устройстве, а сайт его больше не публикует.',
    ),
    DayStatus.offline => (
      title: 'Нет интернета',
      eyebrow: 'Нет сети',
      message: note ?? 'Подключитесь к сети и повторите.',
    ),
    DayStatus.error => (
      title: 'Не удалось загрузить',
      eyebrow: 'Ошибка загрузки',
      message: note ?? 'Не удалось подтвердить расписание. Повторите позже.',
    ),
  };
}
