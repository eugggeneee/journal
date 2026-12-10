import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/app_version.g.dart';
import '../core/dates.dart';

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
    for (final pair in <List<int>>[
      [major, other.major],
      [minor, other.minor],
      [patch, other.patch],
      [channel, other.channel],
      [pre, other.pre],
      [revision, other.revision],
    ]) {
      if (pair[0] != pair[1]) return pair[0].compareTo(pair[1]);
    }
    return 0;
  }
}

class ReleaseUpdates extends ChangeNotifier {
  ReleaseUpdates(this._prefs, {String? installed, http.Client? client})
    : installed = resolveInstalledVersion(installed ?? _buildTag),
      _get = client?.get ?? http.get;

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
  final Future<http.Response> Function(Uri, {Map<String, String>? headers})
  _get;
  final String installed;
  Future<void>? _checking;
  DateTime? _attempt;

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

  bool get shouldNotify =>
      available != null && _prefs.getString(_shown) != available;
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
        (_attempt != null && recent(_attempt!, const Duration(minutes: 5))))
      return;
    _attempt = now;
    try {
      final response = await _get(
        _endpoint,
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 8));
      if (response.statusCode == 404) {
        await _prefs.remove(_latest);
      } else {
        if (response.statusCode != 200) return;
        final data = jsonDecode(response.body);
        if (data is! Map ||
            data['draft'] != false ||
            data['prerelease'] != false)
          return;
        final match = _stable.firstMatch(data['tag_name']?.toString() ?? '');
        if (match == null) return;
        await _prefs.setString(_latest, match[1]!);
      }
      await _prefs.setInt(_checked, now.millisecondsSinceEpoch);
      notifyListeners();
    } on Exception {
      // Офлайн и при ограничении API сохраняем результат последней успешной проверки.
    }
  }
}
