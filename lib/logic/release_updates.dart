import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_version.g.dart';
import '../core/dates.dart';
import 'bounded_http.dart';

/// Public Journal versions. Native build names stay numeric, while the
/// release tag may carry an icon-only `.aN` revision or a prerelease.
class _PublicVersion implements Comparable<_PublicVersion> {
  _PublicVersion(
    this.major,
    this.minor,
    this.patch,
    this.channel,
    this.pre,
    this.revision,
  );
  final int major;
  final int minor;
  final int patch;
  final int channel; // beta=0, rc=1, stable=2
  final int pre;
  final int revision;

  static final _pattern = RegExp(
    r'^(\d+)\.(\d+)\.(\d+)(?:\.a(\d+))?(?:-(beta|rc)\.(\d+))?$',
  );

  factory _PublicVersion.parse(String value) {
    final m = _pattern.firstMatch(value);
    if (m == null) throw FormatException('Unsupported Journal version', value);
    final kind = m.group(5);
    return _PublicVersion(
      int.parse(m.group(1)!),
      int.parse(m.group(2)!),
      int.parse(m.group(3)!),
      kind == null ? 2 : (kind == 'rc' ? 1 : 0),
      int.tryParse(m.group(6) ?? '') ?? 0,
      int.tryParse(m.group(4) ?? '') ?? 0,
    );
  }

  @override
  int compareTo(_PublicVersion other) {
    var comparison = major.compareTo(other.major);
    if (comparison != 0) return comparison;
    comparison = minor.compareTo(other.minor);
    if (comparison != 0) return comparison;
    comparison = patch.compareTo(other.patch);
    if (comparison != 0) return comparison;
    comparison = channel.compareTo(other.channel);
    if (comparison != 0) return comparison;
    comparison = pre.compareTo(other.pre);
    return comparison != 0 ? comparison : revision.compareTo(other.revision);
  }
}

class ReleaseUpdates extends ChangeNotifier {
  ReleaseUpdates(
    this._prefs, {
    String? installed,
    http.Client? client,
    int maxResponseBytes = 1024 * 1024,
  }) : installed = resolveInstalledVersion(installed ?? _buildTag),
       _client = client,
       _maxResponseBytes = maxResponseBytes;

  // Публичный тег передаётся обеим платформам. Числовые нативные метаданные
  // не содержат номера беты; локальные сборки используют версию из pubspec.
  static const _buildTag = String.fromEnvironment('JOURNAL_VERSION');
  static String get buildVersion => resolveInstalledVersion(_buildTag);

  static String resolveInstalledVersion(String value) {
    final trimmed = value.trim();
    if (!_buildVersionPattern.hasMatch(trimmed)) return sourceAppVersion;
    return trimmed.replaceFirst(RegExp(r'^v'), '').split('+').first;
  }

  static final _buildVersionPattern = RegExp(
    r'^v?\d+\.\d+\.\d+(?:\.a[1-9]\d*)?(?:-(?:beta|rc)\.[1-9]\d*)?(?:\+\d+)?$',
  );
  bool get isBeta => _PublicVersion.parse(installed).channel == 0;
  static final _endpoint = Uri.https(
    'api.github.com',
    '/repos/eugggeneee/journal/releases/latest',
  );
  static final _stable = RegExp(r'^v(\d+\.\d+\.\d+(?:\.a\d+)?)$');
  static const _latest = 'release.latest';
  static const _checked = 'release.checked';
  static const _shown = 'release.shown';
  final SharedPreferences _prefs;
  final http.Client? _client;
  final int _maxResponseBytes;
  final String installed;
  Future<void>? _checking;
  static const _attempt = 'release.attempt';
  static const _etag = 'release.etag';

  String? get available {
    final latest = _prefs.getString(_latest);
    if (latest == null || installed.isEmpty) return null;
    try {
      return _PublicVersion.parse(latest)
                  .compareTo(_PublicVersion.parse(installed)) >
              0
          ? latest
          : null;
    } on FormatException {
      return null;
    }
  }

  static final _tag = RegExp(
    r'^v?\d+\.\d+\.\d+(?:\.a\d+)?(?:-(?:beta|rc)\.\d+)?$',
  );

  Uri page(String version) {
    final tag = version.startsWith('v') ? version : 'v$version';
    final suffix = _tag.hasMatch(tag) ? 'tag/$tag' : 'latest';
    return Uri.https('github.com', '/eugggeneee/journal/releases/$suffix');
  }

  bool get shouldNotify {
    final version = available;
    return version != null && _prefs.getString(_shown) != version;
  }

  Future<bool> markShown(String version) => _prefs.setString(_shown, version);

  Future<void> check() => _checking ??= _refresh().whenComplete(() {
    _checking = null;
  });

  Future<void> _refresh() async {
    final now = journalNow();
    final checked = DateTime.fromMillisecondsSinceEpoch(
      _prefs.getInt(_checked) ?? 0,
    );
    bool recent(DateTime then, Duration interval) =>
        !then.isAfter(now) && now.difference(then) < interval;
    if (recent(checked, const Duration(hours: 12)) ||
        recent(
          DateTime.fromMillisecondsSinceEpoch(_prefs.getInt(_attempt) ?? 0),
          const Duration(minutes: 5),
        ))
      return;
    final validator = _prefs.getString(_etag);
    final conditional =
        _prefs.getString(_latest) != null &&
        validator != null &&
        validator.length <= 512 &&
        RegExp(r'^(W/)?"[!#-~]*"$').hasMatch(validator);
    String? received;
    final client = _client ?? http.Client();
    try {
      await _prefs.setInt(_attempt, now.millisecondsSinceEpoch);
      final response = await boundedGet(
        client,
        _endpoint,
        timeout: const Duration(seconds: 8),
        maxBytes: _maxResponseBytes,
        accept: 'application/vnd.github+json',
        headers: {if (conditional) 'If-None-Match': validator},
        responseHeaders: (headers) => received = headers['etag'],
      );
      if (response.statusCode == 304) {
        if (!conditional) return;
      } else if (response.statusCode == 404) {
        await _prefs.remove(_etag);
        await _prefs.remove(_latest);
      } else {
        if (response.statusCode != 200) return;
        final data = jsonDecode(utf8.decode(response.bytes));
        if (data is! Map ||
            data['draft'] != false ||
            data['prerelease'] != false)
          return;
        final match = _stable.firstMatch(data['tag_name']?.toString() ?? '');
        if (match == null) return;
        await _prefs.remove(_etag);
        if (!await _prefs.setString(_latest, match[1]!)) return;
        if (received != null && received!.length <= 512) {
          await _prefs.setString(_etag, received!);
        }
      }
      await _prefs.setInt(_checked, now.millisecondsSinceEpoch);
      await _prefs.remove(_attempt);
      notifyListeners();
    } on Exception {
      // Офлайн и при ограничении API сохраняем результат последней успешной проверки.
    } finally {
      if (_client == null) client.close();
    }
  }
}
