import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import '../../core/haptics.dart';
import '../app/scope.dart';
import '../app/widget_sync.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';
import '../kit/inputs/settings_tiles.dart';
import '../theme/app_theme.dart';
import 'settings_pages.dart';
import 'theme_widgets.dart';

class WidgetSettingsPage extends StatelessWidget {
  const WidgetSettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final theme = store.widgetTheme;
    final scheme = AppTheme.schemeFor(
      theme.isEmpty ? store.settings.themeColor : theme,
      context.cs.brightness,
      oled: store.settings.oled,
    );
    final options = <(IconData, String, String, bool, ValueChanged<bool>)>[
      (
        Icons.view_agenda_outlined,
        'Больше контента',
        'Показывать интервалы звонков и больше строк',
        store.widgetMore,
        (v) => store.setWidgets(more: v),
      ),
      if (!store.widgetMore)
        (
          Icons.auto_awesome_rounded,
          'Иллюстрации',
          'Значки рядом с заголовками, если хватает места',
          store.widgetArt,
          (v) => store.setWidgets(art: v),
        ),
      (
        Icons.meeting_room_rounded,
        'Кабинеты',
        'Показывать рядом с предметом',
        store.widgetRooms,
        (v) => store.setWidgets(rooms: v),
      ),
      (
        Icons.lock_outline_rounded,
        'Личные данные',
        'Показывать тексты заданий на главном экране.',
        store.widgetPrivate,
        (v) => store.setWidgets(personal: v),
      ),
      (
        Icons.schedule_rounded,
        'Время в расписании',
        'При отключении показываются номера пар',
        store.widgetTimes,
        (v) => store.setWidgets(times: v),
      ),
      (
        Icons.play_circle_outline_rounded,
        'Текущая пара',
        'Выделять цветом в списке занятий',
        store.widgetHighlight,
        (v) => store.setWidgets(highlight: v),
      ),
      (
        Icons.lock_clock_rounded,
        'Только цифры',
        'Убирать подписи у показателей на экране блокировки',
        store.widgetDigitsOnly,
        (v) => store.setWidgets(digitsOnly: v),
      ),
    ];
    return SettingsScaffold(
      title: 'Виджеты',
      children: [
        _WidgetPreview(
          scheme: scheme,
          illustrated: store.widgetArt && !store.widgetMore,
          more: store.widgetMore,
          rooms: store.widgetRooms,
          times: store.widgetTimes,
        ),
        const SectionHeader('Цвет'),
        const ThemeColorField(forWidgets: true),
        const SizedBox(height: 12),
        const ThemeQuickColors(forWidgets: true),
        const SectionHeader('Содержимое'),
        for (final (i, option) in options.indexed)
          SegmentCard(
            index: i,
            count: options.length,
            onTap: () {
              Haptics.selection();
              option.$5(!option.$4);
            },
            child: SettingsTile(
              icon: option.$1,
              title: option.$2,
              subtitle: option.$3,
              trailing: SettingsSwitch(value: option.$4, onChanged: option.$5),
            ),
          ),
        const SectionHeader('Как добавить'),
        SegmentCard(
          index: 0,
          count: 2,
          child: const SettingsTile(
            icon: Icons.widgets_rounded,
            title: 'Главный экран',
            subtitle: 'В галерее Journal выберите «Сейчас и дальше», «Сегодня», «Завтра» или «Задания». Если старый виджет недоступен, удалите его с экрана и добавьте новый. Записи сохранятся.',
          ),
        ),
        SegmentCard(
          index: 1,
          count: 2,
          child: SettingsTile(
            icon: Icons.lock_clock_rounded,
            title: 'Экран блокировки',
            subtitle: apple
                ? 'Удерживайте экран, нажмите «Настроить» и добавьте Journal. Тонировкой управляет iOS.'
                : 'Добавьте виджет в настройках экрана блокировки, если устройство поддерживает эту функцию.',
          ),
        ),
        ValueListenableBuilder<bool?>(
          valueListenable: WidgetSync.available,
          builder: (_, ok, child) => ok == false
              ? Padding(
                  padding: const JournalInsets.only(top: 12),
                  child: SegmentCard(
                    index: 0,
                    count: 1,
                    onTap: StoreScope.retryWidgetsOf(context),
                    child: SettingsTile(
                      icon: Icons.sync_problem_rounded,
                      title: 'Нет связи с виджетами',
                      subtitle: switch (WidgetSync.failure) {
                        'extension' => 'Нет расширения JournalWidgets. В AltStore выберите сохранение расширений при установке.',
                        'group' => 'Нет доступа к общей группе Journal. Проверьте права приложения и расширения в AltStore. Нажмите, чтобы повторить.',
                        _ =>
                          'Нажмите, чтобы отправить данные виджетам повторно.',
                      },
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
    );
  }
}

// Средний виджет на iPhone и Pixel имеет разные пропорции и скругления.
// Масштабируется весь образец, включая радиусы. Основные настройки под ним
// по-прежнему используют системный масштаб текста.
class _WidgetPreview extends StatelessWidget {
  const _WidgetPreview({
    required this.scheme,
    required this.illustrated,
    required this.more,
    required this.rooms,
    required this.times,
  });
  final ColorScheme scheme;
  final bool illustrated, more, rooms, times;

  @override
  Widget build(BuildContext context) {
    final apple = Theme.of(context).platform == TargetPlatform.iOS;
    final width = apple ? 358.0 : 370.0;
    final height = apple ? 169.0 : 212.0;
    final pad = apple ? 21.0 : 24.0;
    final radius = BorderRadius.circular(apple ? 27 : 42);
    final side = apple ? 152.0 : 159.0;
    final ink = scheme.onPrimaryContainer;
    final inset = height * .09;
    final start = more ? inset : pad;
    final end = illustrated
        ? null
        : more
        ? width * .56 - inset
        : pad;
    final examples = [
      rooms ? 'Математика · 214' : 'Математика',
      times ? '12:20–13:50 · Физика' : '№ 3 · Физика',
      times ? '14:00–15:30 · История' : '№ 4 · История',
    ];
    final body = ColoredBox(
      color: scheme.primaryContainer,
      child: Stack(
        children: [
          if (more)
            Positioned(
              left: width * .44 + inset * 1.5,
              right: inset,
              top: 0,
              bottom: 0,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (final (i, label) in examples.indexed)
                    Container(
                      height: 39,
                      alignment: Alignment.centerLeft,
                      padding: const JournalInsets.symmetric(horizontal: 10),
                      margin: const JournalInsets.symmetric(vertical: 3),
                      decoration: ShapeDecoration(
                        color: i == 0 ? scheme.primary : scheme.primary.withValues(alpha: 0),
                        shape: const StadiumBorder(),
                      ),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          label,
                          style: context.tt.titleMedium?.copyWith(
                            color: i == 0 ? scheme.onPrimary : ink,
                            fontWeight: i == 0
                                ? JournalType.heading
                                : FontWeight.w500,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (illustrated)
            Positioned(
              right: 8,
              top: height * .49 - side / 2,
              width: side,
              height: side,
              child: FutureBuilder(
                future: _ClockArt.paths,
                builder: (_, snapshot) => CustomPaint(
                  painter: _ClockArt(scheme, snapshot.data ?? const []),
                ),
              ),
            ),
          Positioned(
            left: start,
            right: end,
            top: 0,
            height: height * .35,
            child: Center(
              child: Text(
                'до обеда',
                style: context.tt.titleLarge?.copyWith(
                  fontSize: apple ? 21 : 23,
                  color: ink,
                  fontWeight: JournalType.heading,
                ),
              ),
            ),
          ),
          Positioned(
            left: start,
            right: end,
            top: height * .18,
            height: height * .60,
            child: Row(
              mainAxisAlignment: illustrated
                  ? MainAxisAlignment.start
                  : MainAxisAlignment.center,
              children: [
                Text(
                  '40',
                  style: TextStyle(
                    fontFamily: 'JournalTimerDigits',
                    fontSize:
                        height *
                        (more
                            ? .45
                            : illustrated
                            ? .51
                            : .55),
                    height: 1,
                    color: ink,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  'мин',
                  style: context.tt.titleMedium?.copyWith(color: ink),
                ),
              ],
            ),
          ),
          Positioned(
            left: start,
            right: end,
            bottom: height * (more ? .10 : .07),
            height: apple ? 34 : 36,
            child: Align(
              alignment: illustrated ? Alignment.centerLeft : Alignment.center,
              child: more
                  ? Text(
                      'Пара № 2 · 11:50',
                      style: context.tt.titleMedium?.copyWith(color: ink),
                    )
                  : DecoratedBox(
                      decoration: ShapeDecoration(
                        color: scheme.primary,
                        shape: const StadiumBorder(),
                      ),
                      child: Padding(
                        padding: const JournalInsets.symmetric(horizontal: 12),
                        child: Center(
                          widthFactor: 1,
                          child: Text(
                            'Пара № 2 · 11:50',
                            style: context.tt.titleMedium?.copyWith(
                              color: scheme.onPrimary,
                            ),
                          ),
                        ),
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
    return ExcludeSemantics(
      child: MediaQuery.withNoTextScaling(
        child: AspectRatio(
          key: const ValueKey('widget-native-preview'),
          aspectRatio: width / height,
          child: FittedBox(
            child: SizedBox(
              width: width,
              height: height,
              child: apple
                  ? ClipRSuperellipse(borderRadius: radius, child: body)
                  : ClipRRect(borderRadius: radius, child: body),
            ),
          ),
        ),
      ),
    );
  }
}

// Те же контуры, что в WidgetKit и RemoteViews. См. scripts/widgets/art.py.
class _ClockArt extends CustomPainter {
  const _ClockArt(this.scheme, this.shapes);
  final ColorScheme scheme;
  final List<List<double>> shapes;
  static final paths = rootBundle
      .loadString('assets/widgets/countdown.json')
      .then(
        (text) => (jsonDecode(text) as List)
            .map(
              (row) =>
                  (row as List).cast<num>().map((v) => v.toDouble()).toList(),
            )
            .toList(),
      );

  @override
  void paint(Canvas canvas, Size size) {
    final colors = [
      scheme.primaryContainer,
      scheme.onPrimaryContainer,
      scheme.primary,
      scheme.onPrimary,
      scheme.tertiaryContainer,
      scheme.onTertiaryContainer,
    ];
    canvas.save();
    canvas.scale(size.width / 120, size.height / 120);
    for (final a in shapes) {
      final paint = Paint()..color = colors[a.first.toInt()];
      if (a[1] < 0) {
        canvas.drawOval(
          Rect.fromCenter(
            center: Offset(a[2], a[3]),
            width: a[4] * 2,
            height: a[5] * 2,
          ),
          paint,
        );
        continue;
      }
      final path = Path()..moveTo(a[2], a[3]);
      for (var i = 4; i < a.length; i += 2) {
        path.lineTo(a[i], a[i + 1]);
      }
      if (a[1] == 0) {
        path.close();
      } else {
        paint
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..strokeWidth = a[1];
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_ClockArt oldDelegate) =>
      scheme != oldDelegate.scheme || shapes != oldDelegate.shapes;
}
