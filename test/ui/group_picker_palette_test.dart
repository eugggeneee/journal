import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/main.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _LocalGroups extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async =>
      (groups: ['6312', '6313'], offline: false);
}

class _LocalRepo extends ScheduleRepo {
  _LocalRepo(AppStore store) : super(store, service: _LocalGroups());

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

Future<AppStore> _open(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(393, 852);
  addTearDown(t.view.reset);
  final previousMotion = Motion.level;
  addTearDown(() => Motion.level = previousMotion);
  t.platformDispatcher.platformBrightnessTestValue = Brightness.light;
  addTearDown(t.platformDispatcher.clearPlatformBrightnessTestValue);
  SharedPreferences.setMockInitialValues({
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = '6312'
    ..onboarded = true
    ..themeMode = 0
    ..themeColor = 'default'
    ..autoRefresh = false
    ..haptics = false
    ..motion = 0;
  await t.pumpWidget(JournalApp(store: store, repo: _LocalRepo(store)));
  await t.pumpAndSettle();
  await t.tap(find.widgetWithText(TextButton, '6312').hitTestable());
  await t.pumpAndSettle();
  expect(find.byType(GroupSheet), findsOneWidget);
  return store;
}

void main() {
  for (final surface in [false, true]) {
    testWidgets(
      surface
          ? 'open phone group sheet paints the live opaque modal surface'
          : 'selected and unselected group numbers paint the current palette',
      (t) async {
        final store = await _open(t);
        final sheet = find.byType(GroupSheet);
        final sheetState = t.state(sheet);
        final route = ModalRoute.of(sheetState.context);
        expect(route, isA<ModalBottomSheetRoute<void>>());
        final field = find.descendant(
          of: sheet,
          matching: find.byType(TextField),
        );
        await t.showKeyboard(field);
        await t.enterText(field, '63');
        final editable = find.descendant(
          of: field,
          matching: find.byType(EditableText),
        );
        final editing = t.state<EditableTextState>(editable);
        final controller = editing.widget.controller;
        final focus = editing.widget.focusNode;
        final draft = controller.value;

        Color sample() {
          expect(t.state(sheet), same(sheetState));
          expect(ModalRoute.of(sheetState.context), same(route));
          expect(t.state(editable), same(editing));
          expect(editing.widget.controller, same(controller));
          expect(controller.value, draft);
          expect(editing.widget.focusNode, same(focus));
          expect(focus.hasFocus, isTrue);
          final theme = Theme.of(sheetState.context);
          final cs = theme.colorScheme;
          if (surface) {
            final panel = find.byType(BottomSheet);
            final paint = t.renderObject<RenderPhysicalShape>(
              find
                  .descendant(of: panel, matching: find.byType(PhysicalShape))
                  .first,
            );
            final modal = theme.bottomSheetTheme.modalBackgroundColor!;
            expect(modal, cs.surfaceContainerLow);
            expect(paint.color, modal);
            expect(paint.color.a, 1);
            return modal;
          }
          for (final (label, color) in [
            ('6312', cs.onPrimaryContainer),
            ('6313', cs.onSurface),
          ]) {
            final number = find.descendant(
              of: sheet,
              matching: find.text(label),
            );
            final ink = t
                .renderObject<RenderParagraph>(number)
                .text
                .style!
                .color;
            expect(ink, color, reason: 'Rendered number $label');
          }
          return cs.onSurface;
        }

        final light = sample();
        final seen = <Color>{light};
        for (final (brightness, frames) in [
          (Brightness.dark, 8),
          (Brightness.light, 5),
          (Brightness.dark, 36),
        ]) {
          t.platformDispatcher.platformBrightnessTestValue = brightness;
          await t.pump();
          for (var i = 0; i < frames; i++) {
            await t.pump(const Duration(milliseconds: 16));
            seen.add(sample());
          }
        }
        expect(
          seen.length,
          greaterThan(3),
          reason: 'Actually sampled a flight',
        );
        expect(sample(), isNot(light));
        expect(Theme.of(sheetState.context).brightness, Brightness.dark);
        final next = find.descendant(of: sheet, matching: find.text('6313'));
        await t.tap(next.hitTestable());
        await t.pumpAndSettle();
        expect(store.settings.group, '6313');
        expect(sheet, findsNothing);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump();
      },
    );
  }
}
