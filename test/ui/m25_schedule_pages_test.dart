import 'package:flutter/rendering.dart' show RenderPhysicalShape;
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_parser.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/schedule/teacher_schedule_page.dart';
import 'package:journal/ui/schedule/week_agenda_reveal.dart';
import 'package:journal/ui/schedule/week_view.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

final monday = DateTime(2030, 3, 4);

class _Source extends ScheduleService {
  @override
  Future<FetchResult> download(DateTime date) async => FetchResult(
    FetchStatus.ok,
    page: ParsedPage(
      hasText: true,
      headerDates: {},
      rows: [
        for (final (pair, name) in [
          (1, 'А. А. Примеров'),
          (2, 'И. И. Примерова'),
        ])
          ParsedRow(
            '6312',
            pair,
            LessonEntry(subject: 'Практика', room: '101', teacher: name),
          ),
      ],
    ),
  );
}

class _Days extends ScheduleRepo {
  _Days(super.store) : super(service: _Source());

  @override
  Future<DayState> load(DateTime day, {bool force = false}) async => DayState(
    DayStatus.ok,
    schedule: DaySchedule(
      date: day,
      fetchedAt: day,
      group: '6312',
      slots: const [
        LessonSlot(
          number: 1,
          entries: [
            LessonEntry(
              subject: 'Практика',
              room: '101',
              teacher: 'А. А. Примеров',
            ),
          ],
        ),
      ],
    ),
  );
}

void main() {
  late AppStore store;
  late _Days repo;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.setGroup('6312');
    repo = _Days(store);
    final old = Motion.level;
    Motion.level = 0;
    addTearDown(() => Motion.level = old);
  });
  tearDown(() => store.dispose());

  Widget host(Widget child) => MaterialApp(
    theme: AppTheme.themeFor('default', Brightness.light),
    home: StoreScope(
      store: store,
      repo: repo,
      child: Scaffold(body: child),
    ),
  );

  for (final hz in [60, 120]) {
    final dt = Duration(microseconds: hz == 60 ? 16666 : 8333);
    testWidgets(
      'week stamp, disclosure and agenda use one rendered aperture: ${hz}Hz',
      (t) async {
        await t.pumpWidget(
          host(
            WeekView(
              selected: monday,
              refresh: 0,
              onOpenDay: (_) {},
              onShift: (_) {},
            ),
          ),
        );
        await t.pumpAndSettle();
        final toggle = find.byKey(ValueKey('week-toggle-${ymd(monday)}'));
        final stamp = find.byKey(ValueKey('week-date-${ymd(monday)}'));
        final agenda = find
            .ancestor(of: toggle, matching: find.byType(WeekAgendaReveal))
            .first;
        final arrow = find.descendant(
          of: toggle,
          matching: find.byType(ScheduleDisclosureTurn),
        );
        final physical = find
            .ancestor(of: stamp, matching: find.byType(PhysicalShape))
            .first;
        final frame = t.getRect(stamp);
        // Sample the material's actual clipped contour, not a target ShapeBorder.
        Set<int> sample() {
          final render = t.renderObject<RenderPhysicalShape>(physical);
          final path = render.clipper!.getClip(render.size);
          return {
            for (var y = 0; y < 52; y++)
              for (var x = 0; x < 52; x++)
                if (path.contains(Offset(x + .5, y + .5))) y * 52 + x,
          };
        }

        final h1 = t.getSize(agenda).height, s1 = sample();
        await t.tap(toggle);
        await t.pumpAndSettle();
        final h0 = t.getSize(agenda).height, s0 = sample();
        expect(h1, greaterThan(h0));
        expect(s1, isNot(s0));
        await t.tap(toggle);
        await t.pump();
        for (var i = 0; i < (hz == 60 ? 5 : 10); i++) {
          await t.pump(dt);
          final p = t.widget<ScheduleDisclosureTurn>(arrow).phase;
          expect(t.getSize(agenda).height, closeTo(h0 + (h1 - h0) * p, .01));
          expect(t.getRect(stamp), frame);
        }
        final mid = sample();
        expect(mid, isNot(s0));
        expect(mid, isNot(s1));
        await t.tap(toggle);
        await t.pump();
        expect(
          sample(),
          mid,
          reason: 'reversal begins at the exact displayed contour',
        );
        await t.pumpAndSettle();
        expect(sample(), s0);
        expect(t.hasRunningAnimations, isFalse);
        await t.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets('teacher button lends only its trailing shoulder to the picker', (
    t,
  ) async {
    await t.pumpWidget(host(TeacherSchedulePage(now: () => monday)));
    await t.pumpAndSettle();
    final button = find.byKey(const ValueKey('teacher-picker'));
    final rect = t.getRect(button);
    final focus = t.element(button);
    BorderRadius radius() {
      final s =
          t.widget<FilledButton>(button).style!.shape!.resolve({})!
              as RoundedRectangleBorder;
      return s.borderRadius.resolve(Directionality.of(focus));
    }

    final rest = radius();
    expect(rest.topRight.x, rest.topLeft.x);
    t.widget<FilledButton>(button).onPressed!();
    await t.pump();
    await t.pump(const Duration(milliseconds: 35));
    final mid = radius();
    expect(mid.topLeft, rest.topLeft);
    expect(mid.topRight.x, lessThan(rest.topRight.x - 2));
    expect(t.getRect(button), rect);
    await t.pumpAndSettle();
    expect(radius(), rest);
    Navigator.of(focus).pop();
    await t.pumpAndSettle();
    expect(t.element(button), same(focus));
    expect(radius(), rest);
    await t.pumpWidget(const SizedBox());
  });
}
