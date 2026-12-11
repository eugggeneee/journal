import 'package:material_ui/material_ui.dart';

import '../../app/scope.dart';
import '../components/expressive.dart';
import '../foundation/journal_theme.dart';
import '../sheets/select_sheet.dart';
import 'pickers.dart';

/// Режим оформления: как в системе / светлая / тёмная (цвета выбираются отдельно).
class ThemeSelector extends StatelessWidget {
  const ThemeSelector({
    super.key,
    this.showIcons = true,
    this.minimumHeight = JournalLayout.touchTarget,
  });

  final bool showIcons;
  final double minimumHeight;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return ExpressiveSwitch<int>(
      minimumHeight: minimumHeight,
      segments: [
        ButtonSegment(
          value: 0,
          icon: showIcons ? const Icon(Icons.brightness_auto_rounded) : null,
          label: const Text('Авто'),
        ),
        ButtonSegment(
          value: 1,
          icon: showIcons ? const Icon(Icons.light_mode_rounded) : null,
          label: const Text('Светлая'),
        ),
        ButtonSegment(
          value: 2,
          icon: showIcons ? const Icon(Icons.dark_mode_rounded) : null,
          label: const Text('Тёмная'),
        ),
      ],
      value: store.settings.themeMode,
      onChanged: (value) {
        store.setThemeMode(value);
      },
    );
  }
}

/// Скорость анимаций: выразительные / спокойные / выключены.
class MotionSelector extends StatelessWidget {
  const MotionSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    return ExpressiveSwitch<int>(
      segments: const [
        ButtonSegment(value: 0, label: Text('Полные')),
        ButtonSegment(value: 1, label: Text('Спокойные')),
        ButtonSegment(value: 2, label: Text('Нет')),
      ],
      value: store.settings.motion,
      onChanged: (value) {
        store.setMotion(value);
      },
    );
  }
}

/// Сколько часов отмечается при быстром нажатии «пропустил».
class HoursSelector extends StatelessWidget {
  const HoursSelector({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final h = store.settings.absenceHours == 1 ? 1 : 2;
    return SelectField<int>(
      label: 'Часов по умолчанию',
      icon: Icons.timer_outlined,
      value: h,
      valueLabel: h == 1 ? '1 час' : '2 часа (пара)',
      sheetTitle: 'Быстрый пропуск',
      sheetSubtitle: 'Столько часов отмечается по значку пропуска у пары',
      options: const [
        MenuOption(2, '2 часа (пара)', icon: Icons.looks_two_rounded),
        MenuOption(1, '1 час', icon: Icons.looks_one_rounded),
      ],
      onSelected: store.setAbsenceHours,
    );
  }
}
