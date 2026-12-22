import 'dart:convert';

import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;

import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/core/dates.dart';
import 'package:journal/ui/app/widget_sync.dart';
import 'package:journal/ui/theme/app_theme.dart';
import 'package:material_ui/material_ui.dart';
import 'package:journal/data/models.dart';
import 'package:journal/data/store.dart';
import 'package:journal/logic/widget_timeline.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final day = DateTime(2026, 11, 18);
  late AppStore store;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    store = await AppStore.load();
    store.settings.group = '0000';
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        slots: {
          1: BellSlot(start: 500, end: 600, breakStart: 545, breakEnd: 555),
          2: BellSlot(start: 610, end: 710),
        },
      ),
    );
    store.putSchedule(
      DaySchedule(
        date: day,
        group: '0000',
        fetchedAt: day,
        slots: [
          for (int n = 1; n <= 2; n++)
            LessonSlot(
              number: n,
              entries: [
                LessonEntry(
                  subject: 'Предмет $n',
                  room: 'Аудитория $n',
                  teacher: 'Фамилия',
                ),
              ],
            ),
        ],
      ),
    );
  });
  tearDown(() => store.dispose());
  test('Изменение привязано к дате, текущая и следующая пары доступны без расширения', () {
    final current = store.cachedSchedule('0000', day)!;
    store.putSchedule(current.withPreviousSlots([]));
    store.setWidgets(more: false, rooms: false);
    final cards = widgetTimeline(store, day).first['cards'] as WidgetCards;
    expect(cards['day']!.first, contains('Изменения'));
    expect(cards['tomorrow']!.first, isNot(contains('Изменения')));
    expect(cards['countdown']!.first, contains('Изменения'));
    expect(cards['countdown']![3], 'Предмет 1');
    expect(cards['countdown']![4], contains('Предмет 2'));
    expect(jsonEncode(cards), isNot(contains('Аудитория')));
  });

  test('пустой журнал отличается от выполненного списка', () {
    WidgetCards cards() => widgetTimeline(store, day).first['cards'] as WidgetCards;
    store.tasks.clear();
    expect(cards()['tasks']![2], 'Нет заданий');
    store.tasks.add(Task(id:'done',text:'тест',due:day,done:true));
    expect(cards()['tasks']![2], 'Всё сделано');
  });

  test('Больше контента сохраняет приватность и диапазоны звонков', () async {
    store.setWidgets(more: true, rooms: false);
    final frame = widgetTimeline(store, day).first['cards'] as WidgetCards;
    expect(frame['day']![2], contains('08:20–10:00'));
    expect(frame['countdown']![3], 'Предмет 1');
    expect(frame['countdown']!.last, contains('Предмет 2'));
    expect(frame['tasks']!, contains('На сегодня · 0'));
    expect(jsonEncode(frame), isNot(contains('Аудитория')));
    final loaded = await AppStore.load();
    expect(loaded.widgetMore, isTrue);
    loaded.dispose();
  });

  test(
    'Списки на сегодня и завтра не пропускают ни одной из семи пар',
    () async {
      store.setBellProfile(
        kBellWeek,
        BellProfile(
          slots: {
            for (int n = 1; n <= 7; n++)
              n: BellSlot(start: 400 + n * 100, end: 490 + n * 100),
          },
        ),
      );
      for (final date in [day, day.add(const Duration(days: 1))]) {
        store.putSchedule(
          DaySchedule(
            date: date,
            group: '0000',
            fetchedAt: day,
            slots: [
              for (int n = 7; n >= 1; n--)
                LessonSlot(
                  number: n,
                  entries: [
                    LessonEntry(
                      subject: 'Предмет $n',
                      room: 'Аудитория $n',
                      teacher: '',
                    ),
                  ],
                ),
            ],
          ),
        );
      }
      WidgetCards duringSecond() =>
          widgetTimeline(store, day).lastWhere(
                (f) =>
                    (f['at'] as int) <=
                    minskInstant(day, 602).millisecondsSinceEpoch,
              )['cards']
              as WidgetCards;
      final cards = duringSecond();
      for (final key in ['day', 'tomorrow']) {
        final rows = cards[key]!.skip(2).toList();
        expect(rows.length, 7);
        for (int i = 0; i < 7; i++) {
          expect(rows[i], contains('Предмет ${i + 1}'));
        }
      }
      expect(cards['day']![3], startsWith('▸ 10:00'));
      expect(cards['remaining']!.skip(3), cards['day']!.skip(3));
      expect(cards['remaining']![1], '6');
      expect(cards['first']![1], '08:20');
      store.setWidgets(
        times: false,
        highlight: false,
        digitsOnly: true,
        rooms: false,
      );
      final compact = duringSecond();
      expect(compact['day']![3], '№ 2 · Предмет 2');
      expect(compact['tomorrow']!.last, '№ 7 · Предмет 7');
      expect(compact['first']![1], '08:20');
      expect(jsonEncode(compact), isNot(contains('Аудитория')));
      final loaded = await AppStore.load();
      expect(loaded.widgetTimes, isFalse);
      expect(loaded.widgetHighlight, isFalse);
      expect(loaded.widgetDigitsOnly, isTrue);
      loaded.dispose();
    },
  );

  test(
    'Сроки переходят через полночь, закрытые задания и личные тексты скрыты',
    () {
      store.tasks.addAll([
        Task(id: 'a', text: 'Личная запись', due: day),
        Task(id: 'b', text: 'На завтра', due: day.add(const Duration(days: 1))),
        Task(id: 'c', text: 'Готово', due: day, done: true),
      ]);
      WidgetCards at(DateTime d) =>
          widgetTimeline(
                store,
                day,
              ).firstWhere((f) => f['at'] == d.millisecondsSinceEpoch)['cards']
              as WidgetCards;
      expect(at(day)['overdue']![1], '0');
      expect(at(day)['dueTomorrow']![1], '1');
      final tomorrow = day.add(const Duration(days: 1));
      expect(at(tomorrow)['deadline']![1], '1');
      expect(at(tomorrow)['overdue']![1], '1');
      expect(jsonEncode(at(tomorrow)), isNot(contains('Личная запись')));
      store.setWidgets(personal: true);
      expect(at(tomorrow)['overdue']!.last, contains('Личная запись'));
      expect(jsonEncode(at(tomorrow)), isNot(contains('Готово')));
    },
  );

  test('Перерыв, перемена и конец дня не требуют запуска приложения', () {
    final frames = widgetTimeline(store, day);
    WidgetCards at(int minute) =>
        frames.lastWhere(
              (f) =>
                  (f['at'] as int) <=
                  minskInstant(day, minute).millisecondsSinceEpoch,
            )['cards']
            as WidgetCards;
    expect(at(499)['now']!.first, 'До первой пары');
    expect(at(500)['now']![1], '09:05');
    expect(at(545)['now']!.first, 'Перемена');
    expect(at(555)['now']!.first, 'Предмет 1');
    expect(at(600)['next']![1], 'Аудитория 2');
    expect(at(710)['now']!.first, 'Пары окончены');
    expect(at(1440)['now']!.first, 'Нет данных');
    expect(at(5760), isEmpty);
  });
  test('В пометках есть весь день и отдельные пары с учётом приватности', () {
    store.saveMark(DayMark(id: '1', date: day, lesson: 0, label: 'ОКР'));
    store.saveMark(DayMark(id: '2', date: day, lesson: 2, label: 'Практика'));
    List<String> notes() =>
        (widgetTimeline(store, day).first['cards'] as WidgetCards)['note']!;
    expect(notes()[1], '•••');
    store.setWidgets(personal: true);
    expect(notes().skip(1), ['2', 'Весь день · ОКР', '2 · Практика']);
    store.deleteMark('1');
    expect(notes().skip(1), ['1', '2 · Практика']);
    store.setWidgets(personal: false);
    expect(jsonEncode(widgetTimeline(store, day)), isNot(contains('Практика')));
  });

  testWidgets('Автоцвет следует за Journal, включая смену яркости Android', (
    tester,
  ) async {
    final sync = WidgetSync();
    addTearDown(sync.dispose);
    final platform = tester.binding.platformDispatcher;
    addTearDown(platform.clearPlatformBrightnessTestValue);
    final messenger = tester.binding.defaultBinaryMessenger;
    final sent = <Map<String, dynamic>>[];
    messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
      sent.add(jsonDecode(call.arguments as String));
      return true;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
    );
    Future<void> check(String expected, Brightness brightness) async {
      platform.platformBrightnessTestValue = brightness;
      sync.schedule(store, immediate: true);
      await tester.pump();
      expect(sent.last['systemDark'], brightness == Brightness.dark);
      expect(
        sent.last[brightness.name][0],
        AppTheme.schemeFor(expected, brightness).primaryContainer.toARGB32(),
      );
    }

    store.settings.themeColor = 'red';
    await check('red', Brightness.light);
    await check('red', Brightness.dark);
    expect(sent.length, 2);
    store.settings.themeColor = 'green';
    await check('green', Brightness.dark);
    store.setWidgets(theme: 'red');
    await check('red', Brightness.dark);
    store.setWidgets(theme: '');
    await check('green', Brightness.dark);
  });

  test('Последняя отметка совпадает с журналом при совпадении дат', () {
    store.grades.addAll([
      Grade(id: 'a', subject: 'Алгебра', value: 5, date: day),
      Grade(id: 'b', subject: 'Химия', value: 9, date: day),
    ]);
    store.setWidgets(personal: true);
    final frames = widgetTimeline(store, day);
    for (final frame in frames.take(frames.length - 1)) {
      final cards = frame['cards'] as WidgetCards;
      expect(cards['recent']!.sublist(1, 3), ['9', 'Химия']);
      expect(cards['grades']![1], '≈ 7,00');
      expect(cards.length, 19);
      expect(cards.values.every((v) => v.length >= 3), isTrue);
    }
    store.setWidgets(personal: false);
    expect(jsonEncode(widgetTimeline(store, day)), isNot(contains('Химия')));
  });
  test('Скрытые данные не попадают в общий файл', () {
    store.tasks.add(
      Task(id: 'идентификатор', text: 'Личное задание', due: day),
    );
    store.setWidgets(rooms: false);
    final raw = jsonEncode(widgetTimeline(store, day));
    for (final text in [
      'Личное задание',
      'идентификатор',
      'Фамилия',
      'Аудитория',
    ]) {
      expect(raw, isNot(contains(text)));
    }
    store.setWidgets(personal: true);
    expect(jsonEncode(widgetTimeline(store, day)), contains('Личное задание'));
  });
  test('Отсчёт дня совпадает с карточкой до и после границы', () {
    final frames = widgetTimeline(store, day);
    for (final (minute, reason, target) in [
      (499, 'до начала', 500),
      (500, 'до перерыва', 545),
      (544, 'до перерыва', 545),
      (545, 'до продолжения', 555),
      (555, 'до конца пары', 600),
      (600, 'до пары', 610),
      (610, 'до конца занятий', 710),
      (710, 'Пары окончены', 0),
    ]) {
      final frame = frames.lastWhere(
        (f) =>
            (f['at'] as int) <=
            minskInstant(day, minute).millisecondsSinceEpoch,
      );
      final card = (frame['cards'] as WidgetCards)['countdown']!;
      expect(card.first, reason);
      expect(
        frame['until'],
        target == 0 ? 0 : minskInstant(day, target).millisecondsSinceEpoch,
      );
      expect(card.take(2).join(), isNot(contains('Предмет')));
      expect(card.take(2).join(), isNot(contains('Аудитория')));
    }
  });

  testWidgets('Палитры, режим, настройки и повторная синхронизация', (
    tester,
  ) async {
    final sync = WidgetSync();
    addTearDown(sync.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    final sent = <Map<String, dynamic>>[];
    bool ok = false;
    messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
      sent.add(jsonDecode(call.arguments as String));
      return ok;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
    );
    store.settings.themeColor = 'red';
    sync.schedule(store, immediate: true);
    await tester.pump();
    expect(WidgetSync.available.value, false);
    ok = true;
    sync.schedule(store, immediate: true);
    await tester.pump();
    expect(sent.length, 2);
    expect(WidgetSync.available.value, true);
    for (final choice in [...AppPalette.choices.map((e) => e.id), '']) {
      store.setWidgets(theme: choice);
      for (final mode in [0, 1, 2]) {
        store.settings.themeMode = mode;
        store.setWidgets(art: mode != 1, rooms: mode == 2, personal: mode == 0);
        sync.schedule(store);
        sync.schedule(store, immediate: true);
        await tester.pump();
        final payload = sent.last;
        expect(payload['art'], mode != 1);
        expect(payload['mode'], mode);
        expect(payload['personal'], store.widgetPrivate);
        expect(payload['rooms'], store.widgetRooms);
        for (final brightness in Brightness.values) {
          final s = AppTheme.schemeFor(
            choice.isEmpty ? 'red' : choice,
            brightness,
          );
          expect(
            payload[brightness.name],
            [
              s.primaryContainer,
              s.onPrimaryContainer,
              s.primary,
              s.onPrimary,
              s.tertiaryContainer,
              s.onTertiaryContainer,
              s.surface,
              s.onSurface,
            ].map((c) => c.toARGB32()).toList(),
          );
        }
      }
    }
    final reloaded = await AppStore.load();
    expect(reloaded.widgetArt, true);
    expect(reloaded.widgetPrivate, false);
    expect(reloaded.widgetRooms, true);
    expect(reloaded.widgetTheme, '');
    reloaded.dispose();
  });

  test('Все сочетания приватности и кабинетов переживают перезапуск', () async {
    store.tasks.add(Task(id: 'abc', text: 'Текст задания', due: day));
    for (final art in [true, false]) {
      for (final rooms in [true, false]) {
        for (final personal in [true, false]) {
          store.setWidgets(
            theme: 'red',
            art: art,
            rooms: rooms,
            personal: personal,
          );
          final cards =
              widgetTimeline(store, day).first['cards'] as WidgetCards;
          expect(jsonEncode(cards).contains('Аудитория'), rooms);
          expect(jsonEncode(cards).contains('Текст задания'), personal);
          for (final key in [
            'grades',
            'recent',
            'goal',
            'note',
            'limits',
            'calendar',
          ]) {
            expect(cards[key]![1] == '•••', !personal, reason: key);
          }
          final restored = await AppStore.load();
          expect(restored.widgetTheme, 'red');
          expect(restored.widgetArt, art);
          expect(restored.widgetRooms, rooms);
          expect(restored.widgetPrivate, personal);
          restored.dispose();
        }
      }
    }
  });

  test('Обед внутри пары, продолжение и обед между парами', () {
    store.setBellProfile(
      kBellWeek,
      const BellProfile(
        lunchAfter: 1,
        slots: {
          1: BellSlot(start: 480, end: 600, breakStart: 525, breakEnd: 555),
          2: BellSlot(start: 630, end: 730),
        },
      ),
    );
    final frames = widgetTimeline(store, day);
    for (final (minute, reason, target) in [
      (480, 'до обеда', '08:45'),
      (525, 'до продолжения', '09:15'),
      (555, 'до обеда', '10:00'),
      (600, 'до пары', '10:30'),
    ]) {
      final frame = frames.firstWhere(
        (f) => f['at'] == minskInstant(day, minute).millisecondsSinceEpoch,
      );
      expect((frame['cards'] as WidgetCards)['countdown']!.take(2), [
        reason,
        target,
      ]);
    }
  });
  test('неполные звонки не дают ложный таймер или число оставшихся пар', () {
    store.setBellProfile(kBellWeek,const BellProfile(slots:{
      2: BellSlot(start:610,end:710),
    }));
    final frame=widgetTimeline(store,minskInstant(day,510)).first;
    final cards=frame['cards'] as WidgetCards;
    expect(cards['day']![1],'2');
    expect(frame['until'],0);
    for(final k in ['now','next','finish','remaining','bell','countdown']) {
      expect(cards[k]![1],'Нет звонков',reason:k);
    }
  });

  for (var count = 0; count <= 7; count++) {
    test('Сегодня и завтра: $count пар, порядок и указатель на границах', () {
      store.setBellProfile(
        kBellWeek,
        BellProfile(
          slots: {
            for (var n = 1; n <= 7; n++)
              n: BellSlot(start: 400 + n * 100, end: 490 + n * 100),
          },
        ),
      );
      for (final date in [day, day.add(const Duration(days: 1))]) {
        store.putSchedule(
          DaySchedule(
            date: date,
            group: '0000',
            fetchedAt: day,
            slots: [
              for (int n = count; n >= 1; n--)
                LessonSlot(
                  number: n,
                  entries: [
                    LessonEntry(
                      subject: 'Предмет $n',
                      room: '301',
                      teacher: '',
                    ),
                  ],
                ),
            ],
          ),
        );
      }
      for (final highlight in [true, false]) {
        store.setWidgets(highlight: highlight);
        final frames = widgetTimeline(store, day).where((frame) {
          final minute = DateTime.fromMillisecondsSinceEpoch(frame['at'] as int)
              .difference(minskInstant(day, 0))
              .inMinutes;
          return minute == 0 ||
              (minute >= 500 &&
                  minute <= 390 + (count + 1) * 100 &&
                  (minute % 100 == 0 || minute % 100 == 90));
        });
        expect(frames, hasLength(1 + 2 * count));
        for (final (index, frame) in frames.indexed) {
          final cards = frame['cards'] as WidgetCards;
          expect(cards['day']![1], '$count');
          for (final key in ['day', 'tomorrow']) {
            final rows = cards[key]!
                .skip(2)
                .where((row) => row.contains('Предмет'))
                .toList();
            expect(rows.length, count);
            for (var i = 0; i < count; i++) {
              expect(rows[i], contains('Предмет ${i + 1}'));
              expect(
                rows[i].startsWith('▸ '),
                key == 'day' && highlight && index == 2 * i + 1,
              );
            }
          }
          for (final card in cards.values) {
            expect(card[1], isNot('—'));
          }
        }
      }
    });
  }

  test('Неизвестный и неопубликованный день отличаются от пустого', () {
    final tomorrow = day.add(const Duration(days: 1));
    WidgetCards cards() =>
        widgetTimeline(store, tomorrow).first['cards'] as WidgetCards;
    expect(cards()['day']![1], 'Нет данных');
    store.recordPublicationCheck('0000', tomorrow, day);
    expect(cards()['day']![1], 'Не опубликовано');
  });

  testWidgets('скрытая отметка не требует повторного кодирования', (
    tester,
  ) async {
    final sync = WidgetSync();
    addTearDown(sync.dispose);
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      WidgetSync.channel,
      (call) async => true,
    );
    addTearDown(
      () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
    );
    Future<void> push() async {
      sync.schedule(store, immediate: true);
      await tester.pump();
    }

    await push();
    store.saveGrade(Grade(id: 'g1', subject: 'Алгебра', value: 9, date: day));
    await push();
    expect(sync.encodedSnapshots, 1);
    store.setWidgets(personal: true);
    await push();
    expect(sync.encodedSnapshots, 2);
    store.setThemeMode(2);
    await push();
    expect(sync.encodedSnapshots, 3);
    store.setWidgets(personal: false);
    await push();
    expect(sync.encodedSnapshots, 4);
  });

  testWidgets('старая фоновая запись не возвращается после смены политики', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    try {
      store.setWidgets(personal:true);
      await store.flushData();
      final old = await AppStore.load();
      addTearDown(old.dispose);
      old.settings.group='0000';
      old.tasks.add(Task(id:'p',text:'Скрытый текст',due:journalNow()));
      await WidgetSync.writeBackground(old);
      final prefs=await SharedPreferences.getInstance();
      expect(prefs.getString('backgroundWidgets'),contains('Скрытый текст'));
      store.setWidgets(personal:false);
      store.setWidgets(personal:true);
      await WidgetSync.writeBackground(old);
      expect(prefs.getString('backgroundWidgets'),isNull);
      await WidgetSync.writeBackground(store);
      expect(prefs.getString('backgroundWidgets'),isNot(contains('Скрытый текст')));
      await store.clearRecords('tasks');
      await WidgetSync.writeBackground(old);
      expect(prefs.getString('backgroundWidgets'),isNull);
    } finally {
      debugDefaultTargetPlatformOverride=null;
    }
  });

  testWidgets('iOS передаёт расписание и снимок одним вызовом', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      final sync = WidgetSync();
      addTearDown(sync.dispose);
      final messenger = tester.binding.defaultBinaryMessenger;
      var count = 0;
      messenger.setMockMethodCallHandler(WidgetSync.channel, (call) async {
        count++;
        expect(call.method, 'sync');
        final data = call.arguments as Map;
        expect(jsonDecode(data['snapshot'] as String)['frames'], isNotEmpty);
        expect(jsonDecode(data['config'] as String)['schema'], 1);
        return true;
      });
      addTearDown(
        () => messenger.setMockMethodCallHandler(WidgetSync.channel, null),
      );
      sync.schedule(store, immediate: true);
      await tester.pump();
      expect(count, 1);
      await WidgetSync.writeBackground(store);
      expect(count, 2);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });
}
