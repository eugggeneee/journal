import 'package:flutter_test/flutter_test.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/schedule/schedule_service.dart';
import 'package:journal/ui/app/scope.dart';
import 'package:journal/ui/kit/inputs/calendar_picker.dart';
import 'package:journal/ui/settings/group_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Groups extends ScheduleService {
  @override
  Future<({List<String> groups, bool offline})> listGroups() async =>
      (groups: ['6312'], offline: false);
}

void main() {
  for (final form in ['группа', 'дата', 'период']) {
    testWidgets(
      '$form: повторное подтверждение до кадра оставляет родительский экран на месте',
      (t) async {
        SharedPreferences.setMockInitialValues({});
        final store = await AppStore.load();
        final repo = ScheduleRepo(store, service: _Groups());
        late BuildContext host;
        late BuildContext page;
        var commits = 0;
        final date = DateTime(2026, 12, 25);
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = const Size(390, 844);
        addTearDown(t.view.reset);
        await t.pumpWidget(
          MaterialApp(
            builder: (_, child) =>
                StoreScope(store: store, repo: repo, child: child!),
            home: Builder(
              builder: (c) {
                host = c;
                return const Scaffold(body: Text('Главный экран'));
              },
            ),
          ),
        );
        Navigator.of(host).push(
          MaterialPageRoute<void>(
            builder: (c) {
              page = c;
              return const Scaffold(body: Text('Настройки формы'));
            },
          ),
        );
        await t.pumpAndSettle();
        late VoidCallback fire;
        if (form == 'группа') {
          showGroupSheet(
            page,
            selected: '',
            onSelected: (value) {
              expect(value, '6312');
              commits++;
            },
          );
          await t.pumpAndSettle();
          fire = t
              .widget<InkWell>(
                find.descendant(
                  of: find.bySemanticsLabel('Группа 6312'),
                  matching: find.byType(InkWell),
                ),
              )
              .onTap!;
        } else {
          if (form == 'дата') {
            showDayPicker(page, date).then((v) {
              if (v == date) commits++;
            });
          } else {
            showRangePicker(
              page,
              initial: DateTimeRange(start: date, end: date),
              first: DateTime(2026, 11),
              last: DateTime(2027, 2),
            ).then((v) {
              if (v?.start == date) commits++;
            });
          }
          await t.pumpAndSettle();
          fire = t
              .widget<FilledButton>(find.widgetWithText(FilledButton, 'Готово'))
              .onPressed!;
        }
        fire();
        fire();
        await t.pumpAndSettle();
        expect(find.text('Настройки формы'), findsOneWidget);
        expect(commits, 1);
        expect(t.takeException(), isNull);
        await t.pumpWidget(const SizedBox.shrink());
        await t.pump(const Duration(seconds: 1));
        store.dispose();
      },
    );
  }
}
