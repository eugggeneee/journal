import '../../core/dates.dart';

enum RestReason { sunday, saturdayNoLessons, deadline, possible }

/// Calendar dates belong to the college, independent of the phone's time zone.
DateTime possibleRestFrom(DateTime date) =>
    minskInstant(addDays(date, -1), 13 * 60 + 30);
DateTime publicationDeadline(DateTime date) =>
    minskInstant(addDays(date, -1), 16 * 60);

bool isAfterPublicationDeadline(DateTime date, {DateTime? now}) =>
    !(now ?? journalNow()).isBefore(publicationDeadline(date));

/// Only a confirmed missing publication can turn a weekday into a rest day.
/// An empty cache, a failed request and a missing group are not evidence.
RestReason? defaultRestReason(
  DateTime date, {
  required bool hasSlots,
  DateTime? now,
  bool unpublished = false,
}) {
  if (hasSlots) return null;
  if (date.weekday == DateTime.sunday) return RestReason.sunday;
  final instant = now ?? journalNow();
  if (!unpublished || dayDiff(date, minskClock(instant)) < 0) return null;
  if (isAfterPublicationDeadline(date, now: instant)) {
    return date.weekday == DateTime.saturday
        ? RestReason.saturdayNoLessons
        : RestReason.deadline;
  }
  return instant.isBefore(possibleRestFrom(date)) ? null : RestReason.possible;
}

bool crossedPublicationBoundary(DateTime date, DateTime last, DateTime now) => [
  possibleRestFrom(date),
  publicationDeadline(date),
].any((cutoff) => last.isBefore(cutoff) && !now.isBefore(cutoff));
