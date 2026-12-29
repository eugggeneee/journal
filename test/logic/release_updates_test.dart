import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:journal/logic/release_updates.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;
  late int requests;
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
    requests = 0;
  });

  ReleaseUpdates updates(
    String installed,
    String tag, {
    bool pre = false,
    bool draft = false,
    int status = 200,
  }) {
    return ReleaseUpdates(
      prefs,
      installed: installed,
      client: MockClient((request) async {
        requests++;
        expect(
          request.url.toString(),
          'https://api.github.com/repos/eugggeneee/journal/releases/latest',
        );
        return http.Response(
          jsonEncode({'tag_name': tag, 'prerelease': pre, 'draft': draft}),
          status,
        );
      }),
    );
  }

  test('полный публичный номер и признак беты относятся к одной версии', () {
    for (final (raw, expected, isBeta) in [
      (' v1.0.4-beta.9+49 ', '1.0.4-beta.9', true),
      ('1.0.4', '1.0.4', false),
      ('v1.0.4-rc.2', '1.0.4-rc.2', false),
      ('1.0.4.a2+50', '1.0.4.a2', false),
    ]) {
      final result = updates(raw, 'v1.0.3');
      expect(result.installed, expected);
      expect(result.isBeta, isBeta);
    }
    expect(ReleaseUpdates.resolveInstalledVersion(''), isNotEmpty);
    expect(
      ReleaseUpdates.resolveInstalledVersion('некорректная версия'),
      ReleaseUpdates.resolveInstalledVersion(''),
    );
  });

  test(
    'релиз после беты виден в настройках, сообщение появляется один раз',
    () async {
      final first = updates('1.0.1-beta.16', 'v1.0.1');
      await Future.wait([first.check(), first.check()]);
      expect(first.available, '1.0.1');
      expect(first.shouldNotify, isTrue);
      await first.markShown(first.available!);
      final reopened = updates('1.0.1-beta.16', 'v1.0.1');
      await reopened.check();
      expect(requests, 1);
      expect(reopened.available, '1.0.1');
      expect(reopened.shouldNotify, isFalse);
      expect(updates('1.0.1', 'v1.0.1').available, isNull);
      expect(updates('1.0.2-beta.1', 'v1.0.1').available, isNull);
    },
  );

  test('сравнение номеров числовое', () async {
    final releases = updates('1.0.9', 'v1.0.10');
    await releases.check();
    expect(releases.available, '1.0.10');
    final page = releases.page(releases.available!);
    expect(
      page.toString(),
      'https://github.com/eugggeneee/journal/releases/tag/v1.0.10',
    );
    expect(releases.page('v1.0.10'), page);
    expect(
      releases.page('../settings').path,
      '/eugggeneee/journal/releases/latest',
    );
  });

  test(
    'микро-ревизия иконки считается обновлением стабильной версии',
    () async {
      final releases = updates('1.0.2', 'v1.0.2.a1');
      await releases.check();
      expect(releases.available, '1.0.2.a1');
      expect(releases.page(releases.available!).pathSegments.last, 'v1.0.2.a1');
    },
  );

  test('приоритет номера, канала, prerelease и ревизии не меняется', () async {
    for (final (installed, latest, newer) in [
      ('9.100.100', '10.0.0', true),
      ('10.0.0', '9.100.100', false),
      ('1.9.9', '1.10.0', true),
      ('1.10.0', '1.9.9', false),
      ('1.2.9', '1.2.10', true),
      ('1.2.10', '1.2.9', false),
      ('1.2.3.a9-beta.100', '1.2.3-rc.1', true),
      ('1.2.3-rc.10', '1.2.3-beta.100', false),
      ('1.2.3.a9-beta.9', '1.2.3-beta.10', true),
      ('1.2.3-beta.10', '1.2.3.a9-beta.9', false),
      ('1.2.3.a10', '1.2.3.a11', true),
      ('1.2.3.a10', '1.2.3.a10', false),
      ('1.2.3.a9-beta.10', '1.2.3', true),
    ]) {
      // Read the cached value directly: network filtering accepts only stable
      // releases, independently of the comparator's total ordering.
      await prefs.setString('release.latest', latest);
      final result = updates(installed, 'v1.0.0');
      expect(
        result.available,
        newer ? latest : null,
        reason: '$installed → $latest',
      );
      expect(result.shouldNotify, newer, reason: '$installed → $latest');
    }
  });

  test('беты, RC, черновики и ошибки сети не вызывают уведомлений', () async {
    for (final releases in [
      updates('1.0.1', 'v1.0.2-beta.1'),
      updates('1.0.1', 'v1.0.2-rc.1'),
      updates('1.0.1', 'v1.0.2', pre: true),
      updates('1.0.1', 'v1.0.2', draft: true),
      updates('1.0.1', 'v1.0.2', status: 503),
    ]) {
      await releases.check();
      expect(releases.available, isNull);
      expect(releases.shouldNotify, isFalse);
    }
  });

  test('200 → перезапуск → 304 сохраняет тег и обновляет срок', () async {
    final client = MockClient((request) async {
      if (++requests == 1) {
        return http.Response(
          '{"tag_name":"v2.0.0","draft":false,"prerelease":false}',
          200,
          headers: {'etag': '"stable"'},
        );
      }
      expect(request.headers['if-none-match'], '"stable"');
      return http.Response('', 304);
    });
    await ReleaseUpdates(prefs, installed: '1.0.0', client: client).check();
    await prefs.remove('release.checked');
    SharedPreferences.resetStatic();
    final fresh = await SharedPreferences.getInstance();
    final reopened = ReleaseUpdates(fresh, installed: '1.0.0', client: client);
    await reopened.check();
    expect(reopened.available, '2.0.0');
    expect(fresh.getInt('release.checked'), isPositive);
    expect(requests, 2);
  });

  test('429 ограничивает повтор и после перезапуска', () async {
    await updates('1.0.0', 'v2.0.0', status: 429).check();
    SharedPreferences.resetStatic();
    prefs = await SharedPreferences.getInstance();
    await updates('1.0.0', 'v2.0.0').check();
    expect(requests, 1);
    expect(prefs.getString('release.latest'), isNull);
  });
}
