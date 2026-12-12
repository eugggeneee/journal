import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../kit/foundation/journal_theme.dart';

/// The shared calendar heading is identical on scheduled and status days.
class ScheduleDateHeading extends StatelessWidget {
  const ScheduleDateHeading({super.key, required this.date});
  final DateTime date;

  static bool compactOf(BuildContext context) =>
      MediaQuery.sizeOf(context).height < 380;

  static TextStyle? styleOf(BuildContext context) =>
      (compactOf(context) ? context.tt.titleMedium : context.tt.headlineMedium)
          ?.copyWith(fontWeight: JournalType.heading);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const JournalInsets.only(top: 8),
    child: Align(
      alignment: AlignmentDirectional.centerStart,
      child: Semantics(
        header: true,
        child: Text(
          longDate(date),
          maxLines: compactOf(context) ? 1 : null,
          overflow: compactOf(context) ? TextOverflow.ellipsis : null,
          style: styleOf(context),
        ),
      ),
    ),
  );
}
