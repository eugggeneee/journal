import 'package:material_ui/material_ui.dart';

import '../kit/components/expressive.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';

/// Строки настроек соединяются, но заголовки и самостоятельные элементы
/// (например, сегментированные кнопки или сетка выбора) не получают подложку.
class SettingsGroup extends StatelessWidget {
  const SettingsGroup(
    this.title, {
    super.key,
    required this.children,
    this.trailing,
    this.footer,
  }) : _separate = false;

  /// Для иллюстраций, самостоятельных карточек, сеток и подписей.
  const SettingsGroup.controls(
    this.title, {
    super.key,
    required this.children,
    this.trailing,
    this.footer,
  }) : _separate = true;

  final bool _separate;
  final String title;
  final String? trailing;
  final List<Widget> children;
  final Widget? footer;

  bool _onPage(Widget child) =>
      _separate ||
      child is SectionHeader ||
      child is ExpressiveSwitch ||
      child is ButtonStyleButton ||
      child is JournalGroupContent;

  @override
  Widget build(BuildContext context) => JournalGroup(
    margin: const JournalInsets.only(bottom: JournalLayout.groupSeparation),
    header: SectionHeader(title, top: 0, trailing: trailing),
    footer: footer,
    children: [
      for (final (i, child) in children.indexed)
        if (_onPage(child))
          JournalGroupContent(
            key: child.key is LocalKey ? ValueKey<Key>(child.key!) : null,
            child: Padding(
              padding: JournalInsets.only(
                top: i > 0 && !_onPage(children[i - 1]) ? JournalLayout.groupGap : 0,
                bottom: i < children.length - 1 ? JournalLayout.groupGap : 0,
              ),
              child: child,
            ),
          )
        else
          child,
    ],
  );
}
