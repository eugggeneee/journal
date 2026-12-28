import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/check_coordinator.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/notification_sync.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/kit/components/widgets.dart';
import 'package:journal/ui/kit/inputs/selectors.dart';
import 'package:journal/ui/kit/inputs/settings_tiles.dart';
import 'package:journal/ui/settings/settings_button.dart';
import 'package:journal/ui/settings/settings_pages.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Checks extends ScheduleCheckCoordinator {
  _Checks(AppStore store)
    : super(store, clock: () => DateTime.utc(2026, 12, 28, 4, 36));

  @override
  Future<List<CheckRecord>> records({Iterable<DateTime>? days}) async => [
    for (final (i, day) in (days ?? const <DateTime>[]).indexed)
      (
        day: day,
        attempt: DateTime.utc(2026, 12, 28, 4, 36),
        success: DateTime.utc(2026, 12, 28, 4, 36),
        status: i == 0 ? 'Актуально' : 'Ещё не опубликовано',
      ),
  ];
}

class _Alerts extends NotificationSync {
  _Alerts(AppStore store) : checks = _Checks(store), super(store) {
    status = AlertStatus.ready;
    scheduled = 4;
    next = DateTime(2026, 12, 28, 20);
    nextTitle = 'Завтра · 29 декабря';
  }
  @override
  final ScheduleCheckCoordinator checks;
}

void main() {
  final captureDir = Platform.environment['JOURNAL_SETTINGS_VISUAL_CAPTURES'];
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    if (captureDir == null) return;
    await Directory(captureDir).create(recursive: true);
    for (final (family, path) in [
      ('RobotoFlex', 'assets/fonts/RobotoFlex.ttf'),
      ('MaterialIcons', 'fonts/MaterialIcons-Regular.otf'),
    ]) {
      final loader = FontLoader(family)..addFont(rootBundle.load(path));
      await loader.load();
    }
  });

  for (final (name, platform, brightness, size, scale, direction, palette) in [
    (
      'ios-pink',
      TargetPlatform.iOS,
      Brightness.dark,
      const Size(393, 852),
      1.0,
      TextDirection.ltr,
      'pink',
    ),
    (
      'android-light',
      TargetPlatform.android,
      Brightness.light,
      const Size(412, 892),
      1.0,
      TextDirection.ltr,
      'default',
    ),
    (
      'ios-small',
      TargetPlatform.iOS,
      Brightness.dark,
      const Size(320, 640),
      1.3,
      TextDirection.ltr,
      'pink',
    ),
    (
      'android-rtl-200',
      TargetPlatform.android,
      Brightness.dark,
      const Size(320, 640),
      2.0,
      TextDirection.rtl,
      'default',
    ),
    (
      'ios-landscape-200',
      TargetPlatform.iOS,
      Brightness.light,
      const Size(852, 393),
      2.0,
      TextDirection.ltr,
      'default',
    ),
  ]) {
    testWidgets('Настройки: живые карточки, шапка и отступы · $name', (
      t,
    ) async {
      debugDefaultTargetPlatformOverride = platform;
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = size;
      t.view.padding = FakeViewPadding(
        top: platform == TargetPlatform.iOS && size.height > size.width
            ? 47
            : 24,
        bottom: platform == TargetPlatform.iOS ? 34 : 24,
      );
      addTearDown(() {
        debugDefaultTargetPlatformOverride = null;
        t.view.reset();
      });
      SharedPreferences.setMockInitialValues({});
      final store = await AppStore.load();
      store.settings.group = '6312';
      store.settings.onboarded = true;
      store.setAlerts(tasks: true);
      store.setThemeColor(palette);
      store.setThemeMode(brightness == Brightness.light ? 1 : 2);
      final alerts = _Alerts(store);
      final oldAvailable = WidgetSync.available.value;
      final oldFailure = WidgetSync.failure;
      WidgetSync.failure = 'group';
      WidgetSync.available.value = false;
      addTearDown(() {
        WidgetSync.failure = oldFailure;
        WidgetSync.available.value = oldAvailable;
        alerts.dispose();
        store.dispose();
      });

      final imageKey = GlobalKey(), nav = GlobalKey<NavigatorState>();
      var retries = 0;
      final findings = <String>[];
      void check(bool result, String failure) {
        if (!result) findings.add(failure);
      }

      await t.pumpWidget(
        RepaintBoundary(
          key: imageKey,
          child: StoreScope(
            store: store,
            repo: ScheduleRepo(store),
            alerts: alerts,
            retryWidgets: () => retries++,
            child: MaterialApp(
              navigatorKey: nav,
              debugShowCheckedModeBanner: false,
              theme: AppTheme.themeFor(palette, brightness),
              builder: (context, navigator) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(scale),
                  disableAnimations: true,
                ),
                child: Directionality(
                  textDirection: direction,
                  child: navigator!,
                ),
              ),
              home: const Scaffold(body: Center(child: SettingsButton())),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      Future<void> frame(String id) async {
        expect(t.takeException(), isNull, reason: '$name/$id');
        if (captureDir == null) return;
        final boundary =
            imageKey.currentContext!.findRenderObject()!
                as RenderRepaintBoundary;
        final image = boundary.toImageSync(pixelRatio: 2);
        try {
          await t.runAsync(() async {
            final bytes = (await image.toByteData(
              format: ui.ImageByteFormat.png,
            ))!;
            await File('$captureDir/$name-$id.png').writeAsBytes(
              bytes.buffer.asUint8List(
                bytes.offsetInBytes,
                bytes.lengthInBytes,
              ),
            );
          });
        } finally {
          image.dispose();
        }
      }

      Finder scroll() => find.byType(CustomScrollView).first;
      Finder vertical() => find.byType(Scrollable).first;
      Rect header() => t.getRect(find.byType(AppBar).first);
      Future<void> reveal(Finder target, {double alignment = .45}) async {
        if (target.evaluate().isEmpty) {
          await t.scrollUntilVisible(
            target,
            180,
            scrollable: vertical(),
            maxScrolls: 120,
          );
        }
        await Scrollable.ensureVisible(
          t.element(target.first),
          alignment: alignment,
        );
        await t.pumpAndSettle();
      }

      Future<void> enter(String title) async {
        final position = t.state<ScrollableState>(vertical()).position;
        position.jumpTo(position.minScrollExtent);
        await t.pumpAndSettle();
        final target = find.text(title);
        await reveal(target);
        await t.tap(target.hitTestable());
        await t.pumpAndSettle();
      }

      void titleFits(String title, [String? subtitle]) {
        final bar = header();
        for (final text in [title, if (subtitle != null) subtitle]) {
          final ink = t.getRect(find.text(text).first);
          check(
            ink.top >= bar.top + t.view.padding.top - .01 &&
                ink.bottom <= bar.bottom + .01,
            'Шапка обрезала надпись «$text»: $ink, $bar',
          );
        }
      }

      void separated(String id) {
        check(
          t.getRect(scroll()).top >= header().bottom - .01,
          '$id: прокрутка заходила под непрозрачный заголовок',
        );
      }

      Finder tile(String title) => find
          .ancestor(of: find.text(title), matching: find.byType(SettingsTile))
          .first;
      Finder button(String title) => find
          .ancestor(
            of: find.text(title),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          )
          .first;
      void gap(Finder before, Finder after, String id, {double minimum = 12}) {
        final distance = t.getRect(after).top - t.getRect(before).bottom;
        check(
          distance >= minimum - .01,
          '$id: отступ $distance dp вместо $minimum',
        );
      }

      await t.tap(find.byTooltip('Настройки'));
      await t.pumpAndSettle();
      separated('Настройки');
      titleFits('Настройки', 'Группа 6312 · МГТЭК');
      final rootHeader = header();
      await enter('Уведомления');
      separated('Уведомления');
      titleFits('Уведомления');
      final alertsHeader = header();
      await reveal(
        find.byKey(const ValueKey('watch-date-2026-12-29')),
        alignment: .28,
      );
      await frame('alerts-scrolled');
      separated('Уведомления после прокрутки');
      check(header() == alertsHeader, 'Шапка уведомлений сместилась');
      gap(
        find.byKey(const ValueKey('watch-date-2026-12-29')),
        button('Проверить расписание'),
        'Статус дат → Проверить расписание',
      );
      // Два действительно соединённых дня сохраняют зазор 2 dp, а не 12.
      gap(
        find.byKey(const ValueKey('watch-date-2026-12-28')),
        find.byKey(const ValueKey('watch-date-2026-12-29')),
        'Соединённые даты',
        minimum: 2,
      );
      final date1 = t.getRect(
        find.byKey(const ValueKey('watch-date-2026-12-28')),
      );
      final date2 = t.getRect(
        find.byKey(const ValueKey('watch-date-2026-12-29')),
      );
      check(
        (date2.top - date1.bottom - 2).abs() < .01,
        'Соединённые даты потеряли ровный шов',
      );
      await reveal(find.text('Уведомления разрешены'), alignment: .12);
      await frame('alerts-permission');
      gap(
        tile('Уведомления разрешены'),
        button('Открыть настройки телефона'),
        'Разрешение → Настройки телефона',
      );
      gap(
        button('Открыть настройки телефона'),
        button('Предстоящие напоминания'),
        'Раздельные действия',
      );
      gap(
        button('Предстоящие напоминания'),
        button('Пробное уведомление'),
        'Напоминания → Пробное уведомление',
      );
      nav.currentState!.pop();
      await t.pumpAndSettle();
      check(header() == rootHeader, 'Шапка настроек сместилась после возврата');

      await enter('Виджеты');
      final widgetHeader = header();
      titleFits('Виджеты');
      final privacy = find.byKey(const ValueKey('widget-personal-gate'));
      await reveal(privacy, alignment: .06);
      await frame('widgets-privacy');
      final card = tile('Личные данные на главном экране');
      final label = t.getRect(find.text('Личные данные на главном экране'));
      final badge = t.getRect(
        find.descendant(of: card, matching: find.byType(SettingsBadge)),
      );
      if (scale == 1) {
        // У длинной строки значок и переключатель относятся к началу текста.
        check(
          badge.top <= label.top + 6,
          'Значок висит в центре длинной строки',
        );
      } else {
        check(
          label.left >= t.getRect(card).left &&
              label.right <= t.getRect(card).right,
          'Заголовок вышел из карточки',
        );
      }
      await reveal(find.text('Повторить синхронизацию'), alignment: .85);
      await frame('widgets-sync-error');
      separated('Виджеты после прокрутки');
      check(header() == widgetHeader, 'Шапка виджетов сместилась');
      gap(
        tile('Нет связи с виджетами'),
        button('Повторить синхронизацию'),
        'Статус связи → Повторить синхронизацию',
      );
      await t.tap(find.text('Повторить синхронизацию'));
      await t.pumpAndSettle();
      expect(retries, 1);
      nav.currentState!.pop();
      await t.pumpAndSettle();

      await enter('Оформление');
      await reveal(find.text('Режим OLED'), alignment: .52);
      await frame('theme-oled');
      gap(find.byType(ThemeSelector), tile('Режим OLED'), 'Режим темы → OLED');
      separated('Оформление');
      titleFits('Оформление', 'Тема, прозрачность и значок');
      await reveal(find.text('Цвет темы'));
      await t.tap(find.text('Цвет темы').hitTestable());
      await t.pumpAndSettle();
      await frame('palette-sheet');
      nav.currentState!.pop();
      await t.pumpAndSettle();
      nav.currentState!.pop();
      await t.pumpAndSettle();

      await enter('Данные');
      await reveal(find.text('Сохранить в файл'));
      final dataCard = find
          .ancestor(
            of: find.text('Сохранить в файл'),
            matching: find.byType(SegmentCard),
          )
          .first;
      final wrapper = find
          .ancestor(of: dataCard, matching: find.byType(JournalGroupRow))
          .first;
      check(
        find
                .descendant(of: wrapper, matching: find.byType(Material))
                .evaluate()
                .length ==
            1,
        'У карточки данных две подложки',
      );
      await t.pumpWidget(const SizedBox.shrink());
      await t.pumpAndSettle();
      await store.flushData();
      expect(findings, isEmpty);
    });
  }

  for (final brightness in Brightness.values) {
    testWidgets(
      'Края при прокрутке затухают, шапка не затрагивается · $brightness',
      (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(393, 852);
        t.view.padding = const FakeViewPadding(top: 47, bottom: 34);
        addTearDown(t.view.reset);
        final repaint = GlobalKey();
        final cs = AppTheme.schemeFor('default', brightness);
        await t.pumpWidget(
          RepaintBoundary(
            key: repaint,
            child: MaterialApp(
              debugShowCheckedModeBanner: false,
              theme: AppTheme.themeFor('default', brightness),
              home: SettingsScaffold(
                title: 'Настройки',
                children: [
                  ColoredBox(
                    color: cs.primaryContainer,
                    child: const SizedBox(height: 1250),
                  ),
                ],
              ),
            ),
          ),
        );
        await t.pumpAndSettle();
        final bar = t.getRect(find.byType(AppBar));
        final top = t.getRect(find.byType(CustomScrollView)).top;
        expect(top, closeTo(bar.bottom, .01));
        Future<Uint8List> pixels() async {
          final image =
              (repaint.currentContext!.findRenderObject()!
                      as RenderRepaintBoundary)
                  .toImageSync();
          try {
            final data = (await t.runAsync(() => image.toByteData()))!;
            return data.buffer.asUint8List(
              data.offsetInBytes,
              data.lengthInBytes,
            );
          } finally {
            image.dispose();
          }
        }

        Color at(Uint8List data, int y) {
          final i = 4 * (393 * y + 100);
          return Color.fromARGB(data[i + 3], data[i], data[i + 1], data[i + 2]);
        }

        double distance(Color a, Color b) =>
            (a.r - b.r).abs() + (a.g - b.g).abs() + (a.b - b.b).abs();
        final before = await pixels();
        // Список в покое начинается с поля и сплошной заливки.
        expect(
          distance(at(before, top.round() + 9), cs.primaryContainer),
          lessThan(.02),
        );
        await t.drag(find.byType(CustomScrollView), const Offset(0, -180));
        await t.pumpAndSettle();
        final after = await pixels();
        final e0 = distance(at(after, top.round()), cs.surface);
        final e6 = distance(at(after, top.round() + 6), cs.surface);
        final e12 = distance(at(after, top.round() + 12), cs.surface);
        expect(e0, lessThan(e6));
        expect(e6, lessThan(e12));
        expect(
          distance(at(after, top.round() + 12), cs.primaryContainer),
          lessThan(.02),
        );
        expect(t.getRect(find.byType(AppBar)), bar);
        expect(t.takeException(), isNull);
      },
    );
  }
}
