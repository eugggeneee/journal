import 'package:material_ui/material_ui.dart';

import '../kit/animation/connected_band.dart';
import '../kit/components/widgets.dart';
import '../kit/foundation/journal_theme.dart';

/// The quick-action rail uses the same skin, icon size, type and contact
/// physics for every home state. Only real multi-action sets belong here:
/// a lone grade action is left to the grades tab.
class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key, required this.actions, this.noteKey})
    : assert(actions.length >= 2 && actions.length <= 3);

  final List<(IconData, String, VoidCallback)> actions;
  final Key? noteKey;

  Key _keyFor(IconData icon) => switch (icon) {
    Icons.star_outline_rounded => const ValueKey('home-quick-grade'),
    Icons.edit_outlined => noteKey ?? const ValueKey('home-quick-note'),
    _ => const ValueKey('home-quick-absence'),
  };

  @override
  Widget build(BuildContext context) {
    final cs = context.cs;
    return ConnectedBand.actions(
      count: actions.length,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < actions.length; i++) ...[
              if (i != 0) const SizedBox(width: JournalLayout.groupGap),
              Expanded(
                child: GroupTile(
                  key: _keyFor(actions[i].$1),
                  index: i,
                  count: actions.length,
                  color: i == 0 ? cs.primaryContainer : cs.surfaceContainerHigh,
                  onTap: actions[i].$3,
                  child: Padding(
                    padding: const JournalInsets.symmetric(
                      horizontal: 4,
                      vertical: 12,
                    ),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          actions[i].$1,
                          color: i == 0 ? cs.onPrimaryContainer : cs.onSurface,
                          size: 22,
                        ),
                        const SizedBox(height: 4),
                        Text(
                          actions[i].$2,
                          textAlign: TextAlign.center,
                          style: context.tt.labelMedium?.copyWith(
                            color: i == 0
                                ? cs.onPrimaryContainer
                                : cs.onSurface,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
