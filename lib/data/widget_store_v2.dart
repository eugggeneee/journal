part of 'store.dart';

// v1 identifiers are allowed only while upgrading the local installation or
// parsing an existing backup/undo marker. No v1 projection is imported.
const _oldWidgetFileFlags = {
  'widgetMore',
  'widgetArt',
  'widgetTimes',
  'widgetHighlight',
  'widgetDigitsOnly',
};
const _oldWidgetFileTheme = 'widgetTheme';
const _oldWidgetDeviceKeys = {
  ..._oldWidgetFileFlags,
  _oldWidgetFileTheme,
  'widgetPrivate',
  'widgetRooms',
  'backgroundWidgets',
};

Future<void> _migrateDesktopWidgets(SharedPreferences prefs) async {
  if (prefs.get('widgetV2Schema') == 2) return;
  // This is invoked *after* restoring a pending v1 journal transaction.
  // A crash cannot widen an old disclosure policy. Persist gates first,
  // then change epoch, then remove old projections, then commit the marker.
  // A widget failure never prevents the academic journal from opening.
  try {
    final keys = prefs.getKeys();
    bool flag(String old, String next, bool fallback) {
      final v = prefs.get(next) ?? prefs.get(old);
      return v == null ? fallback : v == true;
    }

    final fresh =
        !keys.contains(AppStore._kData) &&
        !keys.contains(AppStore._kSched) &&
        !keys.any(
          (k) =>
              k.startsWith('data_v1_recovery') ||
              _oldWidgetDeviceKeys.contains(k),
        );
    final personal = flag('widgetPrivate', 'widgetV2Personal', fresh);
    final rooms = flag('widgetRooms', 'widgetV2Rooms', true);
    if (!await prefs.setBool('widgetV2Personal', personal) ||
        !await prefs.setBool('widgetV2Rooms', rooms)) {
      await prefs.reload();
      return;
    }
    final epoch = prefs.get('widgetEpoch');
    if (!await prefs.setInt('widgetEpoch', (epoch is int ? epoch : 0) + 1)) {
      await prefs.reload();
      return;
    }
    for (final key in keys) {
      final suffix = key.startsWith('widgetRefreshResult:')
          ? key.substring('widgetRefreshResult:'.length)
          : '';
      final date = suffix.length == 10 ? parseYmd(suffix) : null;
      if (_oldWidgetDeviceKeys.contains(key) ||
          (date != null && ymd(date) == suffix)) {
        if (!await prefs.remove(key)) {
          await prefs.reload();
          return;
        }
      }
    }
    if (!await prefs.setInt('widgetV2Schema', 2)) await prefs.reload();
  } catch (_) {
    try {
      await prefs.reload();
    } catch (_) {}
  }
}

extension JournalWidgetStore on AppStore {
  bool get widgetV2Ready => _prefs.get('widgetV2Schema') == 2;
  bool get widgetV2Personal =>
      widgetV2Ready &&
      (_widgetPersonalOverride ?? (_prefs.get('widgetV2Personal') == true));
  bool get widgetV2Rooms =>
      widgetV2Ready &&
      (_widgetRoomsOverride ?? (_prefs.get('widgetV2Rooms') == true));

  /// Explicit retry is available only in the foreground when the journal has
  /// recovered. A stale background store must never adopt the new epoch.
  Future<bool> retryWidgetMigration() async {
    if (_backgroundStore) return false;
    if (recoveryRequired || widgetV2Ready)
      return widgetV2Ready && !recoveryRequired;
    await _migrateDesktopWidgets(_prefs);
    if (!widgetV2Ready) return false;
    _widgetEpoch = _prefs.getInt('widgetEpoch') ?? _widgetEpoch;
    _notifyWidgetPolicy();
    return true;
  }

  /// Device-only upper bounds. These are never restored from a portable file.
  /// Per-widget display preferences can only hide more. A revoke invalidates
  /// all older background isolates before another snapshot may be published.
  void setWidgetDisclosure({bool? personal, bool? rooms}) {
    if (!widgetV2Ready ||
        ((personal == null || personal == widgetV2Personal) &&
            (rooms == null || rooms == widgetV2Rooms)))
      return;
    _invalidateWidgets();
    if (personal != null) {
      _widgetPersonalOverride = personal;
      _trackWidgetPolicyWrite(_prefs.setBool('widgetV2Personal', personal));
    }
    if (rooms != null) {
      _widgetRoomsOverride = rooms;
      _trackWidgetPolicyWrite(_prefs.setBool('widgetV2Rooms', rooms));
    }
    _notifyWidgetPolicy();
  }
}
