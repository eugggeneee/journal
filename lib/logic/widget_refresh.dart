import '../core/dates.dart';
import '../data/store.dart';
import 'schedule/schedule_service.dart';
import 'widget_catalog_v2.dart' show JournalWidgetSnapshot;

/// Bounded request from an installed widget. No arbitrary URL, group or
/// user data can be supplied by the platform action.
class WidgetRefreshRequest {
  const WidgetRefreshRequest._(this.day, this.requestId);

  static const taskName = 'eugggeneee.journal.widget.v2.refresh';
  final DateTime day;
  final String requestId;
  String get key => 'widgetV2RefreshResult:${ymd(day)}';

  static WidgetRefreshRequest? parse(
    Map<String, dynamic>? input,
    DateTime now,
  ) {
    final rawDay = input?['day'];
    final id = input?['requestId'];
    final at = input?['requestedAt'];
    if (at != null) {
      if (at is! int) return null;
      final elapsed = now.millisecondsSinceEpoch - at;
      if (elapsed < -5000 || elapsed > 60000) return null;
    }
    if (rawDay is! String ||
        rawDay.length != 10 ||
        id is! String ||
        !RegExp(r'^[A-Za-z0-9_-]{1,64}$').hasMatch(id)) {
      return null;
    }
    final day = parseYmd(rawDay);
    if (day == null || ymd(day) != rawDay) return null;
    final delta = dayDiff(day, minskClock(now));
    if (input?['selectedDay'] == true) {
      final monday = addDays(studyDay(now), 1 - studyDay(now).weekday);
      final offset = dayDiff(day, monday);
      if (offset < 0 || offset >= JournalWidgetSnapshot.daysInProjection)
        return null;
    } else if (delta < 0 || delta > 1) {
      return null;
    }
    return WidgetRefreshRequest._(day, id);
  }

  Map<String, String> result(String status) => {
    'requestId': requestId,
    'day': ymd(day),
    'status': status,
  };
}

String widgetRefreshStatus(DayState state, {required bool changed}) {
  if (state.status == DayStatus.ok) {
    if (state.fromCache && state.showNote) return 'error';
    return changed ? 'updated' : 'unchanged';
  }
  return switch (state.status) {
    DayStatus.notPublished ||
    DayStatus.noGroup ||
    DayStatus.dayOff ||
    DayStatus.archiveUnavailable => 'unavailable',
    DayStatus.offline || DayStatus.error => 'error',
    DayStatus.ok => 'unchanged',
  };
}

/// Limited widget-only configuration shared with WidgetKit, not the journal.
/// Calendar fields match the existing widget frames in the phone's clock.
Map<String, Object?> iosWidgetRefreshConfig(AppStore store, DateTime now) {
  Map<String, Object?> dayConfig(DateTime day) {
    final profile = store.bellProfileFor(day);
    return {
      'date': ymd(day),
      'dayStartMs': minskInstant(day, 0).millisecondsSinceEpoch,
      'dayEndMs': minskInstant(day, 1440).millisecondsSinceEpoch,
      'label': shortDate(day),
      'baseFetchMs': store
          .cachedSchedule(store.settings.group, day)
          ?.fetchedAt
          .millisecondsSinceEpoch,
      'lunchAfter': profile.lunchAfter,
      'bells': [
        for (int n = 1; n <= 7; n++)
          if (profile[n] case final bell? when bell.valid)
            {
              'number': n,
              'start': bell.start,
              'end': bell.end,
              'breakStart': bell.hasBreak ? bell.breakStart : null,
              'breakEnd': bell.hasBreak ? bell.breakEnd : null,
            },
      ],
    };
  }

  final study = studyDay(now), monday = addDays(study, 1 - study.weekday);
  final group =
      store.widgetV2Ready &&
      !store.recoveryRequired &&
      store.onboarded &&
      store.hasGroup;
  return {
    'schema': 1,
    'epoch': store.widgetEpoch,
    'group': group ? store.settings.group : null,
    'rooms': store.widgetV2Rooms,
    'times': true,
    'more': false,
    'highlight': true,
    'days': [
      if (group)
        for (int i = 0; i < JournalWidgetSnapshot.daysInProjection; i++)
          dayConfig(addDays(monday, i)),
    ],
  };
}
