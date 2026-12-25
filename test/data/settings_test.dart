import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:journal/core/app_icons.dart';
import 'package:journal/core/palette.dart';
import 'package:journal/data/models.dart';

void main() {
  test('старые данные с группой считаются пройденным приветствием', () {
    final s = Settings.fromJson({'group': '6312', 'extra': <String>[]});
    expect(s.onboarded, isTrue);
    expect(s.absenceHours, 2);
    expect(s.themeMode, 0);
  });

  test('новая установка без группы показывает приветствие', () {
    expect(Settings.fromJson(null).onboarded, isFalse);
  });

  test('некорректные значения заменяются безопасными', () {
    final s = Settings.fromJson({'group': 'x', 'theme': 9, 'ah': 7});
    expect(s.themeMode, 0);
    expect(s.absenceHours, 2);
  });

  test('цветовая тема по умолчанию — «как в системе», и она сохраняется', () {
    expect(Settings().themeColor, 'auto');
    expect(Settings.fromJson({'group': '6312'}).themeColor, 'auto');
    final back = Settings.fromJson(
      Settings(group: '6312', themeColor: 'teal').toJson(),
    );
    expect(back.themeColor, 'teal');
  });

  test('анимации: значение по умолчанию, сохранение и защита от мусора', () {
    expect(Settings().motion, 0);
    final back = Settings.fromJson(Settings(group: '6312', motion: 2).toJson());
    expect(back.motion, 2);
    expect(Settings.fromJson({'group': '6312', 'mot': 7}).motion, 0);
  });

  test('transparency defaults, round trip and strict validation', () {
    final old = Settings.fromJson({'group': '6312'});
    expect(old.transparency, 1);
    expect(old.transparencyBottomNav, isTrue);
    expect(old.transparencyTopBars, isTrue);
    for (final level in [0, 1, 2]) {
      final back = Settings.fromJson(
        Settings(
          transparency: level,
          transparencyBottomNav: false,
          transparencyTopBars: false,
        ).toJson(),
        strict: true,
      );
      expect(back.transparency, level);
      expect(back.transparencyBottomNav, isFalse);
      expect(back.transparencyTopBars, isFalse);
    }
    for (final invalid in [
      {'transparency': 3},
      {'transparency': '1'},
      {'transparency': null},
      {'transparencyBottomNav': 1},
      {'transparencyTopBars': null},
    ]) {
      expect(
        () => Settings.fromJson(invalid, strict: true),
        throwsFormatException,
      );
    }
  });

  test('свёрнутая карточка дня сохраняется, по умолчанию развёрнута', () {
    expect(Settings().dayCardFolded, isFalse);
    final back = Settings.fromJson(
      Settings(group: '6312', dayCardFolded: true).toJson(),
    );
    expect(back.dayCardFolded, isTrue);
    expect(
      Settings.fromJson({'group': '6312', 'dc': 'да'}).dayCardFolded,
      isFalse,
    );
  });

  test('устаревший ключ в копии настроек не мешает чтению', () {
    final s = Settings.fromJson({'group': '6312', 'dep': false, 'mot': 1});
    expect(s.group, '6312');
    expect(s.motion, 1);
  });

  test('неизвестная тема заменяется стандартной', () {
    expect(AppPalette.has('teal'), isTrue);
    expect(AppPalette.has('nope'), isFalse);
    expect(AppPalette.byId('nope').id, AppPalette.standardId);
  });

  testWidgets('очередь применяет последний значок и сверяет ответ системы', (
    tester,
  ) async {
    const channel = MethodChannel('eugggeneee.journal/app_icon');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    var actual = 'default';
    final changed = <String>[];
    try {
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'get') return actual;
        final id = call.arguments['id'] as String;
        changed.add(id);
        if (id == 'teal') actual = id;
        return true;
      });
      final first = AppIcons.select('red');
      final last = AppIcons.select('teal');
      expect(await first, isFalse);
      expect(await last, isTrue);
      expect(await AppIcons.select('teal'), isTrue);
      expect(changed, ['teal']);
      expect(await AppIcons.select('red'), isFalse);
      expect(AppIcons.actual.value, 'teal');
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      AppIcons.actual.value = null;
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('при временном отказе iOS смена значка повторяется один раз', (
    tester,
  ) async {
    const channel = MethodChannel('eugggeneee.journal/app_icon');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    try {
      var attempts = 0;
      final requested = <String>[];
      messenger.setMockMethodCallHandler(channel, (call) async {
        if (call.method == 'get') return 'default';
        requested.add(call.arguments['id'] as String);
        if (++attempts == 1)
          throw PlatformException(code: 'NSPOSIXErrorDomain', details: 35);
        return true;
      });
      final change = AppIcons.set('teal');
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(await change, isTrue);
      expect(attempts, 2);
      expect(requested, ['teal', 'teal']);

      attempts = 0;
      messenger.setMockMethodCallHandler(channel, (_) async {
        attempts++;
        throw PlatformException(code: 'unsupported');
      });
      expect(await AppIcons.set('teal'), isFalse);
      expect(attempts, 1);
    } finally {
      messenger.setMockMethodCallHandler(channel, null);
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets(
    'применённый iOS значок остаётся выбранным при ошибке подтверждения',
    (tester) async {
      const channel = MethodChannel('eugggeneee.journal/app_icon');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <String>[];
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        messenger.setMockMethodCallHandler(channel, (call) async {
          calls.add(call.method);
          if (call.method == 'get') return 'teal';
          throw PlatformException(code: 'NSPOSIXErrorDomain', details: 5);
        });
        expect(await AppIcons.set('teal'), isTrue);
        expect(calls, ['set', 'get']);
      } finally {
        messenger.setMockMethodCallHandler(channel, null);
        debugDefaultTargetPlatformOverride = null;
      }
    },
  );

  test('для каждой темы есть значок приложения', () {
    final ids = (jsonDecode(
      File('assets/icons/icons.json').readAsStringSync(),
    ) as List).cast<String>();
    expect(AppPalette.choices.map((c) => c.id).toList(), ids);
    for (final id in ids) {
      final name = id == 'default' ? 'AppIcon' : 'Icon_$id';
      final base = 'assets/icons/ios/$name.icon';
      final spec = jsonDecode(File('$base/icon.json').readAsStringSync());
      for (final group in spec['groups']) {
        for (final layer in group['layers']) {
          expect(
            File('$base/Assets/${layer['image-name']}').existsSync(),
            isTrue,
          );
        }
      }
      final key = id.replaceAllMapped(
        RegExp('[A-Z]'),
        (m) => '_${m[0]!.toLowerCase()}',
      );
      final launcher = id == 'default' ? 'ic_launcher' : 'ic_launcher_$key';
      for (final suffix in ['', '_round']) {
        expect(
          File('assets/icons/android/mipmap-anydpi-v26/$launcher$suffix.xml')
              .existsSync(),
          isTrue,
        );
        for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
          expect(
            File('assets/icons/android/mipmap-$density/$launcher$suffix.png')
                .existsSync(),
            isTrue,
          );
        }
      }
      expect(
        File('assets/icons/preview/$id.png').existsSync(),
        isTrue,
        reason: 'preview/$id.png',
      );
    }
    final previews = Directory('assets/icons/preview')
        .listSync()
        .whereType<File>()
        .map((file) => file.uri.pathSegments.last)
        .toSet();
    // The full preview folder is in the app bundle, so only valid theme
    // choices belong here. Public logo art has its own canonical paths.
    expect(previews, equals({for (final id in ids) '$id.png'}));
  });

  testWidgets('в пакет Flutter попадают только нужные превью тем', (
    tester,
  ) async {
    final previews = {
      for (final choice in AppPalette.choices)
        'assets/icons/preview/${choice.id}.png',
    };
    await tester.runAsync(() async {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final assets = manifest.listAssets().toSet();
      expect(
        assets
            .where((asset) => asset.startsWith('assets/icons/preview/'))
            .toSet(),
        previews,
      );
      for (final path in previews) {
        expect((await rootBundle.load(path)).lengthInBytes, greaterThan(0));
      }
      expect(assets, isNot(contains('assets/icons/bell.png')));
      expect(assets, isNot(contains('assets/icons/clapper.png')));
      expect(assets, contains('assets/fonts/OFL-RampartOne.txt'));
    });
    expect(tester.takeException(), isNull);
  });

  test('цели и порядок блоков главной сохраняются и читаются', () {
    final s = Settings(
      goals: {'Математика': 9, 'Физика': 8},
      homeOrder: [kBlockRecent, kBlockMetrics],
      homeHidden: [kBlockWeek],
      weekView: true,
    );
    final back = Settings.fromJson(s.toJson());
    expect(back.goals, {'Математика': 9, 'Физика': 8});
    // недостающие блоки дописываются в конец в обычном порядке
    expect(back.homeOrder, [
      kBlockRecent,
      kBlockMetrics,
      kBlockTasks,
      kBlockTomorrow,
      kBlockWeek,
    ]);
    expect(back.homeHidden, [kBlockWeek]);
    expect(back.weekView, isTrue);
  });

  test('мусор в целях и блоках игнорируется', () {
    final s = Settings.fromJson({
      'group': '6312',
      'goal': {'Математика': 11, 'Физика': 0, '': 8, 'Химия': 7},
      'ho': ['x', kBlockWeek, kBlockWeek],
      'hh': ['y', kBlockTasks],
    });
    expect(s.goals, {'Химия': 7});
    expect(s.homeOrder.first, kBlockWeek);
    expect(s.homeOrder.toSet().length, kHomeBlocks.length);
    expect(s.homeHidden, [kBlockTasks]);
  });

  test('по умолчанию все блоки видны в обычном порядке', () {
    final s = Settings();
    expect(s.homeOrder, kHomeBlocks);
    expect(s.homeHidden, isEmpty);
    expect(s.goals, isEmpty);
    expect(s.weekView, isFalse);
  });

  test('устаревшие поля не мешают загрузке профиля и уходят при записи', () {
    final legacy = Settings.fromJson({
      'group': '6312',
      'onb': true,
      'tg': true,
      'tr': false,
      'goal': {'Физика': 8},
    });
    expect(legacy.onboarded, isTrue);
    expect(legacy.group, '6312');
    expect(legacy.goals, {'Физика': 8});
    expect(legacy.toJson().containsKey('tg'), isFalse);
    expect(legacy.toJson().containsKey('tr'), isFalse);
  });

  test('задание: сохранение, чтение и повреждённые записи', () {
    final t = Task(
      id: 't1',
      text: 'Сдать реферат',
      due: DateTime(2026, 11, 20),
      subject: 'Физика',
      date: DateTime(2026, 11, 16),
      lesson: 2,
      homework: false,
      done: true,
    );
    final back = Task.tryFromJson(t.toJson())!;
    expect(back.text, 'Сдать реферат');
    expect(back.due, DateTime(2026, 11, 20));
    expect(back.subject, 'Физика');
    expect(back.date, DateTime(2026, 11, 16));
    expect(back.lesson, 2);
    expect(back.homework, isFalse);
    expect(back.done, isTrue);
    expect(Task.tryFromJson({'t': '', 'due': '2026-11-20'}), isNull);
    expect(Task.tryFromJson({'t': 'x', 'due': 'вчера'}), isNull);
    expect(Task.tryFromJson('мусор'), isNull);
  });
}
