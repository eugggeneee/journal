import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/animation/motion.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/settings/settings_button.dart';
import 'package:journal/ui/settings/settings_home.dart';
import 'package:journal/ui/settings/theme_page.dart';
import 'package:journal/ui/settings/home_layout_page.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _mount(WidgetTester t) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = const Size(393, 852);
  addTearDown(t.view.reset);
  SharedPreferences.setMockInitialValues({
    'release.checked': DateTime.now().millisecondsSinceEpoch,
  });
  final store = await AppStore.load();
  store.settings
    ..group = '6312'
    ..onboarded = true
    ..haptics = false
    ..autoRefresh = false;
  await t.pumpWidget(
    StoreScope(
      store: store,
      repo: ScheduleRepo(store),
      child: MaterialApp(
        theme: AppTheme.themeFor('default', Brightness.light),
        home: const Scaffold(body: Center(child: SettingsButton())),
      ),
    ),
  );
  await t.pumpAndSettle();
}

Finder _gear() => find.descendant(
  of: find.byType(SettingsButton),
  matching: find.byType(IconButton),
);
VoidCallback _open(WidgetTester t) => t.widget<IconButton>(_gear()).onPressed!;
VoidCallback _row(WidgetTester t, String label) => t
    .widget<SegmentCard>(
      find
          .ancestor(of: find.text(label), matching: find.byType(SegmentCard))
          .first,
    )
    .onTap!;
Future<void> _back(WidgetTester t) async {
  t.state<NavigatorState>(find.byType(Navigator)).pop();
  await t.pumpAndSettle();
}

void main() {
  tearDown(() => Motion.level = 0);
  testWidgets(
    'Двойной вызов кнопки настройки до первого кадра не дублирует маршрут',
    (t) async {
      await _mount(t);
      final open = _open(t);
      open();
      open();
      await t.pumpAndSettle();
      expect(
        find.byType(SettingsHomePage, skipOffstage: false),
        findsOneWidget,
      );
      await _back(t);
      expect(find.byType(SettingsHomePage), findsNothing);
      expect(_gear().hitTestable(), findsOneWidget);
      // No time lock: the source route can be opened immediately again.
      _open(t)();
      await t.pumpAndSettle();
      expect(find.byType(SettingsHomePage), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Повторный и следом иной раздел настроек до кадра не складывает страницы',
    (t) async {
      await _mount(t);
      _open(t)();
      await t.pumpAndSettle();
      final appearance = _row(t, 'Оформление');
      final home = _row(t, 'Главная');
      appearance();
      appearance();
      home();
      await t.pumpAndSettle();
      expect(find.byType(ThemePage, skipOffstage: false), findsOneWidget);
      expect(find.byType(HomeLayoutPage, skipOffstage: false), findsNothing);
      await _back(t);
      expect(find.byType(SettingsHomePage), findsOneWidget);
      _row(t, 'Главная')();
      await t.pumpAndSettle();
      expect(find.byType(HomeLayoutPage), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
  testWidgets(
    'Шестерёнка переносит пружину только в paint и не меняет область касания',
    (t) async {
      await _mount(t);
      final resting = t.getRect(_gear());
      final size = t.getSize(_gear());
      final gesture = await t.startGesture(resting.center);
      await t.pump();
      await t.pump(const Duration(milliseconds: 90));
      expect(t.getRect(_gear()).width, lessThan(resting.width));
      expect(t.getSize(_gear()), size);
      await gesture.cancel();
      await t.pumpAndSettle();
      expect(t.getRect(_gear()), resting);
      expect(find.byType(SettingsHomePage), findsNothing);
      await t.tap(_gear());
      await t.pumpAndSettle();
      expect(find.byType(SettingsHomePage), findsOneWidget);
      expect(t.takeException(), isNull);
    },
  );
}
