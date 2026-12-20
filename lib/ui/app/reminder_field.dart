import 'package:material_ui/material_ui.dart';

import '../../core/dates.dart';
import '../../logic/reminders.dart';
import '../kit/components/feedback.dart';
import '../kit/sheets/select_sheet.dart';
import '../kit/sheets/sheet.dart';
import '../settings/bells_page.dart' show pickMinutes;
import 'scope.dart';

class ReminderField extends StatelessWidget {
  const ReminderField({
    super.key,
    required this.day,
    required this.rule,
    required this.onChanged,
    this.mark = false,
    this.lesson = 0,
  });
  final DateTime day;
  final int? rule;
  final bool mark;
  final int lesson;
  final ValueChanged<int?> onChanged;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final paused = mark ? !store.personalMarks : !store.personalTasks;
    final at = rule == null ? null : markTime(store, day, lesson, rule!);
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        icon: Icon(
          at == null
              ? Icons.notifications_none_rounded
              : Icons.notifications_active_rounded,
        ),
        label: Text(
          at == null
              ? (rule == null ? 'Напомнить' : 'Время не подтверждено')
              : '${shortDate(at)} · ${hhmm(at)} · ${paused
                    ? 'Приостановлено'
                    : at.isAfter(journalNow())
                    ? 'Изменить'
                    : 'Прошло'}',
        ),
        onPressed: () => showSelectSheet<int>(
          context,
          title: 'Напомнить',
          subtitle: paused
              ? 'Эта категория приостановлена в настройках уведомлений. Выбранное время сохранится.'
              : 'Точное время сохраняет выбранный момент. После поездки откройте Journal для пересчёта по местному времени. Пары идут по Минску.',
          options: [
            if (mark && lesson > 0)
              for (final m in [15, 30, 60])
                if (markTime(store, day, lesson, -m)?.isAfter(journalNow()) ==
                    true)
                  MenuOption(
                    -m,
                    'За $m мин до пары',
                    icon: Icons.alarm_rounded,
                  ),
            if (mark || !dateOnly(day).isBefore(today())) MenuOption(
              0,
              mark ? 'Сегодня вечером' : 'В день срока',
              icon: Icons.today_rounded,
            ),
            if (mark || dateOnly(day).isAfter(today())) MenuOption(
              1,
              mark ? 'Завтра утром' : 'Накануне',
              icon: Icons.schedule_rounded,
            ),
            const MenuOption(
              2,
              'Выбрать дату и время',
              icon: Icons.event_rounded,
            ),
            if (rule != null)
              const MenuOption(
                3,
                'Не напоминать',
                icon: Icons.notifications_off_outlined,
              ),
          ],
          onSelected: (mode) async {
            if (mode == 3) {
              onChanged(null);
              return;
            }
            if (mode < 0) {
              final granted = await StoreScope.alertsOf(context)?.request();
              if (!context.mounted) return;
              if (granted == true) {
                onChanged(mode);
              } else {
                showProblem(
                  ScaffoldMessenger.of(context),
                  'Разрешите уведомления в настройках устройства',
                );
              }
              return;
            }
            final date = mode == 2
                ? await pickDay(context, (at ?? day).isBefore(today()) ? today() : at ?? day)
                : mark
                ? addDays(today(), mode)
                : addDays(day, -mode);
            if (!context.mounted || date == null) return;
            final morning = mark ? mode == 1 : mode == 0;
            final initial = mode == 2 && at != null
                ? at.hour * 60 + at.minute
                : (morning ? store.morningHour : store.alertHour) * 60;
            final minutes = await pickMinutes(
              context,
              initial,
              help: 'Напомнить · ${shortDate(date)}',
            );
            if (!context.mounted || minutes == null) return;
            final moment = DateTime(
              date.year,
              date.month,
              date.day,
              0,
              minutes,
            );
            if (!moment.isAfter(journalNow())) {
              showProblem(
                ScaffoldMessenger.of(context),
                'Выберите время в будущем',
              );
              return;
            }
            final granted = await StoreScope.alertsOf(context)?.request();
            if (!context.mounted) return;
            if (granted != true) {
              showProblem(
                ScaffoldMessenger.of(context),
                'Разрешите уведомления в настройках устройства',
              );
              return;
            }
            onChanged(
              mode == 2 || mark
                  ? moment.millisecondsSinceEpoch
                  : 1440 * mode + minutes,
            );
          },
        ),
      ),
    );
  }
}

class PairReminder extends StatelessWidget {
  const PairReminder({super.key, required this.day, required this.number});
  final DateTime day;
  final int number;
  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final key = 'pair/${store.settings.group}/${ymd(day)}/$number';
    final selected = store.personal[key];
    final bell = store.bellFor(day, number);
    final valid =
        bell != null &&
        bell.valid &&
        store
                .cachedSchedule(store.settings.group, day)
                ?.slots
                .any((s) => s.number == number) ==
            true;
    final options = [
      if (valid)
        for (final m in [15, 30, 60])
          if (minskInstant(day, bell.start - m).isAfter(journalNow())) m,
    ];
    if (options.isEmpty && selected == null) return const SizedBox.shrink();
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton.icon(
        icon: const Icon(Icons.notifications_none_rounded),
        label: Text(
          !valid
              ? 'Время не подтверждено'
              : selected == null
              ? 'Напомнить о паре'
              : 'Напомнить за $selected мин',
        ),
        onPressed: () => showSelectSheet<int>(
          context,
          title: 'Напомнить о паре',
          subtitle: 'Начало по минскому времени',
          options: [
            for (final m in options)
              MenuOption(m, 'За $m мин', icon: Icons.alarm_rounded),
            if (selected != null)
              const MenuOption(
                0,
                'Снять личное напоминание',
                icon: Icons.notifications_off_outlined,
              ),
          ],
          onSelected: (m) async {
            if (m == 0) {
              store.setPersonal(key, null);
              return;
            }
            final granted = await StoreScope.alertsOf(context)?.request();
            if (!context.mounted) return;
            if (granted == true) {
              store.setPersonal(key, m);
            } else {
              showProblem(
                ScaffoldMessenger.of(context),
                'Разрешите уведомления в настройках устройства',
              );
            }
          },
        ),
      ),
    );
  }
}
