import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/theme/page_transitions.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/animation/tab_switcher.dart';
import 'package:journal/ui/kit/components/fab_scope.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Week extends ScheduleRepo {
  _Week(super.store);
  @override
  Future<DayState> load(DateTime date, {bool force = false}) async =>
      const DayState(DayStatus.dayOff);
  @override
  Future<void> prefetch({
    int days = 4,
    bool force = false,
    bool respectSetting = true,
  }) async {}
}

Future<AppStore> _mount(
  WidgetTester t, {
  GlobalKey? boundary,
  bool dark = false,
}) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(393, 852);
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = '0000'
    ..onboarded = true
    ..autoRefresh = false
    ..haptics = false
    ..motion = 0;
  store.setThemeMode(dark ? 2 : 1);
  store.saveGrade(
    Grade(
      id: 'demo',
      date: DateTime(2026, 12, 21),
      value: 8,
      subject: 'Алгебра',
    ),
  );
  await t.pumpWidget(
    RepaintBoundary(
      key: boundary,
      child: JournalApp(store: store, repo: _Week(store)),
    ),
  );
  await t.pumpAndSettle();
  return store;
}

// Distinguish the prior route's delegated secondary motion from the front
// route. A normal push/pop smoke test cannot detect its accessibility replay.
class _SecondaryProbe extends PageTransitionsBuilder {
  const _SecondaryProbe();
  @override
  DelegatedTransitionBuilder? get delegatedTransition =>
      (_, __, secondary, ___, child) => SlideTransition(
        position: Tween(
          begin: Offset.zero,
          end: const Offset(.2, 0),
        ).animate(secondary),
        child: child,
      );
  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) => child;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => Motion.level = 0);

  test('Одинаковые страницы не подменяют системный встречный переход', () {
    final native = const PageTransitionsTheme().builders[TargetPlatform.iOS]!;
    final wrapped = JournalPageTransitionsBuilder(native);
    expect(wrapped.delegatedTransition, isNotNull);
    expect(wrapped.delegatedTransition, equals(wrapped.delegatedTransition));
    expect(
      wrapped.reverseTransitionDuration,
      lessThan(native.reverseTransitionDuration),
    );
  });

  testWidgets(
    'Встречный слой не возвращается в середину жеста после смены доступности',
    (t) async {
      const wrapped = JournalPageTransitionsBuilder(_SecondaryProbe());
      final controller = AnimationController(
        vsync: t,
        duration: const Duration(milliseconds: 400),
      );
      addTearDown(controller.dispose);
      final tileKey = GlobalKey();
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => wrapped.delegatedTransition!(
              context,
              kAlwaysCompleteAnimation,
              controller,
              false,
              ColoredBox(key: tileKey, color: Colors.red),
            )!,
          ),
        ),
      );
      final tile = find.byKey(tileKey);
      final origin = t.getTopLeft(tile);
      controller.forward();
      await t.pump();
      await t.pump(const Duration(milliseconds: 80));
      expect(t.getTopLeft(tile).dx, greaterThan(origin.dx));
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(wrapped.transitionDuration, Duration.zero);
      expect(wrapped.reverseTransitionDuration, Duration.zero);
      expect(t.getTopLeft(tile), origin);
      t.platformDispatcher.clearAccessibilityFeaturesTestValue();
      await t.pump(const Duration(milliseconds: 12));
      expect(t.getTopLeft(tile), origin);
      await t.pump(const Duration(milliseconds: 35));
      expect(t.getTopLeft(tile), origin);
      await t.pumpAndSettle();
    },
  );

  for (final rtl in [false, true]) {
    testWidgets(
      'Положение и скорость бесшовны при смене направления, RTL=$rtl',
      (t) async {
        late StateSetter update;
        var index = 0;
        final children = List<Widget>.generate(
          4,
          (i) =>
              ColoredBox(key: ValueKey('pane-$i'), color: Colors.primaries[i]),
        );
        await t.pumpWidget(
          MaterialApp(
            home: Directionality(
              textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
              child: StatefulBuilder(
                builder: (_, set) {
                  update = set;
                  return TabSwitcher(index: index, children: children);
                },
              ),
            ),
          ),
        );
        double x() =>
            t.getTopLeft(find.byKey(const ValueKey('pane-0'))).dx *
            (rtl ? -1 : 1);
        update(() => index = 3);
        await t.pump();
        await t.pump(const Duration(milliseconds: 89));
        final x0 = x();
        await t.pump(const Duration(milliseconds: 1));
        final x1 = x();
        final incoming = x1 - x0;
        expect(incoming, closeTo(-.06217, .0001));
        update(() => index = 0);
        await t.pump();
        expect(x(), closeTo(x1, .001));
        await t.pump(const Duration(milliseconds: 1));
        final continued = x() - x1;
        expect(continued / incoming, inInclusiveRange(.90, 1.10));
        await t.pumpAndSettle();
        expect(x(), closeTo(0, .001));
        expect(t.hasRunningAnimations, isFalse);
      },
    );
  }

  for (final hz in [60, 120]) {
    testWidgets(
      'Малая амплитуда и один получатель ввода при четырёх быстрых выборах: $hz Гц',
      (t) async {
        late StateSetter update;
        var index = 0;
        await t.pumpWidget(
          MaterialApp(
            home: StatefulBuilder(
              builder: (_, set) {
                update = set;
                return TabSwitcher(
                  index: index,
                  children: [
                    for (var i = 0; i < 4; i++)
                      ColoredBox(
                        key: ValueKey('tile-$i'),
                        color: Colors.primaries[i],
                      ),
                  ],
                );
              },
            ),
          ),
        );
        final findView = find.byType(TabSwitcher);
        final clip = t.getRect(findView);
        for (var n = 0; n < hz; n++) {
          if (n % (hz ~/ 12) == 0) {
            update(() => index = [3, 0, 2, 1][(n ~/ (hz ~/ 12)) % 4]);
            await t.pump();
          }
          await t.pump(Duration(microseconds: (1000000 / hz).round()));
          final panes =
              [
                  for (var i = 0; i < 4; i++)
                    for (final e in find.byKey(ValueKey('tile-$i')).evaluate())
                      t
                          .getRect(
                            find.byElementPredicate((p) => identical(p, e)),
                          )
                          .intersect(clip),
                ].where((p) => p.width > .00001).toList()
                ..sort((a, b) => a.left.compareTo(b.left));
          expect(panes, isNotEmpty);
          final visible = t
              .widgetList<Opacity>(
                find.descendant(of: findView, matching: find.byType(Opacity)),
              )
              .where((pane) => pane.opacity > 0);
          expect(
            visible.length,
            lessThanOrEqualTo(1),
            reason: 'Две читаемые страницы наложились в кадре $n',
          );

          for (final pane in panes) {
            expect(pane.width, greaterThan(clip.width - 17));
            expect(pane.height, clip.height);
          }
          for (var i = 0; i < 4; i++) {
            expect(
              find.byKey(ValueKey('tile-$i')).hitTestable(),
              i == index ? findsOneWidget : findsNothing,
            );
          }
        }
        await t.pumpAndSettle();
        expect(t.hasRunningAnimations, isFalse);
        expect(t.takeException(), isNull);
      },
    );
  }

  testWidgets(
    'Уходящий экран сохраняет собственный отступ FAB; accessibleNavigation отключает движение',
    (t) async {
      await _mount(t);
      Future<void> select(int i) async {
        await t.tap(find.byType(NavigationDestination).at(i));
        await t.pump();
      }

      Finder tab(int i) => find.byKey(ValueKey('tab-$i'));
      bool clearance(int i) => t
          .widget<FabScope>(
            find.descendant(of: tab(i), matching: find.byType(FabScope)),
          )
          .hasFab;
      await select(2);
      final action = find.byKey(const ValueKey('fab-grade')).hitTestable();
      await t.pump(const Duration(milliseconds: 48));
      expect(
        action,
        findsNothing,
        reason: 'CTA must not act on the departing screen',
      );
      await t.pump(const Duration(milliseconds: 170));
      expect(action, findsOneWidget);
      await t.pumpAndSettle();
      expect(clearance(2), isTrue);
      await select(0);
      await t.pump(const Duration(milliseconds: 90));
      expect(clearance(0), isFalse);
      expect(clearance(2), isTrue);
      t.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(accessibleNavigation: true);
      addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
      await t.pump();
      expect(t.widget<Offstage>(tab(2)).offstage, isTrue);
      await select(3);
      expect(t.widget<Offstage>(tab(0)).offstage, isTrue);
      expect(t.widget<Offstage>(tab(3)).offstage, isFalse);
      expect(t.takeException(), isNull);
    },
  );

  final capture = Platform.environment['JOURNAL_MOTION24_NAV_FRAMES'];
  if (capture != null) {
    for (final dark in [false, true]) {
      testWidgets('Кадры JournalApp: вкладка, возврат, переадресация, $dark', (
        t,
      ) async {
        final key = GlobalKey();
        final theme = dark ? 'dark' : 'light';
        final folder = Directory('$capture/$theme');
        await t.runAsync(() async {
          await folder.create(recursive: true);
          for (final (name, path) in [
            ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
            (
              'JournalTimerDigits',
              'assets/fonts/JournalTimerDigits-Regular.ttf',
            ),
            ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
          ]) {
            await (FontLoader(name)..addFont(rootBundle.load(path))).load();
          }
        });
        await _mount(t, boundary: key, dark: dark);
        var frame = 0;
        Future<void> draw() async {
          final boundary =
              key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
          final n = frame++;
          await t.runAsync(() async {
            final image = await boundary.toImage(pixelRatio: 1);
            try {
              final data = (await image.toByteData(
                format: ui.ImageByteFormat.png,
              ))!;
              await File(
                '${folder.path}/${n.toString().padLeft(4, '0')}.png',
              ).writeAsBytes(
                data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
              );
            } finally {
              image.dispose();
            }
          });
        }

        // The entire clip uses the real, populated navigation shell; hold
        // endpoints as frames rather than padding timing in the encoder.
        for (var n = 0; n < 128; n++) {
          final go = {12: 2, 55: 1, 62: 3, 104: 0}[n];
          if (go != null) {
            await t.tap(find.byType(NavigationDestination).at(go));
            await t.pump();
          }
          await t.pump(
            Duration(
              microseconds:
                  ((n + 1) * 1e6 / 60).round() - (n * 1e6 / 60).round(),
            ),
          );
          await draw();
        }
        await t.pumpAndSettle();
        expect(frame, 128);
        expect(t.takeException(), isNull);
      });
    }
  }
}
