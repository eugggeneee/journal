import 'package:material_ui/material_ui.dart';

import '../kit/animation/reveal.dart';
import '../kit/animation/tab_switcher.dart';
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
  }) : _separate = false,
       _controlGap = JournalLayout.space3;

  /// Для иллюстраций, самостоятельных карточек, сеток и подписей.
  const SettingsGroup.controls(
    this.title, {
    super.key,
    required this.children,
    this.trailing,
    this.footer,
    double controlGap = JournalLayout.space3,
  }) : _separate = true,
       _controlGap = controlGap;

  final bool _separate;
  final double _controlGap;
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
  Widget build(BuildContext context) {
    final clock = JournalRouteTitleTravel.routeOf(context);
    return AnimatedBuilder(
      animation: clock,
      builder: (context, group) {
        final t = clock.value;
        final arc = 4 * t * (1 - t);
        final flex = arc * arc;
        final direction = Directionality.of(context) == TextDirection.ltr
            ? 1
            : -1;
        return JointTension(
          pull: flex,
          child: Transform.translate(
            offset: Offset(direction * 11 * flex, 0),
            child: group,
          ),
        );
      },
      child: JournalGroup(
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
                    top: i > 0 && !_onPage(children[i - 1]) ? _controlGap : 0,
                    bottom: i < children.length - 1 ? _controlGap : 0,
                  ),
                  child: child,
                ),
              )
            else
              child,
        ],
      ),
    );
  }
}
