import 'package:material_ui/material_ui.dart';

import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';

/// Одна задача пользователя — одна поверхность. Заголовок принадлежит группе,
/// а действия остаются отдельными строками с собственными зонами нажатия.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup(
    this.title, {
    super.key,
    required this.children,
    this.trailing,
    this.footer,
  });

  final String title;
  final String? trailing;
  final List<Widget> children;
  final Widget? footer;

  @override
  Widget build(BuildContext context) => JournalGroup(
    margin: const JournalInsets.only(bottom: 12),
    header: SectionHeader(title, top: 0, trailing: trailing),
    footer: footer,
    children: children,
  );
}
