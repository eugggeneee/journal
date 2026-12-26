import 'dart:ui' as ui;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/reminder_field.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/onboarding/start_art.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:journal/ui/settings/theme_widgets.dart';
import 'package:journal/ui/settings/transparency_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalGroups extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async =>
      (groups: ['6300', '6312', '6410'], offline: false);
}

Future<AppStore> _store() async {
  SharedPreferences.setMockInitialValues({});
  return AppStore.load();
}

void main() {
  for (final (step, rtl) in [(16667, false), (8333, true)]) {
    testWidgets('a held group tile keeps its number and hit box: $step μs', (
      t,
    ) async {
      final store = await _store();
      final repo = ScheduleRepo(store, service: _LocalGroups());
      final motion = ValueNotifier(0);
      addTearDown(motion.dispose);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(320, 920);
      addTearDown(t.view.reset);
      final direction = rtl ? TextDirection.rtl : TextDirection.ltr;
      final selected = <String>[];
      await t.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: repo,
            child: Builder(
              builder: (context) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(2)),
                child: Directionality(
                  textDirection: direction,
                  child: ValueListenableBuilder<int>(
                    valueListenable: motion,
                    builder: (_, level, child) =>
                        MotionPolicy(level: level, child: child!),
                    child: Scaffold(
                      body: GroupSheet(
                        selected: '6312',
                        onSelected: selected.add,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final tile = find.bySemanticsLabel('Группа 6312');
      final ink = find.descendant(of: tile, matching: find.byType(InkWell));
      BorderRadius radius() =>
          (t.widget<InkWell>(ink).customBorder! as RoundedRectangleBorder)
              .borderRadius
              .resolve(direction);
      final resting = radius();
      final hit = t.getRect(ink);
      final number = t.getRect(find.text('6312'));
      expect(hit.width, greaterThanOrEqualTo(48));
      expect(hit.height, greaterThanOrEqualTo(48));
      final finger = await t.startGesture(hit.center);
      await t.pump();
      await t.pump(Duration(microseconds: step * 4));
      expect(radius(), isNot(resting));
      expect(t.getRect(ink), hit);
      expect(t.getRect(find.text('6312')), number);
      await finger.cancel();
      await t.pump();
      motion.value = 2;
      await t.pump();
      expect(radius(), resting);
      expect(selected, isEmpty);
      motion.value = 0;
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField), '631');
      await t.pumpAndSettle();
      expect(find.bySemanticsLabel('Группа 6300'), findsNothing);
      expect(radius(), resting);
      await t.tap(ink);
      expect(selected, ['6312']);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      store.dispose();
      expect(t.takeException(), isNull);
    });

    testWidgets(
      'palette outline really morphs and returns to the same die: $step μs',
      (t) async {
        final selected = ValueNotifier(false);
        final reduce = ValueNotifier(false);
        addTearDown(selected.dispose);
        addTearDown(reduce.dispose);
        await t.pumpWidget(
          MaterialApp(
            home: Center(
              child: Builder(
                builder: (context) => ListenableBuilder(
                  listenable: Listenable.merge([selected, reduce]),
                  builder: (_, _) => MediaQuery(
                    data: MediaQuery.of(context)
                        .copyWith(disableAnimations: reduce.value),
                    child: SizedBox.square(
                      dimension: 54,
                      child: PaletteSwatch(
                        scheme: Theme.of(context).colorScheme,
                        selected: selected.value,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final outline = find
            .descendant(
              of: find.byType(PaletteSwatch),
              matching: find.byType(DecoratedBox),
            )
            .first;
        double contour() {
          final border =
              (t.widget<DecoratedBox>(outline).decoration as ShapeDecoration)
                  .shape;
          return border
              .getOuterPath(const Rect.fromLTWH(0, 0, 54, 54))
              .computeMetrics()
              .first
              .length;
        }

        final original = contour();
        selected.value = true;
        await t.pump();
        await t.pump(Duration(microseconds: step * 4));
        final middle = contour();
        expect((middle - original).abs(), greaterThan(.02));
        selected.value = false;
        await t.pump();
        expect(contour(), closeTo(middle, .001));
        reduce.value = true;
        await t.pump();
        expect(contour(), original);
        expect(t.hasRunningAnimations, isFalse);
      },
    );
  }

  testWidgets(
    'onboarding contour opens with its illustration, then stays quiet',
    (t) async {
      final active = ValueNotifier(true), quiet = ValueNotifier(false);
      addTearDown(active.dispose);
      addTearDown(quiet.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ListenableBuilder(
              listenable: Listenable.merge([active, quiet]),
              builder: (_, _) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: quiet.value),
                child: Center(
                  child: StartArt(
                    scene: StartScene.features,
                    active: active.value,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      final icon = find.byIcon(Icons.calendar_today_outlined);
      final painter = find
          .ancestor(of: icon, matching: find.byType(CustomPaint))
          .first;
      Future<List<int>> pixels() async {
        final item = t.widget<CustomPaint>(painter).painter!;
        return (await t.runAsync(() async {
          final recorder = ui.PictureRecorder();
          item.paint(ui.Canvas(recorder), const Size(96, 96));
          final picture = recorder.endRecording();
          try {
            final image = await picture.toImage(96, 96);
            try {
              return (await image.toByteData(
                format: ui.ImageByteFormat.rawRgba,
              ))!.buffer.asUint8List();
            } finally {
              image.dispose();
            }
          } finally {
            picture.dispose();
          }
        }))!;
      }

      await t.pump(const Duration(milliseconds: 125));
      final moving = await pixels();
      quiet.value = true;
      await t.pump();
      final rest = await pixels();
      expect(moving, isNot(orderedEquals(rest)));
      expect(t.hasRunningAnimations, isFalse);
      quiet.value = false;
      await t.pump();
      expect(await pixels(), orderedEquals(rest));
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'preview corners and live tint share the level, not a second palette tween',
    (t) async {
      final store = await _store();
      final reduce = ValueNotifier(false);
      addTearDown(reduce.dispose);
      final repo = ScheduleRepo(store);
      await t.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: repo,
            child: Builder(
              builder: (context) => ValueListenableBuilder<bool>(
                valueListenable: reduce,
                builder: (_, off, child) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(disableAnimations: off),
                  child: child!,
                ),
                child: const TransparencyPage(),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final panel = find.byKey(
        ValueKey('transparency-preview-panel-${Icons.menu_rounded.codePoint}'),
      );
      BoxDecoration paint() =>
          t.widget<Container>(panel).decoration! as BoxDecoration;
      final rect = t.getRect(panel);
      final original = paint();
      store.setTransparency(2);
      await t.pump();
      await t.pump(const Duration(milliseconds: 48));
      final middle = paint();
      expect(middle.borderRadius, isNot(original.borderRadius));
      expect(middle.color, isNot(original.color));
      expect(t.getRect(panel), rect);
      store.setTransparency(1);
      await t.pump();
      expect(paint().color, middle.color);
      reduce.value = true;
      await t.pump();
      expect(paint(), original);
      await store.flushData();
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      store.dispose();
    },
  );

  testWidgets(
    'reminder bell changes without duplicating the action; reduce settles now',
    (t) async {
      final store = await _store();
      final repo = ScheduleRepo(store);
      final value = ValueNotifier<int?>(null);
      final reduce = ValueNotifier(false);
      addTearDown(value.dispose);
      addTearDown(reduce.dispose);
      final day = DateTime(2026, 12, 27);
      await t.pumpWidget(
        MaterialApp(
          home: StoreScope(
            store: store,
            repo: repo,
            child: Builder(
              builder: (context) => ListenableBuilder(
                listenable: Listenable.merge([value, reduce]),
                builder: (_, _) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(disableAnimations: reduce.value),
                  child: Scaffold(
                    body: ReminderField(
                      day: day,
                      rule: value.value,
                      onChanged: (v) => value.value = v,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      value.value = DateTime(2026, 12, 27, 8).millisecondsSinceEpoch;
      await t.pump();
      await t.pump(const Duration(milliseconds: 48));
      expect(find.byIcon(Icons.notifications_active_rounded), findsOneWidget);
      expect(find.byIcon(Icons.notifications_none_rounded), findsOneWidget);
      expect(find.byType(TextButton), findsOneWidget);
      value.value = null;
      reduce.value = true;
      await t.pump();
      expect(find.byIcon(Icons.notifications_active_rounded), findsNothing);
      expect(find.text('Напомнить'), findsOneWidget);
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      store.dispose();
    },
  );
}
