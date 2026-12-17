import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/reminders.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'Обновление не переносит старый skip на другое задание при коллизии',
    () async {
      const first = 'task/Aa';
      const second = 'task/BB';
      final id = personalId(second);
      expect(personalId(first), id);
      final now = journalNow();
      final fire = addDays(now, 3).add(const Duration(hours: 9));
      const unrelatedId = 145;
      SharedPreferences.setMockInitialValues({
        // На прежней версии BB шло раньше из-за более раннего срока.
        'skippedAlerts': [
          '$id/${fire.millisecondsSinceEpoch}',
          '$unrelatedId/${fire.millisecondsSinceEpoch}',
        ],
      });
      final store = await AppStore.load();
      addTearDown(store.dispose);
      store.settings.group = '0000';
      store.settings.onboarded = true;
      store.saveTask(Task(id: 'Aa', text: 'Неделя', due: addDays(now, 5)));
      store.saveTask(Task(id: 'BB', text: 'Завтра', due: addDays(now, 1)));
      store.setPersonal(first, fire.millisecondsSinceEpoch);
      store.setPersonal(second, fire.millisecondsSinceEpoch);
      expect(reminders(store, now).map((r) => r.route), [first]);
      final prefs = await SharedPreferences.getInstance();
      expect(
        prefs.getStringList('skippedAlerts'),
        unorderedEquals([
          'route/$second/${fire.millisecondsSinceEpoch}',
          '$unrelatedId/${fire.millisecondsSinceEpoch}',
        ]),
      );
      expect(store.skipped(unrelatedId, fire, route: 'tasks'), isTrue);

      // После переноса исходный номер может перейти другой записи.
      store.setPersonal(first, null);
      expect(reminders(store, now), isEmpty);
      store.setPersonal(first, fire.millisecondsSinceEpoch);
      store.setPersonal(second, null);
      expect(reminders(store, now).map((r) => r.route), [first]);
    },
  );
}
