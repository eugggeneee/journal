import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/kit/sheets/sheet.dart';
import 'package:journal/ui/onboarding/start_art.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final change in ['os', 'off', 'calm']) {
    testWidgets('Поза диалога не прыгает при смене режима: $change', (t) async {
      final level = ValueNotifier(0);
      final reduce = ValueNotifier(false);
      addTearDown(() {
        level.dispose();
        reduce.dispose();
        Motion.level = 0;
      });
      const tile = ValueKey('dialog-layout');
      late BuildContext dialog;
      await t.pumpWidget(
        MaterialApp(
          builder: (context, navigator) => ListenableBuilder(
            listenable: Listenable.merge([level, reduce]),
            builder: (context, _) => MotionPolicy(
              level: level.value,
              child: MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(disableAnimations: reduce.value),
                child: navigator!,
              ),
            ),
          ),
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () => showJournalDialog<void>(context, (ctx) {
                dialog = ctx;
                return const Center(
                  child: SizedBox(key: tile, width: 240, height: 160),
                );
              }),
              child: const Text('Открыть'),
            ),
          ),
        ),
      );
      await t.tap(find.text('Открыть'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 44));
      final route = ModalRoute.of(dialog)!;
      final painted = find.byKey(tile);
      final mid = t.getRect(painted);
      expect(route.animation!.status, AnimationStatus.forward);
      expect(mid.width, lessThan(240));
      if (change == 'calm') {
        level.value = Motion.level = 1;
        await t.pump();
        expect(
          t.getRect(painted),
          mid,
          reason: 'При той же фазе смена профиля не должна менять позу',
        );
      } else {
        if (change == 'os') {
          reduce.value = true;
        } else {
          level.value = Motion.level = 2;
        }
        await t.pump();
        final rest = t.getRect(painted);
        expect(rest.size, const Size(240, 160));
        level.value = Motion.level = 0;
        reduce.value = false;
        for (final dt in [0, 8, 16, 33]) {
          await t.pump(Duration(milliseconds: dt));
          expect(route.animation!.status, AnimationStatus.forward);
          expect(
            t.getRect(painted),
            rest,
            reason: 'Прерванный вход не должен возвращаться',
          );
        }
      }
      await t.pumpAndSettle();
      final endpoint = t.getRect(painted);
      expect(endpoint.size, const Size(240, 160));
      Navigator.pop(dialog);
      await t.pump();
      await t.pump(const Duration(milliseconds: 120));
      expect(route.animation!.status, AnimationStatus.reverse);
      expect(
        t.getRect(painted),
        isNot(endpoint),
        reason: 'Новое закрытие сохраняет собственный отклик',
      );
      await t.pumpAndSettle();
      expect(painted, findsNothing);
      if (change == 'os') {
        await t.tap(find.text('Открыть'));
        await t.pumpAndSettle();
        reduce.value = true;
        await t.pump();
        final resting = t.getRect(painted);
        final secondRoute = ModalRoute.of(dialog)!;
        Navigator.pop(dialog);
        await t.pump();
        await t.pump(const Duration(milliseconds: 100));
        reduce.value = false;
        await t.pump();
        expect(secondRoute.animation!.status, AnimationStatus.reverse);
        expect(
          t.getRect(painted),
          resting,
          reason: 'Закрытие, начатое без движения, не проигрывается заново',
        );
        await t.pumpAndSettle();
        expect(painted, findsNothing);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets(
    'календарь учитывает все быстрые стрелки, включая возврат до середины',
    (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final march = DateTime(2026, 3, 10);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  child: const Text('Выбрать'),
                  onPressed: () => showDayPicker(
                    context,
                    march,
                    first: DateTime(2026, 2),
                    last: DateTime(2026, 8, 31),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Выбрать'));
      await t.pumpAndSettle();
      final next = find.byTooltip('Следующий месяц');
      final back = find.byTooltip('Предыдущий месяц');
      await t.tap(next);
      await t.pump(const Duration(milliseconds: 16));
      await t.tap(next);
      await t.pumpAndSettle();
      expect(find.text(monthYear(DateTime(2026, 5))), findsOneWidget);
      await t.tap(back);
      await t.pump(const Duration(milliseconds: 8));
      await t.tap(next);
      await t.pumpAndSettle();
      expect(find.text(monthYear(DateTime(2026, 5))), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );

  testWidgets(
    'повторный удар колокольчика не возвращает его в центр и Reduce Motion сразу гасит swing',
    (t) async {
      final accessibility = ValueNotifier(false);
      addTearDown(accessibility.dispose);
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => ValueListenableBuilder<bool>(
              valueListenable: accessibility,
              builder: (context, reduce, _) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(accessibleNavigation: reduce),
                child: const Center(
                  child: StartArt(scene: StartScene.welcome, active: true),
                ),
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final bell = find.bySemanticsLabel('Позвонить в колокольчик');
      final transform = find.descendant(
        of: bell,
        matching: find.byType(Transform),
      );
      List<double> pose() =>
          List.of(t.widget<Transform>(transform.first).transform.storage);
      final rest = pose();
      await t.tap(bell);
      await t.pump();
      await t.pump(const Duration(milliseconds: 56));
      final midpoint = pose();
      expect(midpoint, isNot(orderedEquals(rest)));
      await t.tap(bell);
      await t.pump();
      expect(pose(), orderedEquals(midpoint));
      accessibility.value = true;
      await t.pump();
      expect(pose(), orderedEquals(rest));
      expect(t.hasRunningAnimations, isFalse);
    },
  );

  testWidgets(
    'диалог остаётся единым при закрытии во время входа; действие вызывается один раз',
    (t) async {
      var count = 0;
      await t.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  child: const Text('Открыть'),
                  onPressed: () {
                    showJournalDialog<void>(
                      context,
                      (ctx) => AlertDialog(
                        title: const Text('Проверка'),
                        actions: [
                          TextButton(
                            onPressed: () {
                              count++;
                              Navigator.pop(ctx);
                            },
                            child: const Text('Закрыть'),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Открыть'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 38));
      await t.tap(find.text('Закрыть'));
      await t.pumpAndSettle();
      expect(count, 1);
      expect(find.text('Проверка'), findsNothing);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'черновик и фокус диалога переживают конец движения и смену доступности',
    (t) async {
      final quiet = ValueNotifier(false);
      addTearDown(quiet.dispose);
      await t.pumpWidget(
        MaterialApp(
          builder: (context, navigator) => ValueListenableBuilder<bool>(
            valueListenable: quiet,
            builder: (context, value, _) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: value),
              child: navigator!,
            ),
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: TextButton(
                  onPressed: () => showJournalDialog<void>(
                    context,
                    (_) => const AlertDialog(
                      content: TextField(key: ValueKey('edit-draft')),
                    ),
                  ),
                  child: const Text('Редактировать'),
                ),
              ),
            ),
          ),
        ),
      );
      await t.tap(find.text('Редактировать'));
      await t.pump();
      await t.pump(const Duration(milliseconds: 48));
      await t.enterText(
        find.byKey(const ValueKey('edit-draft')),
        'Черновик занятия',
      );
      final initial = t.widget<EditableText>(find.byType(EditableText));
      expect(initial.focusNode.hasFocus, isTrue);
      quiet.value = true;
      await t.pump();
      quiet.value = false;
      await t.pump();
      await t.pump(const Duration(seconds: 1));
      final last = t.widget<EditableText>(find.byType(EditableText));
      expect(last.focusNode, same(initial.focusNode));
      expect(last.controller, same(initial.controller));
      expect(last.controller.text, 'Черновик занятия');
      expect(last.focusNode.hasFocus, isTrue);
      expect(t.takeException(), isNull);
    },
  );
}
