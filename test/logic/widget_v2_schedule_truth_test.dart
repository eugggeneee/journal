import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/widget_catalog_v2.dart';
import 'package:journal/logic/widget_route.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final d = DateTime(2026, 12, 31);
  const allow = (personal: true, rooms: true);
  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings
      ..onboarded = true
      ..group = 'QA';
  });
  tearDown(() => store.dispose());
  test('all 128 subsets of day positions: exact native source, no invented segments, current/lock route parity', () {
    final profile = BellProfile(
      slots: {
        for (var n = 1; n <= 7; n++)
          n: BellSlot(
            start: 350 + 100 * n,
            end: 430 + 100 * n,
            breakStart: 385 + 100 * n,
            breakEnd: 395 + 100 * n,
          ),
      },
      lunchAfter: 3,
    );
    store.setBellProfile(kBellWeek, profile);
    for (var mask = 0; mask < 128; mask++) {
      final rows = [
        for (var n = 7; n > 0; n--)
          if ((mask & (1 << (n - 1))) != 0)
            LessonSlot(
              number: n,
              entries: [
                LessonEntry(
                  subject: 'Учебный предмет №$n',
                  room: 'А-$n',
                  teacher: 'не для виджета',
                ),
                if (n.isEven)
                  LessonEntry(
                    subject: 'Подгруппа Б №$n',
                    room: 'Б-$n',
                    teacher: 'скрыт',
                  ),
              ],
            ),
      ];
      final now = minskInstant(d, 600);
      final schedule = DaySchedule(
        group: 'QA',
        date: d,
        fetchedAt: now,
        slots: rows,
      );
      store.putSchedule(schedule, memoryOnly: true);
      final root = JournalWidgetSnapshot.build(store, now, policy: allow);
      Map facts(Map data) => (data['days'] as Map)[ymd(d)] as Map;
      final h = facts(root.home), l = facts(root.lock);
      final home = h['slots'] as List, lock = l['slots'] as List;
      expect(
        h['status'],
        mask == 0 ? 'empty' : 'scheduled',
        reason: 'mask $mask',
      );
      expect(h['timingValid'], mask != 0);
      expect(home.map((s) => s['number']), rows.reversed.map((s) => s.number));
      expect(lock.map((s) => s['number']), home.map((s) => s['number']));
      for (var i = 0; i < home.length; i++) {
        final s = home[i] as Map, safe = lock[i] as Map;
        final n = s['number'] as int;
        final b = profile[n]!;
        for (final k in [
          'number',
          'startMs',
          'endMs',
          'breakStartMs',
          'breakEndMs',
          'lunchAfter',
        ]) {
          expect(safe[k], s[k]);
        }
        expect(safe.containsKey('entries'), false);
        expect(
          (s['entries'] as List).map((e) => e['subject']),
          rows.reversed.elementAt(i).subjects,
        );
        expect(s['startMs'], minskInstant(d, b.start).millisecondsSinceEpoch);
        expect(s['endMs'], minskInstant(d, b.end).millisecondsSinceEpoch);
      }
      // Independent, half-open wall-clock oracle around every potential edge.
      for (var n = 1; n <= 7; n++) {
        final b = profile[n]!;
        for (final minute in [
          b.start - 1,
          b.start,
          b.breakStart! - 1,
          b.breakStart!,
          b.breakEnd! - 1,
          b.breakEnd!,
          b.end - 1,
          b.end,
        ]) {
          final t = minskInstant(d, minute);
          final snapshot = DaySchedule(
            group: 'QA',
            date: d,
            fetchedAt: t,
            slots: rows,
          );
          final expected =
              (mask & (1 << (n - 1))) != 0 &&
              minute >= b.start &&
              minute < b.end &&
              (minute < b.breakStart! || minute >= b.breakEnd!);
          final active = widgetActiveLesson(
            instant: t,
            group: 'QA',
            schedule: snapshot,
            bells: profile,
          );
          expect(
            active?.number,
            expected ? n : null,
            reason: 'mask=$mask minute=$minute',
          );
        }
      }
    }
  });
  test('unknown timing cannot open a live action even when one slot happens to be known', () {
    final t = minskInstant(d, 610);
    final slots = [
      for (final n in [2, 3])
        LessonSlot(
          number: n,
          entries: [LessonEntry(subject: 'Курс $n', room: 'А', teacher: 'Б')],
        ),
    ];
    final schedule = DaySchedule(
      group: 'QA',
      date: d,
      fetchedAt: t,
      slots: slots,
    );
    store.putSchedule(schedule, memoryOnly: true);
    for (final profile in [
      const BellProfile(slots: {2: BellSlot(start: 600, end: 650)}),
      const BellProfile(
        slots: {
          2: BellSlot(start: 600, end: 650),
          3: BellSlot(start: 620, end: 700),
        },
      ),
      const BellProfile(
        slots: {
          2: BellSlot(start: 600, end: 650),
          3: BellSlot(start: 700, end: 770, breakStart: 735),
        },
      ),
    ]) {
      store.setBellProfile(kBellWeek, profile);
      final model = JournalWidgetSnapshot.build(store, t, policy: allow);
      final day = ((model.home['days'] as Map)[ymd(d)] as Map);
      expect(day['timingValid'], false);
      expect((day['slots'] as List).length, 2);
      expect(
        widgetActiveLesson(
          instant: t,
          group: 'QA',
          schedule: schedule,
          bells: profile,
        ),
        isNull,
      );
    }
  });
}
