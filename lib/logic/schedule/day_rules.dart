import '../../core/dates.dart';

/// После этого часа пятницы отсутствие субботнего расписания считается
/// подтверждённым выходным. До дедлайна сайт ещё может опубликовать пары.
const kSaturdayDeadlineHour = 18;

enum RestReason { sunday, saturdayNoLessons, deadline }

/// Возвращает штатную причину выходного или `null`, если день ещё может быть
/// учебным либо является обычным будним днём.
///
/// Наличие сохранённых пар всегда имеет приоритет: даже воскресенье с данными
/// в кэше должно отображаться как расписание.
RestReason? defaultRestReason(DateTime date, {required bool hasSlots, DateTime? now}) {
  if (hasSlots) return null;
  final d = dateOnly(date);
  final n = now ?? journalNow();
  if (d.weekday == DateTime.sunday) return RestReason.sunday;
  if (d.weekday != DateTime.saturday) return null;
  if (d.isBefore(dateOnly(n))) return RestReason.saturdayNoLessons;

  final deadline = DateTime(d.year, d.month, d.day - 1, kSaturdayDeadlineHour);
  return n.isBefore(deadline) ? null : RestReason.saturdayNoLessons;
}
