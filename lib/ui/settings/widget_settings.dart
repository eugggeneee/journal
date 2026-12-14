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
    final theme = store.widgetTheme;
    final scheme = AppTheme.schemeFor(
      theme.isEmpty ? store.settings.themeColor : theme,
      context.cs.brightness,
    );
    final options = <(IconData, String, String, bool, ValueChanged<bool>)>[
      (
        Icons.auto_awesome_rounded,
        'Иллюстрации',
        'Фигуры и рисунки в цвет виджета',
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
        'Показывать отметки, пропуски, тексты заданий и пометки. На некоторых устройствах их видно без разблокировки.',
        store.widgetPrivate,
        (v) => store.setWidgets(personal: v),
      ),
    ];
    return SettingsScaffold(
      title: 'Виджеты',
      children: [
        ExcludeSemantics(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: scheme.primaryContainer,
              borderRadius: SettingsHeroArtwork.radius,
            ),
            child: SettingsHeroArtwork(
              color: scheme.primary,
              child: Padding(
                padding: const JournalInsets.all(20),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'до обеда',
                            style: context.tt.titleMedium?.copyWith(
                              color: scheme.onPrimaryContainer,
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Row(
                              children: [
                                Text(
                                  '40',
                                  style: TextStyle(
                                    fontFamily: 'JournalTimerDigits',
                                    fontSize: 82,
                                    height: 1,
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'мин',
                                  style: context.tt.titleMedium?.copyWith(
                                    color: scheme.onPrimaryContainer,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: DecoratedBox(
                              decoration: ShapeDecoration(
                                color: scheme.primary,
                                shape: const StadiumBorder(),
                              ),
                              child: Padding(
                                padding: const JournalInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 6,
                                ),
                                child: Text(
                                  'Пара № 2 · 11:50',
                                  style: context.tt.labelLarge?.copyWith(
                                    color: scheme.onPrimary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (store.widgetArt)
                      Flexible(
                        flex: 2,
                        child: FutureBuilder(
                          future: _ClockArt.paths,
                          builder: (_, snapshot) => AspectRatio(
                            aspectRatio: 1,
                            child: CustomPaint(
                              painter: _ClockArt(
                                scheme,
                                snapshot.data ?? const [],
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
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
        const SegmentCard(
          index: 0,
          count: 2,
          child: SettingsTile(
            icon: Icons.widgets_rounded,
            title: 'Главный экран',
            subtitle: 'Удерживайте свободное место и выберите Journal в галерее виджетов. Для таймера с главной выберите «Отсчёт дня».',
          ),
        ),
        const SegmentCard(
          index: 1,
          count: 2,
          child: SettingsTile(
            icon: Icons.lock_clock_rounded,
            title: 'Экран блокировки',
            subtitle: 'Доступность зависит от системы. Обновления могут запаздывать. На iPhone тонировкой управляет iOS.',
          ),
        ),
        ValueListenableBuilder<bool?>(
          valueListenable: WidgetSync.available,
          builder: (_, ok, child) => ok == false
              ? const Padding(
                  padding: JournalInsets.only(top: 12),
                  child: SegmentCard(
                    index: 0,
                    count: 1,
                    child: SettingsTile(
                      icon: Icons.sync_problem_rounded,
                      title: 'Нет связи с виджетами',
                      subtitle: 'Откройте Journal ещё раз. При подписи на iPhone сохраните расширение и общую группу приложений.',
                    ),
                  ),
                )
              : const SizedBox.shrink(),
        ),
      ],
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
